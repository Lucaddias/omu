import Foundation

enum SituacaoDoRelogio: Codable, Equatable, Sendable {
    case gravando
    case esperandoIPhone
    case enviando
    case noIPhone
    case transcrevendo
    case abrirNoIPhone
    case pronta
    case falhou(String)

    /// O que já está na fila do sistema também só espera, enquanto o iPhone não estiver por perto.
    func exibida(iPhonePorPerto: Bool) -> SituacaoDoRelogio {
        self == .enviando && !iPhonePorPerto ? .esperandoIPhone : self
    }
}

struct FalaNoRelogio: Codable, Equatable, Sendable {
    let texto: String
    let voz: String?
    /// Em que lugar a voz apareceu: é o que escolhe a cor dela, a mesma do iPhone.
    let ordemDaVoz: Int?
    let inicio: TimeInterval
}

struct ConversaNoRelogio: Codable, Equatable, Sendable {
    let titulo: String
    let falas: [FalaNoRelogio]
    let resumo: String?
}

struct ArquivoDoRelogio: Codable, Equatable, Identifiable, Sendable {
    var gravacao: GravacaoDoRelogio
    var situacao: SituacaoDoRelogio = .gravando
    var confirmadaNoIPhone = false
    var conversa: ConversaNoRelogio?
    var ultimaRevisao: Int?
    var id: UUID { gravacao.id }
}

struct ArquivosDoRelogio: Sendable {
    let raiz: URL

    func pasta(_ id: UUID) -> URL {
        raiz.appending(path: id.uuidString, directoryHint: .isDirectory)
    }

    func audio(_ gravacao: GravacaoDoRelogio) -> URL {
        pasta(gravacao.id).appending(path: "audio.\(gravacao.formato.rawValue)")
    }

    func guardar(_ arquivo: ArquivoDoRelogio) throws {
        let pasta = pasta(arquivo.id)
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        try JSONEncoder().encode(arquivo).write(to: pasta.appending(path: "gravacao.json"), options: .atomic)
    }

    func ler(_ id: UUID) -> ArquivoDoRelogio? {
        guard let dados = try? Data(contentsOf: pasta(id).appending(path: "gravacao.json")) else { return nil }
        return try? JSONDecoder().decode(ArquivoDoRelogio.self, from: dados)
    }

    func listar() -> [ArquivoDoRelogio] {
        let pastas = (try? FileManager.default.contentsOfDirectory(atPath: raiz.path)) ?? []
        return pastas.compactMap(UUID.init(uuidString:)).compactMap(ler)
            .sorted { $0.gravacao.criadaEm > $1.gravacao.criadaEm }
    }

    func apagar(_ id: UUID) throws {
        try FileManager.default.removeItem(at: pasta(id))
    }
}
