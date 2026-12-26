import Foundation
import PapagaioCore
import Testing
@testable import Papagaio

// Os testes usam um `ArquivoID` aleatório e não tocam nas tarefas reais do usuário: cada um escreve só na
// própria chave de `UserDefaults`.

@MainActor
@Test("Prazo a dois dias ou menos promove a tarefa a prioridade alta")
func prazoCurtoPromovePrioridade() {
    let arquivoID = ArquivoID()
    defer { TarefasDaConversa.remover(arquivoID) }
    let vm = TarefasDaConversaViewModel(arquivoID: arquivoID)
    let rascunho = RascunhoDeTarefa()
    rascunho.titulo = "Entregar proposta"
    rascunho.prazo = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()

    vm.guardar(rascunho, origem: "Reunião")

    #expect(vm.tarefas.count == 1)
    #expect(vm.tarefas.first?.prioridade == .alta)
}

@MainActor
@Test("Prazo folgado mantém a prioridade escolhida")
func prazoFolgadoMantemPrioridade() {
    let arquivoID = ArquivoID()
    defer { TarefasDaConversa.remover(arquivoID) }
    let vm = TarefasDaConversaViewModel(arquivoID: arquivoID)
    let rascunho = RascunhoDeTarefa()
    rascunho.titulo = "Revisar contrato"
    rascunho.prazo = Calendar.current.date(byAdding: .day, value: 10, to: Date()) ?? Date()

    vm.guardar(rascunho, origem: "Reunião")

    #expect(vm.tarefas.first?.prioridade == .media)
}

@MainActor
@Test("Concluída não sobe de prioridade mesmo com prazo estourado")
func concluidaNaoSobePorPrazo() {
    let arquivoID = ArquivoID()
    defer { TarefasDaConversa.remover(arquivoID) }
    let vm = TarefasDaConversaViewModel(arquivoID: arquivoID)
    let rascunho = RascunhoDeTarefa()
    rascunho.titulo = "Já feita"
    rascunho.status = .concluida
    rascunho.prazo = Calendar.current.date(byAdding: .day, value: -1, to: Date()) ?? Date()

    vm.guardar(rascunho, origem: "Reunião")

    #expect(vm.tarefas.first?.prioridade == .media)
    #expect(vm.tarefas.first?.status == .concluida)
}

@MainActor
@Test("Primeira carga cria tarefas dos próximos passos do resumo")
func cargaCriaBaseDosProximosPassos() {
    let arquivoID = ArquivoID()
    defer { TarefasDaConversa.remover(arquivoID) }
    let vm = TarefasDaConversaViewModel(arquivoID: arquivoID)
    let passos = [
        ProximoPasso(descricao: "Fechar o contrato", responsavel: "Ana"),
        ProximoPasso(descricao: "Enviar minuta", responsavel: nil),
        ProximoPasso(descricao: "Agendar assinatura", responsavel: nil),
    ]

    vm.carregar(base: passos, tituloDaConversa: "Kickoff", dataDaConversa: Date())

    #expect(vm.tarefas.count == 3)
    // O resumo não informa prazo nem prioridade: nada é inventado.
    #expect(vm.tarefas.allSatisfy { $0.prioridade == .media })
    #expect(vm.tarefas.allSatisfy { $0.prazo == nil })
    #expect(vm.tarefas.allSatisfy { $0.status == .naoIniciado })
    #expect(vm.tarefas.allSatisfy { $0.origem == "Kickoff" })
}

@MainActor
@Test("Abrir a conversa antes do resumo não impede as sugestões depois")
func sugestoesChegamDepoisDoResumo() {
    let arquivoID = ArquivoID()
    defer { TarefasDaConversa.remover(arquivoID) }
    let antes = TarefasDaConversaViewModel(arquivoID: arquivoID)
    antes.carregar(base: [], tituloDaConversa: "Kickoff", dataDaConversa: Date())
    #expect(antes.tarefas.isEmpty)
    // Uma tarefa escrita à mão enquanto a conversa transcreve.
    antes.adicionar("Criada à mão", origem: "Kickoff")

    let depois = TarefasDaConversaViewModel(arquivoID: arquivoID)
    depois.carregar(
        base: [ProximoPasso(descricao: "Enviar minuta", responsavel: nil)],
        tituloDaConversa: "Kickoff",
        dataDaConversa: Date()
    )

    #expect(depois.tarefas.map(\.titulo) == ["Criada à mão", "Enviar minuta"])
    #expect(depois.sugestoes.map(\.titulo) == ["Enviar minuta"])
}

@MainActor
@Test("Resumo novo acrescenta só os passos inéditos e não ressuscita os descartados")
func resumoNovoAcrescentaSoPassosIneditos() throws {
    let arquivoID = ArquivoID()
    defer { TarefasDaConversa.remover(arquivoID) }
    let primeiro = [
        ProximoPasso(descricao: "Fechar o contrato", responsavel: nil),
        ProximoPasso(descricao: "Enviar minuta", responsavel: nil),
    ]
    let vm = TarefasDaConversaViewModel(arquivoID: arquivoID)
    vm.carregar(base: primeiro, tituloDaConversa: "Kickoff", dataDaConversa: Date())
    let descartada = try #require(vm.tarefas.first { $0.titulo == "Enviar minuta" })
    vm.rejeitarSugestao(descartada)

    let outra = TarefasDaConversaViewModel(arquivoID: arquivoID)
    outra.carregar(
        base: primeiro + [ProximoPasso(descricao: "Agendar assinatura", responsavel: nil)],
        tituloDaConversa: "Kickoff",
        dataDaConversa: Date()
    )

    #expect(outra.tarefas.map(\.titulo) == ["Fechar o contrato", "Agendar assinatura"])
}

@MainActor
@Test("Editar o título de uma tarefa sem prazo não inventa um prazo")
func edicaoNaoInventaPrazo() throws {
    let arquivoID = ArquivoID()
    defer { TarefasDaConversa.remover(arquivoID) }
    let vm = TarefasDaConversaViewModel(arquivoID: arquivoID)
    vm.carregar(
        base: [ProximoPasso(descricao: "Enviar minuta", responsavel: nil)],
        tituloDaConversa: "Kickoff",
        dataDaConversa: Date()
    )
    let sugestao = try #require(vm.tarefas.first)

    vm.editar(sugestao)
    let rascunho = try #require(vm.rascunho)
    rascunho.titulo = "Enviar a minuta revisada"
    vm.guardar(rascunho, origem: "Kickoff")

    #expect(vm.tarefas.first?.titulo == "Enviar a minuta revisada")
    #expect(vm.tarefas.first?.prazo == nil)
}

@MainActor
@Test("Recarga devolve o que foi salvo, sem duplicar a base")
func recargaNaoDuplica() {
    let arquivoID = ArquivoID()
    defer { TarefasDaConversa.remover(arquivoID) }
    let vm = TarefasDaConversaViewModel(arquivoID: arquivoID)
    vm.adicionar("Criada à mão", origem: "Reunião")

    let outra = TarefasDaConversaViewModel(arquivoID: arquivoID)
    outra.carregar(
        base: [ProximoPasso(descricao: "Da base", responsavel: nil)],
        tituloDaConversa: "Reunião",
        dataDaConversa: Date()
    )

    // Já havia tarefas salvas: a base do resumo não entra de novo.
    #expect(outra.tarefas.map(\.titulo) == ["Criada à mão"])
}

@Test("Rótulo de canal não vira responsável da tarefa (S-08)")
func rotuloDeCanalNaoEhResponsavel() {
    for rotulo in ["interlocutor", "(interlocutor)", "Desconhecido", "(desconhecido)", "null", "N/A", "  "] {
        #expect(TarefaDaConversa.responsavelSaneado(rotulo) == nil, "\(rotulo) não é uma pessoa")
    }
    // O canal do microfone é a própria pessoa.
    #expect(TarefaDaConversa.responsavelSaneado("eu") == "Eu".localized)
    #expect(TarefaDaConversa.responsavelSaneado("(eu)") == "Eu".localized)
    // Nome de verdade passa como veio.
    #expect(TarefaDaConversa.responsavelSaneado(" Ana Souza ") == "Ana Souza")
}
