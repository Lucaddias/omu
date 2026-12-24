import Foundation
import SwiftData
import Testing
@testable import PapagaioCore

private func repositorioDeTeste() throws -> SwiftDataRepository {
    SwiftDataRepository(modelContainer: try SwiftDataRepository.containerLocal(
        nome: "Cartoes-\(UUID().uuidString)", emMemoria: true
    ))
}

private func instante(_ segundos: Double) -> Date { Date(timeIntervalSinceReferenceDate: segundos) }

private func fala(_ inicio: Double, _ texto: String, palavras: Bool = false) -> Trecho {
    Trecho(
        start: inicio, end: inicio + 3, texto: texto, speaker: Speaker.eu,
        palavras: palavras ? [Palavra(start: inicio, end: inicio + 1, texto: "oi", falanteAcustico: "S1")] : []
    )
}

/// Um caso por combinação que muda o que o cartão mostra.
private func conversasVariadas(_ espaco: EspacoID) -> [Arquivo] {
    let resumo = Resumo(
        titulo: "Fechamento do lançamento", visaoGeral: "O time revisou\no que falta.\n\nSexta é o prazo.",
        temas: [Tema(titulo: "Prazo", detalhe: "Sexta, 18h")]
    )
    func arquivo(
        _ titulo: String, _ dia: Double, trechos: [Trecho] = [], notas: [NotaDaConversa] = [],
        resumo: Resumo? = nil, engine: String? = nil, importado: Date? = nil, semAudio: Bool = false, manual: Bool? = nil
    ) -> Arquivo {
        let id = ArquivoID()
        return Arquivo(
            id: id, titulo: titulo, criadoEm: instante(dia * 86_400), duracao: dia * 10,
            pastaRelativa: semAudio ? "" : Armazenamento.caminhoRelativo(id: id.rawValue), espaco: espaco,
            trechos: trechos, notas: notas, resumo: resumo, engineTranscricao: engine,
            importadoEm: importado, tituloManual: manual
        )
    }
    return [
        arquivo("Gravação das 9h", 1, trechos: [fala(4, "Bom dia.", palavras: true)], resumo: resumo, engine: "apple"),
        arquivo("Padaria Aurora", 2, trechos: [fala(0, "Obrigado")], resumo: resumo, engine: "apple", manual: true),
        arquivo("Só transcrita", 3, trechos: [fala(9, "Segunda fala."), fala(2, "Primeira  fala,\ncom quebra.")], engine: "apple"),
        arquivo("Ainda na fila", 4),
        arquivo("Sem fala", 5, engine: "apple"),
        arquivo("Importada", 6, trechos: [fala(1, "Oi")], importado: instante(40 * 86_400)),
        arquivo("Granola", 7, resumo: Resumo(titulo: "Ata: Orientação", visaoGeral: "Falta a tabela."), semAudio: true),
        arquivo("Resumo vazio", 8, trechos: [fala(3, "Vale a primeira fala.")], resumo: Resumo(titulo: " ", visaoGeral: " \n")),
        arquivo("Com notas", 9, notas: [
            NotaDaConversa(texto: "Conferir", start: 3), NotaDaConversa(texto: "", start: 9, tipo: .marcador),
        ]),
        // Microfone e sistema começam juntos: a escolha da primeira fala não pode depender da ordem do banco.
        arquivo("Dois canais", 10, trechos: [fala(0, "Alô?"), fala(0, "Oi, tudo bem?"), fala(0, "Bom dia")]),
        arquivo("Longa", 11, trechos: [fala(0, String(repeating: "palavra comprida, ", count: 40))]),
    ]
}

@Test("O cartão do banco e o do arquivo são iguais em todas as situações")
func cartaoDoBancoIgualAoDoArquivo() async throws {
    let repo = try repositorioDeTeste()
    let espaco = EspacoID()
    let conversas = conversasVariadas(espaco)
    for conversa in conversas { try await repo.salvar(conversa) }

    for conversa in conversas {
        #expect(try await repo.cartao(id: conversa.id) == CartaoDaConversa(conversa), "\(conversa.titulo)")
        let doBanco = try #require(try await repo.buscarCompleto(id: conversa.id))
        #expect(CartaoDaConversa(doBanco) == CartaoDaConversa(conversa), "relida: \(conversa.titulo)")
    }
    let esperados = conversas.map { CartaoDaConversa($0) }.sorted { $0.entradaNaBiblioteca > $1.entradaNaBiblioteca }
    #expect(try await repo.listarCartoes(espaco: espaco) == esperados)
    // A importação entrou depois das outras, embora tenha sido gravada antes.
    #expect(esperados.first?.titulo == "Importada")
    #expect(try await repo.cartao(id: ArquivoID()) == nil)
}

@Test("Título: o da pessoa, senão o do resumo, senão o provisório")
func tituloDoCartao() {
    let resumo = Resumo(titulo: "Do resumo", visaoGeral: "")
    func titulo(_ manual: Bool?, _ resumo: Resumo?) -> String {
        CartaoDaConversa(Arquivo(
            titulo: "Próprio", pastaRelativa: "", espaco: EspacoID(), resumo: resumo, tituloManual: manual
        )).titulo
    }
    #expect(titulo(true, resumo) == "Próprio")
    #expect(titulo(nil, resumo) == "Do resumo")
    #expect(titulo(false, resumo) == "Do resumo")
    #expect(titulo(nil, nil) == "Próprio")
    #expect(titulo(nil, Resumo(titulo: "  ", visaoGeral: "")) == "Próprio")
}

@Test("O estado de transcrição distingue quem espera de quem não teve fala")
func estadoDeTranscricaoDoCartao() async throws {
    let repo = try repositorioDeTeste()
    let espaco = EspacoID()
    for conversa in conversasVariadas(espaco) { try await repo.salvar(conversa) }
    let cartoes = Dictionary(uniqueKeysWithValues: try await repo.listarCartoes(espaco: espaco).map { ($0.titulo, $0) })

    let naFila = try #require(cartoes["Ainda na fila"])
    #expect(!naFila.temTranscricao && !naFila.foiTranscrita && naFila.previa == nil)
    let semFala = try #require(cartoes["Sem fala"])
    #expect(!semFala.temTranscricao && semFala.foiTranscrita)
    let transcrita = try #require(cartoes["Só transcrita"])
    #expect(transcrita.temTranscricao && transcrita.foiTranscrita && !transcrita.temResumo)
    #expect(transcrita.previa == "Primeira fala, com quebra.")
    #expect(cartoes["Com notas"]?.quantidadeDeNotas == 2)
    #expect(cartoes["Orientação"]?.semAudio == true)
}

/// No 27 dá para conferir os dois caminhos até as falas; no 26, só o que ele aceita.
private let caminhosAteAsFalas = LeitorDeCartoes.sistemaAceitaDesembrulhar ? [true, false] : [false]

@Test("As falas de uma conversa saem iguais pela relação e pelas chaves", arguments: caminhosAteAsFalas)
func falasDeUmaConversa(desembrulhando: Bool) async throws {
    let repo = try repositorioDeTeste()
    let espaco = EspacoID()
    // Três horas de reunião: milhares de chaves numa consulta só.
    let reuniao = (0..<3_000).map { fala(Double($0) * 4, $0 % 7 == 0 ? "" : "Fala número \($0)") }
    let conversas = conversasVariadas(espaco) + [Arquivo(
        titulo: "Reunião longa", pastaRelativa: "", espaco: espaco, trechos: reuniao.reversed()
    )]
    for conversa in conversas { try await repo.salvar(conversa) }

    let leitor = LeitorDeCartoes(repo.modelContainer, aceitaDesembrulhar: desembrulhando)
    let persistidas = try leitor.contexto.fetch(FetchDescriptor<ArquivoPersistido>())
    let contagens = try leitor.contagens(de: persistidas)
    #expect(persistidas.count == conversas.count)
    for persistida in persistidas {
        let falas = try #require(conversas.first { $0.id.rawValue == persistida.id }).trechos.sorted(by: Trecho.vemAntes)
        let id = persistida.persistentModelID
        #expect(try leitor.primeiraFala(de: id) == falas.first { !$0.texto.isEmpty }?.texto, "\(persistida.titulo)")

        let comTermo = falas.filter { $0.texto.localizedStandardContains("fala") }
        let achadas = try leitor.falas(com: "fala", de: id, contagens)
        #expect(achadas?.primeira.id == comTermo.first?.id, "\(persistida.titulo)")
        #expect(achadas?.quantidade ?? 0 == comTermo.count, "\(persistida.titulo)")
    }
}

@Test("A prévia cabe numa linha e corta em palavra inteira")
func previaDoCartao() throws {
    #expect("  um\n\n dois\ttrês ".comecoEmUmaLinha(ate: 200) == "um dois três")
    #expect("um dois três".comecoEmUmaLinha(ate: 12) == "um dois três")
    #expect("um dois, três".comecoEmUmaLinha(ate: 9) == "um dois…")
    #expect(String(repeating: "x", count: 30).comecoEmUmaLinha(ate: 10) == "xxxxxxxxxx…")
    #expect(" \n ".comecoEmUmaLinha(ate: 10).isEmpty)

    let longa = try #require(conversasVariadas(EspacoID()).last.map { CartaoDaConversa($0) }?.previa)
    #expect(longa.count <= 201 && longa.hasSuffix("palavra comprida…"))
}

@Test("Lista e lixeira não se misturam, respeitam o espaço e vêm da mais nova para a mais velha")
func cartoesSeparamListaELixeira() async throws {
    let repo = try repositorioDeTeste()
    let (meu, outro) = (EspacoID(), EspacoID())
    let conversas = Array(conversasVariadas(meu).prefix(4))
    for conversa in conversas { try await repo.salvar(conversa) }
    try await repo.salvar(conversasVariadas(outro)[0])

    try await repo.moverParaLixeira(conversas[2].id)
    try await Task.sleep(for: .milliseconds(5))
    try await repo.moverParaLixeira(conversas[0].id)

    #expect(try await repo.listarCartoes(espaco: meu).map(\.id) == [conversas[3].id, conversas[1].id])
    let lixeira = try await repo.listarCartoesNaLixeira(espaco: meu)
    #expect(lixeira.map(\.id) == [conversas[0].id, conversas[2].id])
    #expect(lixeira.allSatisfy { $0.apagadoEm != nil })
    // O cartão avulso serve para as duas situações.
    #expect(try await repo.cartao(id: conversas[0].id)?.apagadoEm != nil)
    #expect(try await repo.listarCartoes(espaco: EspacoID()).isEmpty)
}

@Test("Renomear vale como título da pessoa, leva o do resumo e não toca na transcrição")
func renomearPeloCartao() async throws {
    let repo = try repositorioDeTeste()
    let conversa = conversasVariadas(EspacoID())[0]
    try await repo.salvar(conversa)

    try await repo.renomear(conversa.id, para: "  Entrevista com a Ana \n")

    let salva = try #require(try await repo.buscarCompleto(id: conversa.id))
    #expect(salva.titulo == "Entrevista com a Ana")
    #expect(salva.tituloManual == true)
    #expect(salva.resumo?.titulo == "Entrevista com a Ana")
    #expect(salva.resumo?.visaoGeral == conversa.resumo?.visaoGeral)
    #expect(salva.resumo?.temas == conversa.resumo?.temas)
    #expect(salva.trechos == conversa.trechos)
    #expect(try await repo.cartao(id: conversa.id)?.titulo == "Entrevista com a Ana")

    // Um resumo refeito depois não troca o título escolhido.
    var refeita = salva
    refeita.resumo = Resumo(titulo: "Outro título", visaoGeral: "Nova visão geral.")
    try await repo.salvarResultadoDoProcessamento(refeita, partes: .resumo)
    #expect(try await repo.cartao(id: conversa.id)?.titulo == "Entrevista com a Ana")
    #expect(try await repo.cartao(id: conversa.id)?.previa == "Nova visão geral.")

    try await repo.renomear(conversa.id, para: "   ")
    #expect(try await repo.cartao(id: conversa.id)?.titulo == "Entrevista com a Ana")
    await #expect(throws: ErroDaBiblioteca.conversaInexistente) {
        try await repo.renomear(ArquivoID(), para: "Nada")
    }
}

@Test("Mudar notas mexe só nas pedidas")
func salvarSomenteNotas() async throws {
    let repo = try repositorioDeTeste()
    var conversa = conversasVariadas(EspacoID())[0]
    let fica = NotaDaConversa(texto: "Fica igual", start: 1)
    var muda = NotaDaConversa(texto: "Vai mudar", start: 2)
    let sai = NotaDaConversa(texto: "Vai sair", start: 3)
    conversa.notas = [fica, muda, sai]
    try await repo.salvar(conversa)

    /// Identidade no banco: apagar e recriar um registro troca o `persistentModelID`.
    func registros() throws -> (notas: [UUID: PersistentIdentifier], trechos: Set<PersistentIdentifier>) {
        let contexto = ModelContext(repo.modelContainer)
        let notas = try contexto.fetch(FetchDescriptor<NotaPersistida>()).map { ($0.id, $0.persistentModelID) }
        return (Dictionary(uniqueKeysWithValues: notas), Set(try contexto.fetchIdentifiers(FetchDescriptor<TrechoPersistido>())))
    }
    let antes = try registros()

    muda.texto = "Mudou"
    muda.critica = true
    let nova = NotaDaConversa(texto: "Entrou", start: 2.5, tipo: .marcador)
    let lista = try await repo.mudarNotas(de: conversa.id, gravando: [muda, nova], apagando: [sai.id])
    #expect(lista == [fica, muda, nova])

    let depois = try registros()
    #expect(depois.trechos == antes.trechos)
    #expect(depois.notas[fica.id] == antes.notas[fica.id])
    #expect(depois.notas[muda.id] == antes.notas[muda.id])
    #expect(Set(depois.notas.keys) == [fica.id, muda.id, nova.id])
    #expect(try await repo.buscarCompleto(id: conversa.id)?.notas == [fica, muda, nova])
    #expect(try await repo.buscarCompleto(id: conversa.id)?.trechos == conversa.trechos)
    #expect(try await repo.cartao(id: conversa.id)?.quantidadeDeNotas == 3)

    // Apagar de novo, ou o que não existe, não é erro.
    #expect(try await repo.mudarNotas(de: conversa.id, apagando: [sai.id, UUID()]) == [fica, muda, nova])

    // A conversa continua editável pelo caminho completo.
    var completa = try #require(try await repo.buscarCompleto(id: conversa.id))
    completa.notas = [nova]
    try await repo.salvar(completa)
    #expect(try await repo.mudarNotas(de: conversa.id, apagando: [nova.id]).isEmpty)
    #expect(try await repo.buscarCompleto(id: conversa.id)?.notas.isEmpty == true)
    await #expect(throws: ErroDaBiblioteca.conversaInexistente) {
        try await repo.mudarNotas(de: ArquivoID(), gravando: [nova])
    }
}

@Test("Duas telas com a mesma conversa não apagam a nota uma da outra")
func notasDeDuasTelas() async throws {
    let repo = try repositorioDeTeste()
    let conversa = conversasVariadas(EspacoID())[0]
    try await repo.salvar(conversa)
    let deUma = NotaDaConversa(texto: "Escrita em Conversas", start: 4)
    let daOutra = NotaDaConversa(texto: "Escrita em Pastas", start: 4)
    try await repo.mudarNotas(de: conversa.id, gravando: [deUma])
    // A outra tela não sabe da primeira nota: só pede a sua.
    #expect(try await repo.mudarNotas(de: conversa.id, gravando: [daOutra]) == [deUma, daOutra])
}

@Test("O resultado de uma conversa apagada para sempre não a traz de volta")
func resultadoNaoRessuscita() async throws {
    let repo = try repositorioDeTeste()
    let conversa = conversasVariadas(EspacoID())[0]
    try await repo.salvar(conversa)
    #expect(try await repo.salvarResultadoSeExistir(conversa, partes: .tudo))
    try await repo.moverParaLixeira(conversa.id)
    try await repo.apagar(conversa.id) { _ in }
    #expect(try await !repo.salvarResultadoSeExistir(conversa, partes: .tudo))
    #expect(try await repo.buscarCompleto(id: conversa.id) == nil)
}
