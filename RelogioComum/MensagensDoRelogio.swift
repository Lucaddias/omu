import Foundation

struct AtualizacaoDoIPhone: Codable, Equatable, Sendable {
    let id: UUID
    let revisao: Int
    let conteudo: Conteudo

    enum Conteudo: Codable, Equatable, Sendable {
        case salva(SituacaoDoRelogio, ConversaNoRelogio?)
        case apagada
        case importacaoFalhou(String)
    }
}

enum MensagemDoRelogio: Codable, Equatable, Sendable {
    case atualizar(AtualizacaoDoIPhone)
    case consultar([UUID])
}

struct ParteDoRelogio: Codable, Sendable {
    // O JSON codifica Data em Base64. Com 40 KiB sobram mais de 11 KB para o envelope e os metadados.
    static let bytesPorParte = 40 * 1024
    static let bytesPorMensagem = 65_000
    static let maximoDePartes = 12_000

    let envio: UUID
    let indice: Int
    let total: Int
    let dados: Data

    static func dividir(_ dados: Data, envio: UUID) throws -> [Self] {
        let total = max(1, (dados.count + bytesPorParte - 1) / bytesPorParte)
        guard total <= maximoDePartes else { throw CocoaError(.fileWriteOutOfSpace) }
        return (0..<total).map { indice in
            let inicio = indice * bytesPorParte
            return Self(
                envio: envio, indice: indice, total: total,
                dados: dados.subdata(in: inicio..<min(inicio + bytesPorParte, dados.count))
            )
        }
    }

    func codificar() throws -> Data {
        let dados = try JSONEncoder().encode(self)
        guard dados.count <= Self.bytesPorMensagem else { throw CocoaError(.fileWriteUnknown) }
        return dados
    }
}

/// Cada parte é atômica. O consumidor pode falhar e receber a última parte de novo sem reconstruir as anteriores.
/// Se o mesmo envio volta com outro conteúdo, vale o novo, e a montagem recomeça.
final class JuntadorDePartesDoRelogio: @unchecked Sendable {
    let raiz: URL
    private let trava = NSLock()

    init(raiz: URL) {
        self.raiz = raiz
        esquecer(antesDe: Date.now.addingTimeInterval(-7 * 24 * 3_600))
    }

    /// O que ficou pela metade e ninguém voltou para terminar.
    func esquecer(antesDe limite: Date) {
        let pastas = (try? FileManager.default.contentsOfDirectory(at: raiz, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for pasta in pastas {
            let data = (try? pasta.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
            if let data, data < limite { try? FileManager.default.removeItem(at: pasta) }
        }
    }

    @discardableResult
    func receber(_ parte: ParteDoRelogio, concluir: (URL) throws -> Void) throws -> Bool {
        trava.lock()
        defer { trava.unlock() }
        guard parte.total > 0, parte.total <= ParteDoRelogio.maximoDePartes,
              (0..<parte.total).contains(parte.indice), parte.dados.count <= ParteDoRelogio.bytesPorParte
        else { throw CocoaError(.fileReadCorruptFile) }

        let arquivos = FileManager.default
        let pasta = raiz.appending(path: parte.envio.uuidString, directoryHint: .isDirectory)
        let identificador = pasta.appending(path: "total")
        let destino = pasta.appending(path: "\(parte.indice).parte")
        let total = Data(String(parte.total).utf8)
        let totalDeAntes = try? Data(contentsOf: identificador), parteDeAntes = try? Data(contentsOf: destino)
        if (totalDeAntes ?? total) != total || (parteDeAntes ?? parte.dados) != parte.dados {
            try arquivos.removeItem(at: pasta)
        }
        try arquivos.createDirectory(at: pasta, withIntermediateDirectories: true)
        try total.write(to: identificador, options: .atomic)
        try parte.dados.write(to: destino, options: .atomic)
        guard try arquivos.contentsOfDirectory(atPath: pasta.path).filter({ $0.hasSuffix(".parte") }).count
            == parte.total else { return false }

        let completo = pasta.appending(path: "completo")
        try Data().write(to: completo, options: .atomic)
        let saida = try FileHandle(forWritingTo: completo)
        do {
            for indice in 0..<parte.total {
                try saida.write(contentsOf: Data(contentsOf: pasta.appending(path: "\(indice).parte")))
            }
            try saida.close()
        } catch {
            try? saida.close()
            throw error
        }
        try concluir(completo)
        try arquivos.removeItem(at: pasta)
        return true
    }
}

@MainActor
protocol TransporteDoRelogio: AnyObject {
    var disponivel: Bool { get }
    /// O outro aparelho está ao alcance agora. O que o sistema já tem na fila só anda enquanto ele estiver.
    var aoAlcance: Bool { get }
    var audiosNaFila: Set<UUID> { get }
    var aoMudar: @MainActor () -> Void { get set }
    var aoChegar: @MainActor () -> Void { get set }
    var aoFalharAudio: @MainActor (UUID) -> Void { get set }
    func ativar()
    func enviar(_ arquivo: URL, gravacao: GravacaoDoRelogio) throws
    func enviar(_ mensagem: MensagemDoRelogio, envio: UUID) throws
    func cancelarAudio(_ id: UUID)
}

extension TransporteDoRelogio {
    var aoAlcance: Bool { disponivel }
    var aoFalharAudio: @MainActor (UUID) -> Void {
        get { { _ in } }
        set {}
    }
}
