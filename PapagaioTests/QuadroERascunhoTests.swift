import Foundation
import PapagaioCore
import Testing
@testable import Papagaio

struct QuadroERascunhoTests {
    @Test("O quadro combina busca sem acento, prioridade, prazo, conversa e visibilidade")
    func filtroCruzaOsCriterios() {
        let conversa = Arquivo(titulo: "Licitação", pastaRelativa: "", espaco: EspacoID())
        let tarefa = TarefaDaConversa(
            titulo: "Revisar", origem: conversa.titulo, prioridade: .alta, status: .naoIniciado, responsavel: "Bia",
            prazo: nil, descricao: "Apresentação final"
        )
        let geral = TarefaGeral(arquivo: conversa, conversa: conversa.titulo, tarefa: tarefa)
        var filtro = FiltroDoQuadro()
        filtro.termo = "  apresentacao "
        #expect(filtro.inclui(geral, ocultas: []))

        filtro.prioridade = .media
        #expect(!filtro.inclui(geral, ocultas: []))
        filtro.prioridade = .alta
        filtro.prazo = .hoje
        #expect(!filtro.inclui(geral, ocultas: []))
        filtro.prazo = .semData
        filtro.conversas = [ArquivoID()]
        #expect(!filtro.inclui(geral, ocultas: []))
        filtro.conversas = [conversa.id]
        #expect(!filtro.inclui(geral, ocultas: [geral.id]))
        filtro.comOcultas = true
        #expect(filtro.inclui(geral, ocultas: [geral.id]))
        filtro.termo = " calçadão "
        #expect(!filtro.inclui(geral, ocultas: []))
    }

    @Test("Filtro de atrasadas exclui tarefas concluídas")
    func filtroAtrasadasExcluiConcluidas() {
        let ontem = Calendar.current.date(byAdding: .day, value: -1, to: .now)
        let conversa = Arquivo(titulo: "Sprint", pastaRelativa: "", espaco: EspacoID())
        let aberta = TarefaDaConversa(
            titulo: "Aberta", origem: conversa.titulo, prioridade: .alta, status: .naoIniciado,
            responsavel: nil, prazo: ontem
        )
        let concluida = TarefaDaConversa(
            titulo: "Feita", origem: conversa.titulo, prioridade: .alta, status: .concluida,
            responsavel: nil, prazo: ontem
        )
        var filtro = FiltroDoQuadro()
        filtro.prazo = .atrasadas
        #expect(filtro.inclui(TarefaGeral(arquivo: conversa, conversa: conversa.titulo, tarefa: aberta), ocultas: []))
        #expect(!filtro.inclui(TarefaGeral(arquivo: conversa, conversa: conversa.titulo, tarefa: concluida), ocultas: []))
    }

    @MainActor
    @Test("Guardar um rascunho aceita a sugestão e preserva o ID e a prioridade escolhida")
    func rascunhoValidaEAceitaSugestao() throws {
        let original = TarefaDaConversa(
            titulo: "Revisar", origem: "Planejamento", prioridade: .media, status: .naoIniciado, responsavel: "Bia",
            prazo: nil, sugestaoPendente: true, atrasoReconhecido: true
        )
        let rascunho = RascunhoDeTarefa(original, conversa: ArquivoID())
        rascunho.titulo = " \n "
        #expect(rascunho.tarefa(origem: "Planejamento") == nil)
        rascunho.titulo = "  Rever contrato  "
        rascunho.responsavel = "  "
        rascunho.descricao = "  Antes da reunião "
        rascunho.prioridade = .baixa
        let prazo = Date()
        rascunho.prazo = prazo

        let editada = try #require(rascunho.tarefa(origem: "Outra origem"))
        #expect(editada.id == original.id)
        #expect(editada.origem == original.origem)
        #expect(editada.titulo == "Rever contrato")
        #expect(editada.descricao == "Antes da reunião")
        #expect(editada.responsavel == nil)
        #expect(editada.prioridade == .baixa)
        #expect(editada.prioridadeDefinidaManualmente == true)
        #expect(editada.prazo == prazo)
        #expect(editada.atrasoReconhecido == nil)
        #expect(!editada.pendenteDeRevisao)
    }
}
