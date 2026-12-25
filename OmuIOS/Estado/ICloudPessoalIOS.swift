import CoreData
import Foundation
import Observation
import os
import PapagaioCore

/// A biblioteca pessoal no iCloud: qual espaço é o comum entre os aparelhos,
/// quando reler o que chegou de fora e o áudio, que sobe à parte e só desce
/// quando a conversa é aberta.
@MainActor
@Observable
final class ICloudPessoalIOS {
    private static let logger = Logger(subsystem: "com.papagaio.Papagaio", category: "icloud")
    static let chaveDoEspaco = "omu.ios.espacoPessoal"
    private static let chaveDasRemocoes = "omu.ios.audiosPorRemover"

    private(set) var espaco: EspacoID
    private(set) var baixandoAudio: Set<ArquivoID> = []

    /// Desligado nos testes e quando não há container.
    let ligado: Bool

    @ObservationIgnored var aoMudarDeFora: @MainActor () async -> Void = {}
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let armazenamento: Armazenamento
    @ObservationIgnored private let audio: SincronizadorDeAudioNoICloud?
    @ObservationIgnored private var envio: Task<Void, Never>?
    @ObservationIgnored private var releitura: Task<Void, Never>?
    @ObservationIgnored private var observadores: [any NSObjectProtocol] = []

    init(ambiente: AmbienteOmuIOS, armazenamento: Armazenamento) {
        defaults = ambiente.defaults
        self.armazenamento = armazenamento
        ligado = ambiente.containerDoICloud != nil
        audio = ambiente.containerDoICloud.map {
            .padrao(armazenamento: armazenamento, identificadorDoContainer: $0)
        }
        espaco = Self.espacoSalvo(em: ambiente.defaults)
    }

    isolated deinit {
        observadores.forEach(NotificationCenter.default.removeObserver)
    }

    private static func espacoSalvo(em defaults: UserDefaults) -> EspacoID {
        if let texto = defaults.string(forKey: chaveDoEspaco), let uuid = UUID(uuidString: texto) {
            return EspacoID(rawValue: uuid)
        }
        let novo = EspacoID()
        defaults.set(novo.rawValue.uuidString, forKey: chaveDoEspaco)
        return novo
    }

    // MARK: - Espaço comum

    /// Combina com os outros aparelhos da conta qual é o espaço pessoal.
    /// Devolve `true` quando este aparelho passou a usar outro e a lista
    /// precisa ser relida.
    func combinarEspaco(com repositorio: SwiftDataRepository) async -> Bool {
        guard ligado else { return false }
        let local = espaco
        switch EspacoPessoalNoICloud.decidir(
            local: local,
            compartilhado: EspacoPessoalNoICloud.lerCompartilhado()
        ) {
        case .manter:
            return false
        case let .publicar(publicado):
            EspacoPessoalNoICloud.publicar(publicado)
            return false
        case let .adotar(comum):
            do {
                try await repositorio.moverArquivos(doEspaco: local, para: comum)
                defaults.set(comum.rawValue.uuidString, forKey: Self.chaveDoEspaco)
                espaco = comum
                // De novo: uma conversa pode ter sido guardada no espaço
                // antigo enquanto as outras se mudavam.
                try await repositorio.moverArquivos(doEspaco: local, para: comum)
                return true
            } catch {
                Self.logger.error(
                    "espaço pessoal do iCloud não adotado: \(error.localizedDescription, privacy: .public)"
                )
                return false
            }
        }
    }

    /// O espelho grava no banco o que chegou de outro aparelho, e a chave do
    /// espaço comum pode chegar depois da abertura. A lista é relida pouco
    /// depois, uma vez por rajada.
    func observar() {
        guard ligado, observadores.isEmpty else { return }
        for nome in [.NSPersistentStoreRemoteChange, NSUbiquitousKeyValueStore.didChangeExternallyNotification] {
            observadores.append(NotificationCenter.default.addObserver(
                forName: nome, object: nil, queue: .main
            ) { [weak self] _ in
                Task { @MainActor [weak self] in self?.agendarReleitura() }
            })
        }
    }

    private func agendarReleitura() {
        releitura?.cancel()
        releitura = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled else { return }
            await self?.aoMudarDeFora()
        }
    }

    // MARK: - Áudio

    func enviarPendentes(_ cartoes: [CartaoDaConversa]) {
        guard let audio else { return }
        let candidatos = cartoes.map { $0.semTranscricao(espaco: espaco) }
        let anterior = envio
        envio = Task(priority: .utility) {
            await anterior?.value
            await audio.enviarPendentes(candidatos)
        }
    }

    /// `true` quando, ao final, o áudio está neste aparelho.
    @discardableResult
    func baixarAudioSeNecessario(_ arquivo: Arquivo) async -> Bool {
        guard !arquivo.semAudio else { return false }
        if SincronizadorDeAudioNoICloud.audioPresente(arquivo, em: armazenamento) { return true }
        guard let audio, !baixandoAudio.contains(arquivo.id) else { return false }
        baixandoAudio.insert(arquivo.id)
        defer { baixandoAudio.remove(arquivo.id) }
        do {
            return try await audio.baixarSeNecessario(arquivo)
        } catch {
            Self.logger.error("áudio não baixado do iCloud: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    // MARK: - Áudio de conversa apagada para sempre

    /// Fica guardado até o iCloud confirmar: sem internet, vale na próxima vez.
    private var porRemover: [String] {
        get { defaults.stringArray(forKey: Self.chaveDasRemocoes) ?? [] }
        set { defaults.set(newValue.isEmpty ? nil : newValue, forKey: Self.chaveDasRemocoes) }
    }

    /// Antes de apagar a conversa do banco: depois disso, ninguém mais sabe
    /// que o áudio existe.
    func pedirRemocao(de id: ArquivoID) {
        guard ligado, !porRemover.contains(id.rawValue.uuidString) else { return }
        porRemover.append(id.rawValue.uuidString)
    }

    var remocoesPedidas: [ArquivoID] {
        porRemover.compactMap(UUID.init(uuidString:)).map(ArquivoID.init(rawValue:))
    }

    func desistirDaRemocao(de id: ArquivoID) {
        porRemover.removeAll { $0 == id.rawValue.uuidString }
    }

    /// Só as que já saíram do banco: a fila pode ter outra a caminho.
    func removerAudios(_ ids: [ArquivoID]) {
        guard let audio, !ids.isEmpty else { return }
        let anterior = envio
        envio = Task(priority: .utility) { [weak self] in
            // Depois do que estiver subindo: um envio que terminasse por
            // último traria o áudio de volta.
            await anterior?.value
            for id in ids where await audio.remover(id) {
                self?.desistirDaRemocao(de: id)
            }
        }
    }
}

extension CartaoDaConversa {
    /// O núcleo sincroniza áudio a partir de um `Arquivo`; para isso bastam
    /// a identidade e a pasta, sem ler a transcrição do banco.
    func semTranscricao(espaco: EspacoID) -> Arquivo {
        Arquivo(
            id: id, titulo: titulo, criadoEm: criadoEm, duracao: duracao,
            pastaRelativa: pastaRelativa, espaco: espaco, apagadoEm: apagadoEm, importadoEm: importadoEm
        )
    }
}
