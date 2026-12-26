import Foundation
import PapagaioCore
@testable import OmuIOS

@MainActor
final class TransporteDeMentira: TransporteDoRelogio {
    var disponivel: Bool
    var aoAlcance: Bool { disponivel }
    var audiosNaFila: Set<UUID> = []
    private(set) var ativado = false
    private(set) var mensagensEnviadas: [MensagemDoRelogio] = []
    var aoEnviar: (@MainActor (MensagemDoRelogio) -> Void)?

    var aoMudar: @MainActor () -> Void = {}
    var aoChegar: @MainActor () -> Void = {}
    var aoFalharAudio: @MainActor (UUID) -> Void = { _ in }

    init(disponivel: Bool = true) {
        self.disponivel = disponivel
    }

    var atualizacoes: [AtualizacaoDoIPhone] {
        mensagensEnviadas.compactMap {
            guard case let .atualizar(atualizacao) = $0 else { return nil }
            return atualizacao
        }
    }

    func ativar() {
        ativado = true
    }

    func enviar(_ arquivo: URL, gravacao: GravacaoDoRelogio) throws {
        guard disponivel else { throw CocoaError(.userCancelled) }
    }

    func enviar(_ mensagem: MensagemDoRelogio, envio: UUID) throws {
        guard disponivel else { throw CocoaError(.userCancelled) }
        aoEnviar?(mensagem)
        mensagensEnviadas.append(mensagem)
    }

    func cancelarAudio(_ id: UUID) {}

    func mudarDisponibilidade(_ nova: Bool) {
        disponivel = nova
        aoMudar()
    }
}

enum ApoioDoRelogio {
    static func comPastaTemporaria<T>(_ corpo: (URL) throws -> T) throws -> T {
        let pasta = FileManager.default.temporaryDirectory
            .appending(path: "OmuRelogioTests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }
        return try corpo(pasta)
    }

    static func gravacao(
        id: UUID = UUID(),
        criadaEm: Date = Date(timeIntervalSince1970: 1_760_000_000),
        duracao: TimeInterval = 3,
        marcas: [MarcaDoRelogio] = [],
        formato: FormatoDeAudioDoRelogio = .wav
    ) -> GravacaoDoRelogio {
        GravacaoDoRelogio(id: id, criadaEm: criadaEm, duracao: duracao, marcas: marcas, formato: formato)
    }

    static func gravarVoz(em url: URL, duracao: TimeInterval = 2) throws {
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try SementesDeConversas.gravarVozSintetica(em: url, duracao: duracao)
    }

    static func entregarAudio(
        em raiz: URL,
        gravacao: GravacaoDoRelogio,
        duracaoDaVoz: TimeInterval? = nil
    ) throws {
        let pasta = raiz.appending(path: "Relogio", directoryHint: .isDirectory)
        let origem = raiz.appending(path: "origem-\(UUID().uuidString).\(gravacao.formato.rawValue)")
        try gravarVoz(em: origem, duracao: duracaoDaVoz ?? max(1, gravacao.duracao))
        let caixa = CaixaDeAudioDoRelogio(raiz: pasta.appending(path: "Audios", directoryHint: .isDirectory))
        try caixa.receber(origem, gravacao: gravacao)
    }

    static func entregarDadosInvalidos(
        em raiz: URL,
        gravacao: GravacaoDoRelogio,
        dados: Data = Data("isto não é áudio".utf8)
    ) throws {
        let pasta = raiz.appending(path: "Relogio", directoryHint: .isDirectory)
        let origem = raiz.appending(path: "invalido-\(UUID().uuidString).\(gravacao.formato.rawValue)")
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
        try dados.write(to: origem, options: .atomic)
        let caixa = CaixaDeAudioDoRelogio(raiz: pasta.appending(path: "Audios", directoryHint: .isDirectory))
        try caixa.receber(origem, gravacao: gravacao)
    }

    static func entregarConsulta(_ ids: [UUID], em raiz: URL) throws {
        let correio = CorreioDoRelogio(
            raiz: raiz.appending(path: "Relogio/Correio", directoryHint: .isDirectory)
        )
        try correio.receber(.consultar(ids))
    }

    static func lerRegistro(em raiz: URL) throws -> RelogioIOS.Registro {
        let url = raiz.appending(path: "Relogio/registro.json")
        return try JSONDecoder().decode(RelogioIOS.Registro.self, from: Data(contentsOf: url))
    }

    static func gravarRegistro(_ registro: RelogioIOS.Registro, em raiz: URL) throws {
        let url = raiz.appending(path: "Relogio/registro.json")
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(), withIntermediateDirectories: true
        )
        try JSONEncoder().encode(registro).write(to: url, options: .atomic)
    }

    static func caminhoDaCaixa(em raiz: URL) -> URL {
        raiz.appending(path: "Relogio/Audios", directoryHint: .isDirectory)
    }
}
