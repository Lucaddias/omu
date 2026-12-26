import Foundation
import OSLog
import WatchConnectivity

/// O delegate recebe em série fora da main. Os arquivos temporários são guardados nessa mesma chamada.
@MainActor
final class TransporteWatchConnectivity: NSObject, TransporteDoRelogio, WCSessionDelegate {
    private enum Chave {
        static let audio = "omu.audio.v1"
        static let mensagem = "omu.mensagem.v1"
    }

    private let sessao: WCSession?
    private nonisolated let juntador: JuntadorDePartesDoRelogio
    private nonisolated let receberAudio: @Sendable (URL, GravacaoDoRelogio) throws -> Void
    private nonisolated let receberMensagem: @Sendable (MensagemDoRelogio) throws -> Void
    private nonisolated static let logger = Logger(subsystem: "com.papagaio.Papagaio", category: "relogio")

    var aoMudar: @MainActor () -> Void = {}
    var aoChegar: @MainActor () -> Void = {}
    var aoFalharAudio: @MainActor (UUID) -> Void = { _ in }
    #if targetEnvironment(simulator)
    private var simulados: [UUID: Task<Void, Never>] = [:]
    private var audioSimulado: Set<UUID> = []
    #endif

    init(
        raiz: URL,
        receberAudio: @escaping @Sendable (URL, GravacaoDoRelogio) throws -> Void = { _, _ in },
        receberMensagem: @escaping @Sendable (MensagemDoRelogio) throws -> Void
    ) {
        sessao = WCSession.isSupported() ? .default : nil
        juntador = JuntadorDePartesDoRelogio(raiz: raiz.appending(path: "PartesDaSessao"))
        self.receberAudio = receberAudio
        self.receberMensagem = receberMensagem
        super.init()
    }

    func ativar() {
        guard let sessao else { return }
        sessao.delegate = self
        sessao.activate()
    }

    var disponivel: Bool {
        guard let sessao, sessao.activationState == .activated else { return false }
        #if targetEnvironment(simulator)
        return sessao.isReachable
        #elseif os(iOS)
        return sessao.isPaired && sessao.isWatchAppInstalled
        #else
        return sessao.isCompanionAppInstalled
        #endif
    }

    var aoAlcance: Bool { sessao?.isReachable == true }

    var temEntregasPendentes: Bool { sessao?.hasContentPending == true }

    var audiosNaFila: Set<UUID> {
        #if targetEnvironment(simulator)
        return audioSimulado
        #else
        return Set(sessao?.outstandingFileTransfers.compactMap {
            Self.gravacao(de: $0.file.metadata)?.id
        } ?? [])
        #endif
    }

    func enviar(_ arquivo: URL, gravacao: GravacaoDoRelogio) throws {
        guard let sessao, disponivel else { throw CocoaError(.userCancelled) }
        guard !audiosNaFila.contains(gravacao.id) else { return }
        // Sempre os mesmos bytes: reenviado, o áudio continua de onde parou.
        let codificador = JSONEncoder()
        codificador.outputFormatting = .sortedKeys
        let metadados = try codificador.encode(gravacao)
        #if targetEnvironment(simulator)
        audioSimulado.insert(gravacao.id)
        simulados[gravacao.id] = Task { [weak self] in
            guard let self else { return }
            defer {
                simulados[gravacao.id] = nil
                audioSimulado.remove(gravacao.id)
                aoMudar()
            }
            do {
                try await transmitirAudio(arquivo, metadados: metadados, id: gravacao.id, pela: sessao)
            } catch {
                Self.logger.notice("Envio simulado de áudio interrompido: \(error.localizedDescription)")
                aoFalharAudio(gravacao.id)
            }
        }
        #else
        sessao.transferFile(arquivo, metadata: [Chave.audio: metadados])
        #endif
    }

    func enviar(_ mensagem: MensagemDoRelogio, envio: UUID) throws {
        guard let sessao, disponivel else { throw CocoaError(.userCancelled) }
        let dados = try JSONEncoder().encode(mensagem)
        let partes = try ParteDoRelogio.dividir(dados, envio: envio).map { try $0.codificar() }
        #if targetEnvironment(simulator)
        guard simulados[envio] == nil else { return }
        simulados[envio] = Task { [weak self] in
            defer { self?.simulados[envio] = nil }
            do {
                for parte in partes { try await Self.enviarConfirmando(parte, pela: sessao) }
            } catch { Self.logger.notice("Envio simulado de mensagem interrompido: \(error.localizedDescription)") }
        }
        #else
        // O mesmo envio pode ser solicitado na abertura enquanto o sistema ainda carrega suas partes.
        let enfileiradas = Set(sessao.outstandingUserInfoTransfers.compactMap {
            ($0.userInfo[Chave.mensagem] as? Data).flatMap(Self.parte(de:))
        }.filter { $0.envio == envio }.map(\.indice))
        for (indice, parte) in partes.enumerated() where !enfileiradas.contains(indice) {
            sessao.transferUserInfo([Chave.mensagem: parte])
        }
        #endif
    }

    func cancelarAudio(_ id: UUID) {
        #if targetEnvironment(simulator)
        simulados[id]?.cancel()
        #else
        sessao?.outstandingFileTransfers
            .filter { Self.gravacao(de: $0.file.metadata)?.id == id }
            .forEach { $0.cancel() }
        #endif
    }

    nonisolated func session(
        _ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: (any Error)?
    ) {
        if let error { Self.logger.error("Sessão do relógio: \(error.localizedDescription)") }
        mudou()
    }

    nonisolated func sessionReachabilityDidChange(_ session: WCSession) { mudou() }

    #if os(iOS)
    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}
    nonisolated func sessionDidDeactivate(_ session: WCSession) { session.activate() }
    nonisolated func sessionWatchStateDidChange(_ session: WCSession) { mudou() }
    #endif

    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: (any Error)?) {
        if let error {
            Self.logger.error("Envio do áudio: \(error.localizedDescription)")
            if let id = Self.gravacao(de: fileTransfer.file.metadata)?.id {
                Task { @MainActor [weak self] in self?.aoFalharAudio(id) }
            }
        }
        mudou()
    }

    nonisolated func session(
        _ session: WCSession, didFinish userInfoTransfer: WCSessionUserInfoTransfer, error: (any Error)?
    ) {
        if let error { Self.logger.error("Envio da mensagem: \(error.localizedDescription)") }
        mudou()
    }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        guard let gravacao = Self.gravacao(de: file.metadata) else { return }
        do {
            try receberAudio(file.fileURL, gravacao)
            chegou()
        } catch { Self.logger.error("Não guardou o áudio recebido: \(error.localizedDescription)") }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let dados = userInfo[Chave.mensagem] as? Data else { return }
        do {
            if try receberParte(dados) { chegou() }
        } catch { Self.logger.error("Não guardou a mensagem recebida: \(error.localizedDescription)") }
    }

    private nonisolated func chegou() {
        Task { @MainActor [weak self] in self?.aoChegar() }
    }

    private nonisolated func mudou() {
        Task { @MainActor [weak self] in self?.aoMudar() }
    }

    private nonisolated func receberParte(_ dados: Data) throws -> Bool {
        guard let parte = Self.parte(de: dados) else { throw CocoaError(.fileReadCorruptFile) }
        return try juntador.receber(parte) { url in
            let mensagem = try JSONDecoder().decode(MensagemDoRelogio.self, from: Data(contentsOf: url))
            try receberMensagem(mensagem)
        }
    }

    private nonisolated static func parte(de dados: Data) -> ParteDoRelogio? {
        guard dados.count <= ParteDoRelogio.bytesPorMensagem else { return nil }
        return try? JSONDecoder().decode(ParteDoRelogio.self, from: dados)
    }

    private nonisolated static func gravacao(de metadata: [String: Any]?) -> GravacaoDoRelogio? {
        guard let dados = metadata?[Chave.audio] as? Data else { return nil }
        return try? JSONDecoder().decode(GravacaoDoRelogio.self, from: dados)
    }

    #if targetEnvironment(simulator)
    // O simulador não entrega transferFile/transferUserInfo. O receptor confirma cada parte depois do disco.
    private nonisolated struct ParteDeAudio: Codable {
        let parte: ParteDoRelogio
    }

    private func transmitirAudio(_ url: URL, metadados: Data, id: UUID, pela sessao: WCSession) async throws {
        let arquivo = try FileHandle(forReadingFrom: url)
        defer { try? arquivo.close() }
        let tamanho = try arquivo.seekToEnd()
        try arquivo.seek(toOffset: 0)
        // O primeiro bloco leva os metadados; todos os demais carregam somente o áudio.
        let espaco = ParteDoRelogio.bytesPorParte
        let total = Int((tamanho + UInt64(metadados.count + 4) + UInt64(espaco) - 1) / UInt64(espaco))
        guard total <= ParteDoRelogio.maximoDePartes,
              metadados.count + 4 <= espaco else { throw CocoaError(.fileWriteOutOfSpace) }
        let tamanhoDosMetadados = UInt32(metadados.count)
        var cabecalho = withUnsafeBytes(of: tamanhoDosMetadados.bigEndian) { Data($0) }
        cabecalho.append(metadados)
        for indice in 0..<total {
            var dados = indice == 0 ? cabecalho : Data()
            let restante = espaco - dados.count
            if restante > 0, let bloco = try arquivo.read(upToCount: restante) { dados.append(bloco) }
            let parte = ParteDoRelogio(envio: id, indice: indice, total: total, dados: dados)
            let pacote = try JSONEncoder().encode(ParteDeAudio(parte: parte))
            try await Self.enviarConfirmando(pacote, pela: sessao)
        }
    }

    nonisolated func session(
        _ session: WCSession, didReceiveMessageData messageData: Data, replyHandler: @escaping (Data) -> Void
    ) {
        do {
            guard messageData.count <= ParteDoRelogio.bytesPorMensagem else { throw CocoaError(.fileReadCorruptFile) }
            let concluiu: Bool
            if let audio = try? JSONDecoder().decode(ParteDeAudio.self, from: messageData) {
                concluiu = try juntador.receber(audio.parte) { try receberAudioSimulado($0) }
            } else {
                concluiu = try receberParte(messageData)
            }
            replyHandler(Data([1]))
            if concluiu { chegou() }
        } catch {
            replyHandler(Data([0]))
            Self.logger.error("Parte simulada recusada: \(error.localizedDescription)")
        }
    }

    private nonisolated func receberAudioSimulado(_ url: URL) throws {
        let origem = try FileHandle(forReadingFrom: url)
        defer { try? origem.close() }
        guard let tamanho = try origem.read(upToCount: 4), tamanho.count == 4 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let bytes = tamanho.reduce(0) { $0 * 256 + Int($1) }
        guard bytes > 0, bytes <= ParteDoRelogio.bytesPorParte - 4,
              let dados = try origem.read(upToCount: bytes), dados.count == bytes
        else { throw CocoaError(.fileReadCorruptFile) }
        let gravacao = try JSONDecoder().decode(GravacaoDoRelogio.self, from: dados)
        let destino = url.deletingLastPathComponent().appending(path: "audio")
        try Data().write(to: destino, options: .atomic)
        let saida = try FileHandle(forWritingTo: destino)
        do {
            while let parte = try origem.read(upToCount: ParteDoRelogio.bytesPorParte), !parte.isEmpty {
                try saida.write(contentsOf: parte)
            }
            try saida.close()
        } catch {
            try? saida.close()
            throw error
        }
        try receberAudio(destino, gravacao)
    }

    private static func enviarConfirmando(_ dados: Data, pela sessao: WCSession) async throws {
        try Task.checkCancellation()
        guard sessao.isReachable, dados.count <= ParteDoRelogio.bytesPorMensagem else {
            throw CocoaError(.userCancelled)
        }
        let espera = EsperaDeResposta()
        let prazo = Task {
            try await Task.sleep(for: .seconds(30))
            espera.terminar(.failure(CocoaError(.userCancelled)))
        }
        defer { prazo.cancel() }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuacao: CheckedContinuation<Void, any Error>) in
                espera.comecar(continuacao)
                // `@Sendable`: o sistema responde numa fila dele, e sem isto o Swift derruba o app ali.
                sessao.sendMessageData(dados, replyHandler: { @Sendable resposta in
                    espera.terminar(resposta == Data([1]) ? .success(()) : .failure(CocoaError(.fileWriteUnknown)))
                }, errorHandler: { @Sendable erro in espera.terminar(.failure(erro)) })
            }
        } onCancel: {
            espera.terminar(.failure(CancellationError()))
        }
    }

    /// A resposta pode vir, falhar ou nunca chegar: o outro simulador foi desligado no meio. Vale a primeira.
    private final class EsperaDeResposta: @unchecked Sendable {
        private let trava = NSLock()
        private var continuacao: CheckedContinuation<Void, any Error>?
        private var resultado: Result<Void, any Error>?

        func comecar(_ nova: CheckedContinuation<Void, any Error>) {
            let jaTem = trava.withLock {
                if resultado == nil { continuacao = nova }
                return resultado
            }
            if let jaTem { nova.resume(with: jaTem) }
        }

        func terminar(_ novo: Result<Void, any Error>) {
            let quem = trava.withLock { () -> CheckedContinuation<Void, any Error>? in
                guard resultado == nil else { return nil }
                resultado = novo
                defer { continuacao = nil }
                return continuacao
            }
            quem?.resume(with: novo)
        }
    }
    #endif
}
