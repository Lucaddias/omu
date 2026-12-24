import AVFoundation
import CloudKit
import Foundation
import os

/// Onde o áudio de uma conversa fica no iCloud. O sincronizador acima dele
/// trabalha com arquivos locais; os testes injetam um transporte em memória.
public protocol TransporteDeAudioNoICloud: Sendable {
    /// Grava ou substitui o áudio compactado da conversa `id`.
    func enviar(id: String, arquivo: URL) async throws
    /// Copia o áudio da conversa `id` para `destino`. `false` quando o iCloud ainda não tem áudio dessa
    /// conversa.
    func baixar(id: String, para destino: URL) async throws -> Bool
    /// Remove o áudio da conversa. Ausente não é erro.
    func remover(id: String) async throws
}

/// Banco privado do iCloud, numa zona própria: um registro por conversa, com o nome igual ao `ArquivoID` e o
/// áudio num `CKAsset`. Sem consulta nem índice: tudo é lido pelo nome do registro.
public actor TransporteDeAudioNoICloudReal: TransporteDeAudioNoICloud {
    static let zona = CKRecordZone.ID(zoneName: "AudiosDasConversas")
    static let tipo = "AudioDaConversa"
    private enum Campo {
        static let conteudo = "conteudo"
        static let tamanho = "tamanho"
    }

    private let container: CKContainer
    private var zonaPronta = false

    public init(identificadorDoContainer: String) {
        container = CKContainer(identifier: identificadorDoContainer)
    }

    private var banco: CKDatabase { container.privateCloudDatabase }

    private func garantirZona() async throws {
        guard !zonaPronta else { return }
        _ = try await banco.modifyRecordZones(saving: [CKRecordZone(zoneID: Self.zona)], deleting: [])
        zonaPronta = true
    }

    public func enviar(id: String, arquivo: URL) async throws {
        try await garantirZona()
        let registro = CKRecord(
            recordType: Self.tipo,
            recordID: CKRecord.ID(recordName: id, zoneID: Self.zona)
        )
        registro[Campo.conteudo] = CKAsset(fileURL: arquivo)
        let tamanho = (try? arquivo.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        registro[Campo.tamanho] = NSNumber(value: tamanho)
        // `.allKeys` substitui a versão do servidor sem buscá-la antes: o
        // áudio é sempre o arquivo inteiro, e não há o que mesclar.
        let (resultados, _) = try await banco.modifyRecords(
            saving: [registro],
            deleting: [],
            savePolicy: .allKeys
        )
        if let resultado = resultados[registro.recordID] {
            _ = try resultado.get()
        }
    }

    public func baixar(id: String, para destino: URL) async throws -> Bool {
        let recordID = CKRecord.ID(recordName: id, zoneID: Self.zona)
        let registro: CKRecord
        do {
            let resultados = try await banco.records(for: [recordID], desiredKeys: [Campo.conteudo])
            guard let resultado = resultados[recordID] else { return false }
            registro = try resultado.get()
        } catch let erro as CKError where erro.code == .unknownItem || erro.code == .zoneNotFound {
            return false
        }
        guard let asset = registro[Campo.conteudo] as? CKAsset, let origem = asset.fileURL else {
            return false
        }
        try ArquivoAtomico.copiar(origem, para: destino)
        return true
    }

    public func remover(id: String) async throws {
        let recordID = CKRecord.ID(recordName: id, zoneID: Self.zona)
        do {
            // A chamada pode dar certo e o registro não: a falha dele vem à parte.
            let resultado = try await banco.modifyRecords(saving: [], deleting: [recordID])
            if case let .failure(erro)? = resultado.deleteResults[recordID] { throw erro }
        } catch let erro as CKError where erro.code == .unknownItem || erro.code == .zoneNotFound {
            return
        }
    }
}

enum ArquivoAtomico {
    /// O destino só aparece completo: uma cópia interrompida não deixa um áudio truncado que o player
    /// tentaria abrir.
    static func copiar(_ origem: URL, para destino: URL) throws {
        let fm = FileManager.default
        let pasta = destino.deletingLastPathComponent()
        try fm.createDirectory(at: pasta, withIntermediateDirectories: true)
        let temporario = pasta.appendingPathComponent(".\(UUID().uuidString).parcial")
        try fm.copyItem(at: origem, to: temporario)
        do {
            if fm.fileExists(atPath: destino.path) {
                _ = try fm.replaceItemAt(destino, withItemAt: temporario)
            } else {
                try fm.moveItem(at: temporario, to: destino)
            }
        } catch {
            try? fm.removeItem(at: temporario)
            throw error
        }
    }
}

/// Mistura os canais de uma gravação num AAC mono leve. O `sistema.caf` guarda o formato nativo do tap (48
/// kHz, estéreo, float) e passa de 1 GB por hora; o `microfone.wav` tem 115 MB por hora. Para tocar em outro
/// aparelho basta uma mixagem em AAC mono de 16 kHz, perto de 15 MB por hora.
public enum CompactadorDeAudio {
    public static let taxaDeAmostragem: Double = 16_000
    public static let taxaDeBits = 32_000

    public static func compactar(_ fontes: [URL], em destino: URL) async throws {
        let composicao = AVMutableComposition()
        for fonte in fontes {
            let ativo = AVURLAsset(url: fonte)
            for faixa in try await ativo.loadTracks(withMediaType: .audio) {
                let intervalo = try await faixa.load(.timeRange)
                guard let nova = composicao.addMutableTrack(
                    withMediaType: .audio,
                    preferredTrackID: kCMPersistentTrackID_Invalid
                ) else { continue }
                try nova.insertTimeRange(intervalo, of: faixa, at: .zero)
            }
        }
        let faixas = composicao.tracks(withMediaType: .audio)
        guard !faixas.isEmpty else { throw ErroDoAudioNoICloud.semAudio }
        // Ler e escrever amostras bloqueia a thread. Fora do pool cooperativo: uma gravação de uma hora
        // prenderia threads de que o resto do app (e os testes em paralelo) precisam.
        let trabalho = Codificacao(composicao: composicao, faixas: faixas, destino: destino)
        try await withCheckedThrowingContinuation { (continuacao: CheckedContinuation<Void, any Error>) in
            fila.async {
                do {
                    try trabalho.executar()
                    continuacao.resume()
                } catch {
                    continuacao.resume(throwing: error)
                }
            }
        }
    }

    private static let fila = DispatchQueue(label: "omu.audio-no-icloud.compactador", qos: .utility)

    /// Leitura e escrita síncronas, numa fila própria.
    private struct Codificacao: @unchecked Sendable {
        let composicao: AVMutableComposition
        let faixas: [AVCompositionTrack]
        let destino: URL

        func executar() throws {
            try? FileManager.default.removeItem(at: destino)
            let leitor = try AVAssetReader(asset: composicao)
            let saida = AVAssetReaderAudioMixOutput(audioTracks: faixas, audioSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: taxaDeAmostragem,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16,
                AVLinearPCMIsFloatKey: false,
                AVLinearPCMIsBigEndianKey: false,
                AVLinearPCMIsNonInterleaved: false,
            ])
            guard leitor.canAdd(saida) else { throw ErroDoAudioNoICloud.formatoNaoSuportado }
            leitor.add(saida)

            let escritor = try AVAssetWriter(outputURL: destino, fileType: .m4a)
            let entrada = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: taxaDeAmostragem,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: taxaDeBits,
            ])
            entrada.expectsMediaDataInRealTime = false
            guard escritor.canAdd(entrada) else { throw ErroDoAudioNoICloud.formatoNaoSuportado }
            escritor.add(entrada)

            guard leitor.startReading() else {
                throw leitor.error ?? ErroDoAudioNoICloud.formatoNaoSuportado
            }
            guard escritor.startWriting() else {
                throw escritor.error ?? ErroDoAudioNoICloud.formatoNaoSuportado
            }
            escritor.startSession(atSourceTime: .zero)
            while let amostra = saida.copyNextSampleBuffer() {
                while !entrada.isReadyForMoreMediaData {
                    Thread.sleep(forTimeInterval: 0.002)
                }
                guard entrada.append(amostra) else {
                    leitor.cancelReading()
                    escritor.cancelWriting()
                    throw escritor.error ?? ErroDoAudioNoICloud.formatoNaoSuportado
                }
            }
            if leitor.status == .failed {
                escritor.cancelWriting()
                throw leitor.error ?? ErroDoAudioNoICloud.formatoNaoSuportado
            }
            entrada.markAsFinished()
            let concluido = DispatchSemaphore(value: 0)
            escritor.finishWriting { concluido.signal() }
            concluido.wait()
            if escritor.status != .completed {
                throw escritor.error ?? ErroDoAudioNoICloud.formatoNaoSuportado
            }
        }
    }
}

public enum ErroDoAudioNoICloud: Error, Equatable {
    case semAudio
    case formatoNaoSuportado
}

/// Leva o áudio das conversas para o iCloud e o traz de volta só quando a pessoa abre a conversa em outro
/// aparelho. O áudio sobe uma vez, compactado, e cada aparelho guarda num registro local o que já enviou ou
/// baixou, para não repetir o envio.
public actor SincronizadorDeAudioNoICloud {
    /// Nome do arquivo baixado: a mixagem de canal único que os dois apps já sabem tocar.
    public static let nomeBaixado = Armazenamento.Nome.mixagem

    private static let logger = Logger(subsystem: "PapagaioCore", category: "AudioNoICloud")
    private static let extensoesDeAudio: Set<String> = [
        "wav", "caf", "m4a", "mp3", "aac", "aif", "aiff", "flac", "mp4", "m4b", "mov",
    ]

    private let armazenamento: Armazenamento
    private let transporte: any TransporteDeAudioNoICloud
    private let urlDoRegistro: URL
    private var registro: [String: String]?

    public init(
        armazenamento: Armazenamento,
        transporte: any TransporteDeAudioNoICloud,
        urlDoRegistro: URL
    ) {
        self.armazenamento = armazenamento
        self.transporte = transporte
        self.urlDoRegistro = urlDoRegistro
    }

    public static func padrao(
        armazenamento: Armazenamento,
        identificadorDoContainer: String
    ) -> SincronizadorDeAudioNoICloud {
        SincronizadorDeAudioNoICloud(
            armazenamento: armazenamento,
            transporte: TransporteDeAudioNoICloudReal(
                identificadorDoContainer: identificadorDoContainer
            ),
            urlDoRegistro: armazenamento.raiz
                .appendingPathComponent("iCloud", isDirectory: true)
                .appendingPathComponent("audios-sincronizados.json")
        )
    }

    // MARK: - Estado local

    /// Os arquivos de áudio que este aparelho tem para a conversa, na ordem
    /// em que entram na mixagem. Vazio quando o áudio não está aqui.
    public nonisolated static func fontes(de arquivo: Arquivo, em armazenamento: Armazenamento) -> [URL] {
        guard !arquivo.semAudio,
              let pasta = try? armazenamento.resolverSeguro(relativo: arquivo.pastaRelativa)
        else { return [] }
        let fm = FileManager.default
        func existe(_ nome: String) -> URL? {
            let url = pasta.appendingPathComponent(nome)
            return fm.fileExists(atPath: url.path) ? url : nil
        }
        if let microfone = existe(Armazenamento.Nome.microfone) {
            let sistema = [
                Armazenamento.Nome.sistema,
                Armazenamento.Nome.sistemaM4ALegado,
                Armazenamento.Nome.wavSistema,
            ].lazy.compactMap(existe).first
            return [microfone] + (sistema.map { [$0] } ?? [])
        }
        if let mixagem = existe(Armazenamento.Nome.mixagem) {
            return [mixagem]
        }
        let conteudo = (try? fm.contentsOfDirectory(at: pasta, includingPropertiesForKeys: nil)) ?? []
        return conteudo.filter {
            $0.lastPathComponent.hasPrefix(Armazenamento.Nome.prefixoImportado + ".")
                && extensoesDeAudio.contains($0.pathExtension.lowercased())
        }.prefix(1).map { $0 }
    }

    public nonisolated static func audioPresente(_ arquivo: Arquivo, em armazenamento: Armazenamento) -> Bool {
        !fontes(de: arquivo, em: armazenamento).isEmpty
    }

    /// Nome, tamanho e data de modificação das fontes. Muda quando a gravação muda; igual ao registrado,
    /// não há o que enviar.
    nonisolated static func assinatura(_ fontes: [URL]) -> String {
        fontes.map { url in
            let valores = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let tamanho = valores?.fileSize ?? 0
            let data = valores?.contentModificationDate?.timeIntervalSince1970 ?? 0
            return "\(url.lastPathComponent):\(tamanho):\(Int(data))"
        }.joined(separator: "|")
    }

    private func carregarRegistro() -> [String: String] {
        if let registro { return registro }
        let lido = (try? Data(contentsOf: urlDoRegistro))
            .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
        registro = lido
        return lido
    }

    private func gravar(_ assinatura: String?, para id: ArquivoID) {
        var atual = carregarRegistro()
        atual[id.rawValue.uuidString] = assinatura
        registro = atual
        do {
            try FileManager.default.createDirectory(
                at: urlDoRegistro.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try JSONEncoder().encode(atual).write(to: urlDoRegistro, options: .atomic)
        } catch {
            Self.logger.error("registro de áudios não gravado: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: - Envio

    /// Envia o áudio das conversas que ainda não subiram, ou que mudaram desde o último envio. Conversas
    /// na lixeira ficam para depois. Uma falha numa conversa não impede as outras; ela é tentada de novo na
    /// próxima vez.
    @discardableResult
    public func enviarPendentes(_ arquivos: [Arquivo]) async -> Int {
        var enviados = 0
        for arquivo in arquivos where arquivo.apagadoEm == nil {
            guard !Task.isCancelled else { break }
            let fontes = Self.fontes(de: arquivo, em: armazenamento)
            guard !fontes.isEmpty else { continue }
            let assinatura = Self.assinatura(fontes)
            guard carregarRegistro()[arquivo.id.rawValue.uuidString] != assinatura else { continue }
            do {
                try await enviar(arquivo, fontes: fontes)
                gravar(assinatura, para: arquivo.id)
                enviados += 1
            } catch {
                Self.logger.error(
                    "áudio de \(arquivo.id.rawValue.uuidString, privacy: .public) não enviado: \(error.localizedDescription, privacy: .public)"
                )
            }
        }
        return enviados
    }

    private func enviar(_ arquivo: Arquivo, fontes: [URL]) async throws {
        let id = arquivo.id.rawValue.uuidString
        // A mixagem já em AAC segue como está; o resto é compactado antes.
        if fontes.count == 1, fontes[0].lastPathComponent == Armazenamento.Nome.mixagem {
            try await transporte.enviar(id: id, arquivo: fontes[0])
            return
        }
        let temporario = FileManager.default.temporaryDirectory
            .appendingPathComponent("omu-audio-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: temporario) }
        try await CompactadorDeAudio.compactar(fontes, em: temporario)
        try await transporte.enviar(id: id, arquivo: temporario)
    }

    // MARK: - Download sob demanda

    /// Traz o áudio do iCloud quando a conversa veio de outro aparelho e o
    /// áudio ainda não está aqui. `true` quando, ao final, há áudio local.
    public func baixarSeNecessario(_ arquivo: Arquivo) async throws -> Bool {
        guard !arquivo.semAudio else { return false }
        if Self.audioPresente(arquivo, em: armazenamento) { return true }
        // Só a pasta canônica `Gravacoes/<id>` recebe áudio vindo de fora.
        guard arquivo.pastaRelativa == Armazenamento.caminhoRelativo(id: arquivo.id.rawValue) else {
            return false
        }
        let pasta = try armazenamento.resolverSeguro(relativo: arquivo.pastaRelativa)
        let destino = pasta.appendingPathComponent(Self.nomeBaixado)
        guard try await transporte.baixar(id: arquivo.id.rawValue.uuidString, para: destino) else {
            return false
        }
        // O áudio que veio do iCloud não volta para lá.
        gravar(Self.assinatura([destino]), para: arquivo.id)
        return true
    }

    // MARK: - Remoção

    /// Apaga o áudio do iCloud quando a conversa é apagada para sempre.
    /// - Returns: `false` se ele ainda pode estar lá e vale tentar de novo.
    @discardableResult
    public func remover(_ id: ArquivoID) async -> Bool {
        do {
            try await transporte.remover(id: id.rawValue.uuidString)
            gravar(nil, para: id)
            return true
        } catch {
            Self.logger.error(
                "áudio de \(id.rawValue.uuidString, privacy: .public) não removido do iCloud: \(error.localizedDescription, privacy: .public)"
            )
            return false
        }
    }
}
