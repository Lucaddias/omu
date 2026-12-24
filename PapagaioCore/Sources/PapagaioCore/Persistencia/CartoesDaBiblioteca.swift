import Foundation
import SwiftData

/// O que a lista mostra, sem materializar a transcrição.
public struct CartaoDaConversa: Identifiable, Hashable, Sendable {
    /// Teto da prévia, em caracteres.
    static let tamanhoDaPrevia = 200

    public let id: ArquivoID
    /// O que a interface mostra: o título da pessoa; senão o do resumo; senão o provisório.
    public var titulo: String
    public var tituloManual: Bool
    public var criadoEm: Date
    public var importadoEm: Date?
    public var duracao: TimeInterval
    public var pastaRelativa: String
    /// Visão geral, ou o começo da primeira fala, numa linha só.
    public var previa: String?
    public var temResumo: Bool
    /// Existe ao menos um trecho.
    public var temTranscricao: Bool
    /// Uma transcrição que terminou sem achar fala também conta.
    public var foiTranscrita: Bool
    public var quantidadeDeNotas: Int
    public var apagadoEm: Date?

    public var entradaNaBiblioteca: Date { importadoEm ?? criadoEm }
    public var semAudio: Bool { pastaRelativa.isEmpty }

    /// Para as conversas de equipe, que não estão no banco local, e para atualizar um cartão só.
    public init(_ arquivo: Arquivo) {
        id = arquivo.id
        tituloManual = arquivo.tituloManual == true
        titulo = Self.tituloExibido(
            arquivo.titulo, manual: tituloManual, doResumo: arquivo.resumo?.titulo
        )
        criadoEm = arquivo.criadoEm
        importadoEm = arquivo.importadoEm
        duracao = arquivo.duracao
        pastaRelativa = arquivo.pastaRelativa
        previa = Self.previa(visaoGeral: arquivo.resumo?.visaoGeral) {
            arquivo.trechos.lazy.filter { !$0.texto.isEmpty }.min(by: Trecho.vemAntes)?.texto
        }
        temResumo = arquivo.resumo != nil
        temTranscricao = !arquivo.trechos.isEmpty
        foiTranscrita = arquivo.engineTranscricao != nil || temTranscricao
        quantidadeDeNotas = arquivo.notas.count
        apagadoEm = arquivo.apagadoEm
    }

    init(
        _ p: ArquivoPersistido,
        temTranscricao: Bool,
        quantidadeDeNotas: Int,
        primeiraFala: () throws -> String?
    ) rethrows {
        id = ArquivoID(rawValue: p.id)
        tituloManual = p.tituloManual == true
        titulo = Self.tituloExibido(p)
        criadoEm = p.criadoEm
        importadoEm = p.importadoEm
        duracao = p.duracao
        pastaRelativa = p.pastaRelativa
        previa = try Self.previa(
            visaoGeral: p.temResumo ? p.resumoVisaoGeral : nil,
            primeiraFala: primeiraFala
        )
        temResumo = p.temResumo
        self.temTranscricao = temTranscricao
        foiTranscrita = p.engineTranscricao != nil || temTranscricao
        self.quantidadeDeNotas = quantidadeDeNotas
        apagadoEm = p.apagadoEm
    }

    static func tituloExibido(_ titulo: String, manual: Bool, doResumo: String?) -> String {
        let proprio = titulo.trimmingCharacters(in: .whitespacesAndNewlines)
        if manual, !proprio.isEmpty { return proprio }
        let gerado = doResumo?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return gerado.isEmpty ? proprio : gerado
    }

    static func tituloExibido(_ p: ArquivoPersistido) -> String {
        tituloExibido(
            p.titulo,
            manual: p.tituloManual == true,
            doResumo: p.temResumo ? p.resumoTitulo.removendoPrefixoAta() : nil
        )
    }

    private static func previa(
        visaoGeral: String?, primeiraFala: () throws -> String?
    ) rethrows -> String? {
        if let visaoGeral {
            let linha = visaoGeral.comecoEmUmaLinha(ate: tamanhoDaPrevia)
            if !linha.isEmpty { return linha }
        }
        let linha = try primeiraFala()?.comecoEmUmaLinha(ate: tamanhoDaPrevia) ?? ""
        return linha.isEmpty ? nil : linha
    }

    var posicao: PosicaoNaLista { PosicaoNaLista(data: entradaNaBiblioteca, id: id.rawValue) }
}

/// Mais novo primeiro. O desempate evita que linhas da mesma data troquem de lugar a cada carga.
struct PosicaoNaLista: Comparable {
    let data: Date
    let id: UUID

    static func < (a: PosicaoNaLista, b: PosicaoNaLista) -> Bool {
        a.data == b.data ? a.id.uuidString < b.id.uuidString : a.data > b.data
    }
}

extension Trecho {
    /// Ordem da conversa com desempate: microfone e sistema podem começar no mesmo instante.
    static func vemAntes(_ a: Trecho, _ b: Trecho) -> Bool {
        if a.start != b.start { return a.start < b.start }
        if a.end != b.end { return a.end < b.end }
        return a.id.uuidString < b.id.uuidString
    }
}

extension String {
    /// Palavras inteiras numa linha só, até `limite` caracteres; "…" quando sobrou texto.
    func comecoEmUmaLinha(ate limite: Int) -> String {
        var linha = ""
        var tamanho = 0
        var resto = self[...]
        while let inicio = resto.firstIndex(where: { !$0.isWhitespace }) {
            let fim = resto[inicio...].firstIndex(where: \.isWhitespace) ?? resto.endIndex
            let palavra = resto[inicio..<fim]
            let custo = palavra.count + (linha.isEmpty ? 0 : 1)
            guard tamanho + custo <= limite else {
                // Uma palavra maior que a linha inteira é cortada: a alternativa seria não mostrar nada.
                if linha.isEmpty { linha = String(palavra.prefix(limite)) }
                return linha.comReticencias()
            }
            if !linha.isEmpty { linha += " " }
            linha += palavra
            tamanho += custo
            resto = resto[fim...]
        }
        return linha
    }

    /// Troca a pontuação solta do fim por reticências: "prazo," vira "prazo…".
    func comReticencias() -> String {
        var corpo = self[...]
        while let ultimo = corpo.last, ultimo.isWhitespace || ",;:.-–—…".contains(ultimo) {
            corpo.removeLast()
        }
        return corpo + "…"
    }
}

// MARK: - Leitura

extension SwiftDataRepository {
    /// Conversas ativas, a que entrou por último primeiro. Fora do ator: a carga da lista não espera uma
    /// gravação em curso no banco, nem a atrasa.
    public nonisolated func listarCartoes(espaco: EspacoID) async throws -> [CartaoDaConversa] {
        let alvo = espaco.rawValue
        return try LeitorDeCartoes(modelContainer)
            .cartoes(#Predicate { $0.espaco?.id == alvo && $0.apagadoEm == nil })
            .sorted { $0.posicao < $1.posicao }
    }

    /// Conversas na lixeira, a apagada por último primeiro.
    public nonisolated func listarCartoesNaLixeira(espaco: EspacoID) async throws -> [CartaoDaConversa] {
        let alvo = espaco.rawValue
        return try LeitorDeCartoes(modelContainer)
            .cartoes(#Predicate { $0.espaco?.id == alvo && $0.apagadoEm != nil })
            .sorted {
                PosicaoNaLista(data: $0.apagadoEm ?? .distantPast, id: $0.id.rawValue)
                    < PosicaoNaLista(data: $1.apagadoEm ?? .distantPast, id: $1.id.rawValue)
            }
    }

    /// O cartão de uma conversa, ativa ou na lixeira.
    public nonisolated func cartao(id: ArquivoID) async throws -> CartaoDaConversa? {
        let alvo = id.rawValue
        return try LeitorDeCartoes(modelContainer).cartoes(#Predicate { $0.id == alvo }).first
    }
}

/// Consultas da lista, num contexto que morre com a operação: o do repositório vive o app inteiro e
/// seguraria cada objeto lido.
///
/// O que importa para o custo, medido com 300 conversas de 120 falas:
/// - a relação `trechos` nunca é lida: criar os objetos custa segundos e centenas de MB;
/// - as falas de uma conversa saem por `predicadoDasFalas`, que usa o índice da relação;
/// - `propertiesToFetch` não adianta: o SwiftData traz todas as colunas do mesmo jeito.
struct LeitorDeCartoes {
    let contexto: ModelContext
    /// O SwiftData só aceita `!` num predicado a partir do 27; antes, a consulta lança erro.
    let aceitaDesembrulhar: Bool

    static var sistemaAceitaDesembrulhar: Bool {
        if #available(iOS 27, macOS 27, *) { true } else { false }
    }

    init(_ container: ModelContainer, aceitaDesembrulhar: Bool = Self.sistemaAceitaDesembrulhar) {
        contexto = ModelContext(container)
        self.aceitaDesembrulhar = aceitaDesembrulhar
    }

    func cartoes(_ predicado: Predicate<ArquivoPersistido>) throws -> [CartaoDaConversa] {
        let conversas = try contexto.fetch(FetchDescriptor(predicate: predicado))
        guard !conversas.isEmpty else { return [] }
        let contagens = try contagens(de: conversas)
        return try conversas.map { try cartao($0, contagens) }
    }

    struct Contagens {
        fileprivate(set) var comTrecho: Set<PersistentIdentifier> = []
        fileprivate(set) var notas: [PersistentIdentifier: Int] = [:]
    }

    /// Uma consulta por tabela, e não por conversa.
    func contagens(de conversas: [ArquivoPersistido]) throws -> Contagens {
        var contagens = Contagens()
        if conversas.count == 1 {
            // Uma conversa só: não vale ler as notas de todas.
            let alvo = conversas[0].persistentModelID
            var trechos = FetchDescriptor<TrechoPersistido>(
                predicate: #Predicate { $0.arquivo?.persistentModelID == alvo }
            )
            trechos.fetchLimit = 1
            if try contexto.fetchCount(trechos) > 0 { contagens.comTrecho = [alvo] }
            contagens.notas[alvo] = try contexto.fetchCount(FetchDescriptor<NotaPersistida>(
                predicate: #Predicate { $0.arquivo?.persistentModelID == alvo }
            ))
            return contagens
        }
        contagens.comTrecho = Set(try contexto.fetchIdentifiers(FetchDescriptor<ArquivoPersistido>(
            predicate: #Predicate { $0.trechos?.count != 0 }
        )))
        for nota in try contexto.fetch(FetchDescriptor<NotaPersistida>()) {
            if let conversa = nota.arquivo?.persistentModelID {
                contagens.notas[conversa, default: 0] += 1
            }
        }
        return contagens
    }

    func cartao(_ conversa: ArquivoPersistido, _ contagens: Contagens) throws -> CartaoDaConversa {
        let id = conversa.persistentModelID
        let temTranscricao = contagens.comTrecho.contains(id)
        return try CartaoDaConversa(
            conversa,
            temTranscricao: temTranscricao,
            quantidadeDeNotas: contagens.notas[id] ?? 0
        ) {
            temTranscricao ? try primeiraFala(de: id) : nil
        }
    }

    /// Só é pedida para quem não tem visão geral.
    func primeiraFala(de conversa: PersistentIdentifier) throws -> String? {
        var descritor = FetchDescriptor(
            predicate: try predicadoDasFalas(de: conversa), sortBy: Self.ordemDaConversa
        )
        descritor.fetchLimit = 1
        return try contexto.fetch(descritor).first?.texto
    }

    /// As falas de uma conversa que têm o termo; sem termo, as que têm algum texto.
    ///
    /// `arquivo!` vira `ZARQUIVO = ?` e usa o índice da relação. Sem ele resta `arquivo?`, um `CASE` que nenhum
    /// índice atende: cada conversa leria a tabela inteira, com as palavras de todas as falas. Pedindo só as
    /// chaves, o índice basta, e as falas são lidas por elas.
    func predicadoDasFalas(
        de conversa: PersistentIdentifier, com termo: String? = nil
    ) throws -> Predicate<TrechoPersistido> {
        if aceitaDesembrulhar {
            guard let termo else {
                return #Predicate { $0.arquivo!.persistentModelID == conversa && $0.texto != "" }
            }
            return #Predicate {
                $0.arquivo!.persistentModelID == conversa && $0.texto.localizedStandardContains(termo)
            }
        }
        let chaves = try contexto.fetchIdentifiers(FetchDescriptor<TrechoPersistido>(
            predicate: #Predicate { $0.arquivo?.persistentModelID == conversa }
        ))
        guard let termo else {
            return #Predicate { chaves.contains($0.persistentModelID) && $0.texto != "" }
        }
        return #Predicate { chaves.contains($0.persistentModelID) && $0.texto.localizedStandardContains(termo) }
    }

    /// A mesma ordem de `Trecho.vemAntes`.
    static var ordemDaConversa: [SortDescriptor<TrechoPersistido>] {
        [SortDescriptor(\.start), SortDescriptor(\.fim), SortDescriptor(\.id)]
    }
}
