import Foundation
import SwiftData
import Testing
@testable import PapagaioCore

private func repositorioDeTeste() throws -> SwiftDataRepository {
    SwiftDataRepository(modelContainer: try SwiftDataRepository.containerLocal(
        nome: "Busca-\(UUID().uuidString)", emMemoria: true
    ))
}

private func conversa(
    _ titulo: String, dia: Double, espaco: EspacoID, falas: [(Double, String)] = [],
    notas: [NotaDaConversa] = [], resumo: Resumo? = nil, manual: Bool = true
) -> Arquivo {
    Arquivo(
        titulo: titulo, criadoEm: Date(timeIntervalSinceReferenceDate: dia * 86_400), pastaRelativa: "",
        espaco: espaco, trechos: falas.map { Trecho(start: $0.0, end: $0.0 + 2, texto: $0.1) },
        notas: notas, resumo: resumo, tituloManual: manual
    )
}

// MARK: - Regra

@Test("Vale onde a palavra foi dita: a fala mais cedo, depois nota, resumo e, por fim, o título")
func buscaMostraOndeFoiDito() async throws {
    let espaco = EspacoID()
    let resumo = Resumo(
        titulo: "Compras", visaoGeral: "O contrato novo foi aprovado.",
        temas: [Tema(titulo: "Fornecedor", detalhe: "Aceitou o prazo de entrega.")],
        proximosPassos: [ProximoPasso(descricao: "Enviar a minuta", responsavel: "Marina")]
    )
    let falas = [(50.0, "Voltando ao contrato."), (10.0, "Falta o contrato e a minuta."), (30.0, "Só isso.")]
    let nota = NotaDaConversa(texto: "Contrato na sexta", start: 21)
    let conversas = [
        conversa("Contrato da padaria", dia: 1, espaco: espaco, falas: falas, notas: [nota], resumo: resumo),
        conversa("Contrato sem áudio", dia: 2, espaco: espaco),
        conversa("Só no resumo", dia: 3, espaco: espaco, falas: [(0, "Bom dia")], resumo: resumo),
        conversa("Só na nota", dia: 4, espaco: espaco, notas: [
            NotaDaConversa(texto: "Contrato de novo", start: 40), nota,
        ], resumo: resumo),
        conversa("Só na fala", dia: 5, espaco: espaco, falas: falas, notas: [nota], resumo: resumo),
        conversa("Sem nada", dia: 6, espaco: espaco, falas: [(0, "Bom dia")]),
    ]
    let repo = try repositorioDeTeste()
    for conversa in conversas { try await repo.salvar(conversa) }

    let achados = try await repo.buscarCartoes(termo: "contrato", espaco: espaco)
    // Quem tem o termo no título vem primeiro; dentro de cada grupo, a mais nova.
    #expect(achados.map(\.cartao.titulo) == [
        "Contrato sem áudio", "Contrato da padaria", "Só na fala", "Só na nota", "Só no resumo",
    ])
    #expect(achados.map(\.origem) == [.titulo, .fala, .fala, .nota, .resumo])
    #expect(achados.map(\.tituloCasa) == [true, true, false, false, false])
    #expect(achados.map(\.falasComTermo) == [0, 2, 2, 0, 0])

    #expect(achados[0].texto == "Contrato sem áudio" && achados[0].inicio == nil)
    #expect(achados[1].inicio == 10 && achados[1].trechoID == conversas[0].trechos[1].id)
    #expect(achados[1].texto == "Falta o contrato e a minuta.")
    #expect(achados[3].inicio == 21 && achados[3].texto == "Contrato na sexta" && achados[3].trechoID == nil)
    #expect(achados[4].texto == "O contrato novo foi aprovado." && achados[4].inicio == nil)

    // Tema e próximo passo também contam, com o texto como a pessoa o lê.
    #expect(try await repo.buscarCartoes(termo: "prazo de entrega", espaco: espaco).first?.texto
        == "Fornecedor: Aceitou o prazo de entrega.")
    #expect(try await repo.buscarCartoes(termo: "marina", espaco: espaco).first?.texto == "Enviar a minuta (Marina)")
}

@Test("A busca ignora caixa, acento e espaço sobrando, e trata símbolo como texto", arguments: [
    ("orcamento", true), ("  ORÇAMENTO  ", true), ("orçamento   de 30%", true), ("30%", true), ("[beta]", true),
    ("d'água", true), ("*", false), ("%", true), ("o_ç", false), ("orçamento de 31", false),
])
func buscaNormalizaOTermo(termo: String, acha: Bool) async throws {
    let espaco = EspacoID()
    let guardada = conversa("Reunião", dia: 1, espaco: espaco, falas: [(3, "Orçamento de 30% da caixa d'água [beta]")])
    let repo = try repositorioDeTeste()
    try await repo.salvar(guardada)

    let doBanco = try await repo.buscarCartoes(termo: termo, espaco: espaco)
    #expect(doBanco.isEmpty == !acha)
    #expect(BuscaDeConversas.buscar(termo: termo, em: [guardada]) == doBanco)
}

@Test("Banco e memória dão a mesma resposta, na mesma ordem")
func buscaDoBancoIgualADaMemoria() async throws {
    let espaco = EspacoID()
    let frases = [
        "Bom dia, pessoal. O orçamento da Ação ficou para sexta.", "A Marina revisa o texto da loja.",
        "Prazo final: sexta, às 18h.", "Nada a declarar.", "Falei com o João sobre a reunião de segunda.",
    ]
    // Por partes, com os tipos à vista: numa expressão só, o compilador do CI desiste de checar.
    let conversas = (0..<30).map { i -> Arquivo in
        let titulo: String = i % 7 == 0 ? "Reunião \(i)" : "Conversa \(i)"
        let falas: [(Double, String)] = (0..<8).map { n in
            let inicio = Double(n / 2) * 5
            return (inicio, frases[(i * 3 + n) % frases.count])
        }
        let notas: [NotaDaConversa] = [
            NotaDaConversa(texto: frases[i % 5], start: 7), NotaDaConversa(texto: frases[i % 5], start: 7),
        ]
        let responsavel: String? = i % 2 == 0 ? "João" : nil
        let resumo = Resumo(
            titulo: "Resumo \(i)", visaoGeral: frases[(i + 1) % 5],
            temas: [Tema(titulo: "Tema", detalhe: frases[(i + 2) % 5])],
            citacoes: [Citacao(texto: frases[(i + 3) % 5])],
            proximosPassos: [ProximoPasso(descricao: "Revisar", responsavel: responsavel)]
        )
        return conversa(
            titulo, dia: Double(i % 11), espaco: espaco, falas: falas,
            notas: i % 4 == 0 ? notas : [], resumo: i % 3 == 0 ? resumo : nil, manual: i % 2 == 0
        )
    }
    let repo = try repositorioDeTeste()
    for conversa in conversas { try await repo.salvar(conversa) }

    for termo in ["sexta", "marina", "joao", "reunião", "ação", "tema", "18h", "a", "inexistente", " "] {
        let doBanco = try await repo.buscarCartoes(termo: termo, espaco: espaco)
        #expect(doBanco == BuscaDeConversas.buscar(termo: termo, em: conversas), "termo: \(termo)")
        #expect(Set(doBanco.map(\.id)).count == doBanco.count)
        let poucos = try await repo.buscarCartoes(termo: termo, espaco: espaco, limite: 4)
        #expect(poucos == Array(doBanco.prefix(4)), "limite com \(termo)")
        #expect(BuscaDeConversas.buscar(termo: termo, em: conversas, limite: 4) == poucos)
    }
    #expect(try await repo.buscarCartoes(termo: "sexta", espaco: espaco, limite: 0).isEmpty)
}

@Test("Lixeira e outros espaços ficam fora; o título escondido pelo resumo não é achado")
func buscaSoNoQueAListaMostra() async throws {
    let espaco = EspacoID()
    let ativa = conversa("Gravação das 14h", dia: 1, espaco: espaco, resumo: Resumo(titulo: "Orçamento", visaoGeral: ""), manual: false)
    let apagada = conversa("Orçamento velho", dia: 2, espaco: espaco)
    let alheia = conversa("Orçamento da equipe", dia: 3, espaco: EspacoID())
    let repo = try repositorioDeTeste()
    for conversa in [ativa, apagada, alheia] { try await repo.salvar(conversa) }
    try await repo.moverParaLixeira(apagada.id)

    #expect(try await repo.buscarCartoes(termo: "orçamento", espaco: espaco).map(\.id) == [ativa.id])
    #expect(try await repo.buscarCartoes(termo: "gravação", espaco: espaco).isEmpty)
}

@Test("Busca cancelada para em vez de terminar")
func buscaCancelada() async throws {
    let espaco = EspacoID()
    let repo = try repositorioDeTeste()
    for i in 0..<5 {
        try await repo.salvar(conversa("Conversa \(i)", dia: Double(i), espaco: espaco, falas: [(0, "sexta")]))
    }
    let tarefa = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await repo.buscarCartoes(termo: "sexta", espaco: espaco)
    }
    await #expect(throws: CancellationError.self) { try await tarefa.value }
}

@Test("Ler a lista e buscar enquanto conversas são apagadas não falha", .timeLimit(.minutes(1)))
func leituraJuntoComExclusao() async throws {
    // Em arquivo, como no app: em memória todas as leituras dividem uma conexão só.
    let url = URL.temporaryDirectory.appendingPathComponent("busca-\(UUID().uuidString).store")
    defer { for sufixo in ["", "-shm", "-wal"] { try? FileManager.default.removeItem(atPath: url.path + sufixo) } }
    let esquema = Schema([
        ArquivoPersistido.self, TrechoPersistido.self, InsightPersistido.self, NotaPersistida.self, EspacoPersistido.self,
    ])
    let repo = SwiftDataRepository(modelContainer: try ModelContainer(
        for: esquema, configurations: [ModelConfiguration(schema: esquema, url: url, cloudKitDatabase: .none)]
    ))
    let espaco = EspacoID()
    // Mais de cem falas com o termo: passa pelo caminho que faz duas consultas por conversa.
    let conversas = (0..<40).map { i in
        conversa("Conversa \(i)", dia: Double(i), espaco: espaco, falas: (0..<10).map { (Double($0), "sexta \($0)") })
    }
    for conversa in conversas { try await repo.salvar(conversa) }

    try await withThrowingTaskGroup(of: Void.self) { grupo in
        grupo.addTask {
            for conversa in conversas.dropFirst(5) {
                try await repo.mudarNotas(de: conversa.id, gravando: [NotaDaConversa(texto: "sexta", start: 1)])
                try await repo.moverParaLixeira(conversa.id)
                try await repo.apagar(conversa.id) { _ in }
            }
        }
        for _ in 0..<3 {
            grupo.addTask {
                for _ in 0..<25 {
                    let achados = try await repo.buscarCartoes(termo: "sexta", espaco: espaco)
                    let cartoes = try await repo.listarCartoes(espaco: espaco)
                    #expect(achados.count >= 5 && cartoes.count >= 5)
                }
            }
        }
        try await grupo.waitForAll()
    }
    #expect(try await repo.listarCartoes(espaco: espaco).count == 5)
}

// MARK: - Recorte

@Test("O recorte cerca o termo, em palavras inteiras, e avisa onde cortou")
func recorteEmVoltaDoTermo() throws {
    let palavras = (1...80).map { "palavra\($0)" }
    let longo = palavras.joined(separator: " ")

    let meio = try #require(BuscaDeConversas.recorte(longo, em: "PALAVRA40"))
    #expect(meio.count <= 160 && meio.contains("palavra40"))
    #expect(meio.hasPrefix("…palavra") && meio.hasSuffix("…"))
    let inteiras = meio.trimmingCharacters(in: ["…"]).split(separator: " ").map(String.init)
    #expect(inteiras.allSatisfy(palavras.contains), "cortou palavra: \(meio)")

    let comeco = try #require(BuscaDeConversas.recorte(longo, em: "palavra1 "))
    #expect(comeco.hasPrefix("palavra1 palavra2") && comeco.hasSuffix("…") && comeco.count > 130)
    let fim = try #require(BuscaDeConversas.recorte(longo, em: "palavra80"))
    #expect(fim.hasPrefix("…palavra") && fim.hasSuffix("palavra80") && fim.count > 130)

    #expect(BuscaDeConversas.recorte("Texto curto,\n  em duas linhas", em: "duas") == "Texto curto, em duas linhas")
    #expect(BuscaDeConversas.recorte("Revisão do Orçamento", em: "orcamento") == "Revisão do Orçamento")
    #expect(BuscaDeConversas.recorte(longo, em: "ausente") == nil)
    #expect(BuscaDeConversas.recorte(longo, em: "  ") == nil)
}

@Test("O recorte nunca passa do limite nem perde o termo", arguments: [1, 2, 3, 12, 40, 160])
func recorteComLimitesDificeis(limite: Int) throws {
    let textos = [
        String(repeating: "x", count: 300) + " alvo " + String(repeating: "y", count: 300),
        String(repeating: "é", count: 200) + "alvo" + String(repeating: "ã", count: 200),
        "alvo " + String(repeating: "fim, ", count: 90),
        String(repeating: "início. ", count: 60) + "alvo",
        String(repeating: "👩‍👩‍👧 ", count: 120) + "alvo" + String(repeating: " 🇧🇷", count: 120),
    ]
    for texto in textos {
        let recorte = try #require(BuscaDeConversas.recorte(texto, em: "alvo", limite: limite))
        // Abaixo do tamanho do termo mais as reticências não há como caber: aí vale o termo.
        #expect(recorte.count <= max(limite, "…alvo…".count), "\(limite): \(recorte)")
        #expect(recorte.contains("alvo"))
    }
}
