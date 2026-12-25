import Foundation
import SwiftData

/// Onde o termo buscado apareceu numa conversa: um lugar por conversa, de preferência onde foi dito.
public struct AchadoDaBusca: Identifiable, Hashable, Sendable {
    public enum Origem: String, Sendable { case titulo, resumo, fala, nota }

    public let cartao: CartaoDaConversa
    public let origem: Origem
    /// Recorte em volta do termo, sem cortar palavra, com "…" onde cortou.
    public let texto: String
    /// Segundo do áudio, em fala e nota.
    public let inicio: TimeInterval?
    /// Só em fala.
    public let trechoID: UUID?
    /// O título também tem o termo, qualquer que seja a origem.
    public let tituloCasa: Bool
    /// Quantos trechos da transcrição têm o termo.
    public let falasComTermo: Int

    public var id: ArquivoID { cartao.id }

    public init(
        cartao: CartaoDaConversa,
        origem: Origem,
        texto: String,
        inicio: TimeInterval? = nil,
        trechoID: UUID? = nil,
        tituloCasa: Bool = false,
        falasComTermo: Int = 0
    ) {
        self.cartao = cartao
        self.origem = origem
        self.texto = texto
        self.inicio = inicio
        self.trechoID = trechoID
        self.tituloCasa = tituloCasa
        self.falasComTermo = falasComTermo
    }
}

/// A regra da busca em memória, para as conversas de equipe, que não estão no banco local.
///
/// Em cada conversa vale onde a palavra foi dita: a fala mais cedo, depois nota, resumo e, quando nada mais
/// casa, o título. Na lista, quem tem o termo no título vem primeiro; o resto segue a ordem de entrada na
/// biblioteca.
public enum BuscaDeConversas {
    static let tamanhoDoRecorte = 160

    public static func buscar(
        termo: String, em arquivos: [Arquivo], limite: Int = 200
    ) -> [AchadoDaBusca] {
        guard let termo = normalizar(termo) else { return [] }
        let conversas = arquivos
            .map { (arquivo: $0, cartao: CartaoDaConversa($0)) }
            .sorted { $0.cartao.posicao < $1.cartao.posicao }
        return reunir(conversas, limite: limite) {
            contem($0.cartao.titulo, termo)
        } procurar: { conversa, tituloCasa in
            // Quem cancelou já não vai olhar o resultado: não vale varrer o resto das falas.
            guard !Task.isCancelled else { return nil }
            return achado(em: conversa.arquivo, conversa.cartao, termo, tituloCasa: tituloCasa)
        }
    }

    /// `nil` quando o termo não está no texto.
    public static func recorte(
        _ texto: String, em termo: String, limite: Int = 160
    ) -> String? {
        let linha = texto.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let achado = intervalo(de: termo, em: linha) else { return nil }

        let letras = Array(linha)
        guard letras.count > limite else { return linha }
        let inicio = linha.distance(from: linha.startIndex, to: achado.lowerBound)
        let fim = linha.distance(from: linha.startIndex, to: achado.upperBound)

        // Reserva as duas reticências. Um pouco mais de texto depois do termo do que antes: é para lá que
        // a frase continua. O que sobrar de um lado vai para o outro.
        let folga = max(0, limite - 2 - (fim - inicio))
        var depois = min(letras.count - fim, folga * 3 / 5)
        let antes = min(inicio, folga - depois)
        depois = min(letras.count - fim, folga - antes)
        var de = inicio - antes
        var ate = max(fim + depois, de + 1)

        // Recua até uma borda de palavra. Sem borda por perto (um endereço, um idioma sem espaços), corta.
        if de > 0, letras[de - 1] != " ", let espaco = letras[de..<inicio].firstIndex(of: " ") {
            de = espaco + 1
        }
        if ate < letras.count, letras[ate] != " ", let espaco = letras[fim..<ate].lastIndex(of: " ") {
            ate = espaco
        }
        if de < inicio, letras[de] == " " { de += 1 }
        let trecho = String(letras[de..<ate])
        return (de > 0 ? "…" : "") + (ate < letras.count ? trecho.comReticencias() : trecho)
    }

    /// Onde destacar o termo num texto, com a mesma regra da busca: sem diferenciar caixa nem acento.
    public static func intervalo(de termo: String, em texto: String) -> Range<String.Index>? {
        normalizar(termo).flatMap { texto.localizedStandardRange(of: $0) }
    }

    // MARK: - Regra comum ao banco e à memória

    /// `nil` quando não sobra nada para buscar.
    static func normalizar(_ termo: String) -> String? {
        let limpo = termo.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return limpo.isEmpty ? nil : limpo
    }

    /// `conversas` chega na ordem de entrada. Quem tem o termo no título passa à frente, e a procura para
    /// assim que o limite enche.
    static func reunir<Conversa>(
        _ conversas: [Conversa],
        limite: Int,
        tituloCasa: (Conversa) -> Bool,
        procurar: (Conversa, _ tituloCasa: Bool) throws -> AchadoDaBusca?
    ) rethrows -> [AchadoDaBusca] {
        let casam = conversas.map(tituloCasa)
        var achados: [AchadoDaBusca] = []
        for casa in [true, false] {
            for (conversa, casou) in zip(conversas, casam) where casou == casa {
                guard achados.count < limite else { return achados }
                if let achado = try procurar(conversa, casa) { achados.append(achado) }
            }
        }
        return achados
    }

    static func contem(_ texto: String, _ termo: String) -> Bool {
        texto.localizedStandardContains(termo)
    }

    /// O banco e a memória podem discordar numa letra exótica; aí vale o começo do texto.
    static func recorteOuComeco(_ texto: String, _ termo: String) -> String {
        recorte(texto, em: termo, limite: tamanhoDoRecorte)
            ?? texto.comecoEmUmaLinha(ate: tamanhoDoRecorte)
    }

    private static func achado(
        em arquivo: Arquivo, _ cartao: CartaoDaConversa, _ termo: String, tituloCasa: Bool
    ) -> AchadoDaBusca? {
        let falas = arquivo.trechos.filter { contem($0.texto, termo) }
        func achado(
            _ origem: AchadoDaBusca.Origem, _ texto: String, inicio: TimeInterval? = nil, trecho: UUID? = nil
        ) -> AchadoDaBusca {
            AchadoDaBusca(
                cartao: cartao, origem: origem, texto: recorteOuComeco(texto, termo), inicio: inicio,
                trechoID: trecho, tituloCasa: tituloCasa, falasComTermo: falas.count
            )
        }
        if let fala = falas.min(by: Trecho.vemAntes) {
            return achado(.fala, fala.texto, inicio: fala.start, trecho: fala.id)
        }
        // `min` devolve a primeira entre as empatadas: a ordem da lista é a da interface.
        if let nota = arquivo.notas.lazy.filter({ contem($0.texto, termo) }).min(by: { $0.start < $1.start }) {
            return achado(.nota, nota.texto, inicio: nota.start)
        }
        if let resumo = arquivo.resumo {
            if contem(resumo.visaoGeral, termo) { return achado(.resumo, resumo.visaoGeral) }
            if let item = ItemDoResumo.todos(de: resumo).first(where: { $0.contem(termo) }) {
                return achado(.resumo, item.legivel)
            }
        }
        return tituloCasa ? achado(.titulo, cartao.titulo) : nil
    }
}

/// Tema, citação ou próximo passo, com os campos em que se busca e o texto como a pessoa o lê.
struct ItemDoResumo {
    let tipo: String
    let texto: String
    let detalhe: String?

    func contem(_ termo: String) -> Bool {
        BuscaDeConversas.contem(texto, termo) || detalhe.map { BuscaDeConversas.contem($0, termo) } == true
    }

    var legivel: String {
        guard let detalhe, !detalhe.isEmpty else { return texto }
        return tipo == TipoDeInsight.proximoPasso ? "\(texto) (\(detalhe))" : "\(texto): \(detalhe)"
    }

    /// Na ordem em que o banco os guarda.
    static func todos(de resumo: Resumo) -> [ItemDoResumo] {
        resumo.temas.map { ItemDoResumo(tipo: TipoDeInsight.tema, texto: $0.titulo, detalhe: $0.detalhe) }
            + resumo.citacoes.map { ItemDoResumo(tipo: TipoDeInsight.citacao, texto: $0.texto, detalhe: nil) }
            + resumo.proximosPassos.map {
                ItemDoResumo(tipo: TipoDeInsight.proximoPasso, texto: $0.descricao, detalhe: $0.responsavel)
            }
    }
}

// MARK: - No banco

extension SwiftDataRepository {
    /// Mesma regra de `BuscaDeConversas`, com o recorte de onde o termo apareceu. Cancelável entre as
    /// consultas, porque roda a cada pausa na digitação, e fora do ator, para uma busca longa não segurar
    /// quem está abrindo uma conversa.
    ///
    /// Termo raro sai numa consulta só. Um termo comum está em milhares de falas, e trazer todas (com as
    /// palavras de cada uma) para mostrar a primeira custaria segundos: aí a procura é conversa a conversa,
    /// da mais nova para a mais velha, e para no limite.
    public nonisolated func buscarCartoes(
        termo: String, espaco: EspacoID, limite: Int = 200
    ) async throws -> [AchadoDaBusca] {
        guard let termo = BuscaDeConversas.normalizar(termo) else { return [] }
        let alvo = espaco.rawValue
        let leitor = LeitorDeCartoes(modelContainer)
        let conversas = try leitor.maisNovasPrimeiro(
            #Predicate { $0.espaco?.id == alvo && $0.apagadoEm == nil }
        )
        guard !conversas.isEmpty else { return [] }
        try Task.checkCancellation()
        let contagens = try leitor.contagens(de: conversas)
        try Task.checkCancellation()
        let itens = try leitor.itensDoResumo(com: termo)
        try Task.checkCancellation()
        let notas = try leitor.notas(com: termo)
        try Task.checkCancellation()
        let raras = try leitor.falas(com: termo, seForemMenosDe: 100)

        return try BuscaDeConversas.reunir(conversas, limite: limite) {
            BuscaDeConversas.contem(CartaoDaConversa.tituloExibido($0), termo)
        } procurar: { conversa, tituloCasa in
            try Task.checkCancellation()
            let id = conversa.persistentModelID
            let falas = try raras.map { $0[id] } ?? leitor.falas(com: termo, de: id, contagens)
            func achado(
                _ origem: AchadoDaBusca.Origem, _ texto: String, inicio: TimeInterval? = nil, trecho: UUID? = nil
            ) throws -> AchadoDaBusca {
                AchadoDaBusca(
                    cartao: try leitor.cartao(conversa, contagens),
                    origem: origem,
                    texto: BuscaDeConversas.recorteOuComeco(texto, termo),
                    inicio: inicio,
                    trechoID: trecho,
                    tituloCasa: tituloCasa,
                    falasComTermo: falas?.quantidade ?? 0
                )
            }
            if let fala = falas?.primeira {
                return try achado(.fala, fala.texto, inicio: fala.start, trecho: fala.id)
            }
            if let nota = notas[id] {
                return try achado(.nota, nota.texto, inicio: nota.start)
            }
            if conversa.temResumo, BuscaDeConversas.contem(conversa.resumoVisaoGeral, termo) {
                return try achado(.resumo, conversa.resumoVisaoGeral)
            }
            if conversa.temResumo, let item = itens[id] {
                return try achado(.resumo, item.legivel)
            }
            return tituloCasa ? try achado(.titulo, CartaoDaConversa.tituloExibido(conversa)) : nil
        }
    }
}

extension LeitorDeCartoes {
    /// Na ordem da lista, antes de haver cartão.
    func maisNovasPrimeiro(_ predicado: Predicate<ArquivoPersistido>) throws -> [ArquivoPersistido] {
        try contexto.fetch(FetchDescriptor(predicate: predicado))
            .map { (conversa: $0, posicao: PosicaoNaLista(data: $0.importadoEm ?? $0.criadoEm, id: $0.id)) }
            .sorted { $0.posicao < $1.posicao }
            .map(\.conversa)
    }

    /// O item mais alto do resumo de cada conversa que contém o termo.
    func itensDoResumo(com termo: String) throws -> [PersistentIdentifier: ItemDoResumo] {
        var melhores: [PersistentIdentifier: InsightPersistido] = [:]
        for item in try contexto.fetch(FetchDescriptor<InsightPersistido>(predicate: #Predicate {
            $0.texto.localizedStandardContains(termo) || $0.detalhe?.localizedStandardContains(termo) == true
        })) {
            guard let conversa = item.arquivo?.persistentModelID else { continue }
            if let atual = melhores[conversa], atual.ordem <= item.ordem { continue }
            melhores[conversa] = item
        }
        return melhores.mapValues { ItemDoResumo(tipo: $0.tipo, texto: $0.texto, detalhe: $0.detalhe) }
    }

    /// A primeira nota de cada conversa que contém o termo.
    func notas(com termo: String) throws -> [PersistentIdentifier: NotaPersistida] {
        var melhores: [PersistentIdentifier: NotaPersistida] = [:]
        for nota in try contexto.fetch(FetchDescriptor<NotaPersistida>(predicate: #Predicate {
            $0.texto.localizedStandardContains(termo)
        })) {
            guard let conversa = nota.arquivo?.persistentModelID else { continue }
            if let atual = melhores[conversa], (atual.start, atual.ordem) <= (nota.start, nota.ordem) { continue }
            melhores[conversa] = nota
        }
        return melhores
    }

    struct FalasComTermo {
        /// A mais cedo.
        let primeira: TrechoPersistido
        var quantidade: Int
    }

    /// As falas com o termo, por conversa; `nil` quando ele é comum demais para trazer todas.
    func falas(com termo: String, seForemMenosDe teto: Int) throws -> [PersistentIdentifier: FalasComTermo]? {
        var descritor = FetchDescriptor<TrechoPersistido>(
            predicate: #Predicate { $0.texto.localizedStandardContains(termo) }
        )
        descritor.fetchLimit = teto
        let achadas = try contexto.fetch(descritor)
        guard achadas.count < teto else { return nil }
        var porConversa: [PersistentIdentifier: FalasComTermo] = [:]
        for fala in achadas.sorted(using: Self.ordemDaConversa) {
            guard let conversa = fala.arquivo?.persistentModelID else { continue }
            porConversa[conversa, default: FalasComTermo(primeira: fala, quantidade: 0)].quantidade += 1
        }
        return porConversa
    }

    /// Conta pelas chaves, que não trazem as palavras, e lê só a primeira fala.
    func falas(
        com termo: String, de conversa: PersistentIdentifier, _ contagens: Contagens
    ) throws -> FalasComTermo? {
        guard contagens.comTrecho.contains(conversa) else { return nil }
        var descritor = FetchDescriptor(
            predicate: try predicadoDasFalas(de: conversa, com: termo), sortBy: Self.ordemDaConversa
        )
        // Sem isto o SwiftData recusa ordenar chaves.
        descritor.includePendingChanges = false
        let chaves = try contexto.fetchIdentifiers(descritor)
        guard let chave = chaves.first else { return nil }
        // Outra consulta, e não `model(for:)`: a conversa pode ter sido apagada nesse meio-tempo, e tocar num
        // objeto que saiu do banco derruba o app.
        let falas = try contexto.fetch(FetchDescriptor<TrechoPersistido>(
            predicate: #Predicate { $0.persistentModelID == chave }
        ))
        return falas.first.map { FalasComTermo(primeira: $0, quantidade: chaves.count) }
    }
}
