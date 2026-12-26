import Foundation
import PapagaioCore
import Testing
@testable import Papagaio

// Cada teste usa um `Arquivo` com id próprio: escreve só na própria chave de `UserDefaults`, sem tocar os
// dados reais do usuário.

@MainActor
private func conversaDeTeste() -> Arquivo {
    Arquivo(
        titulo: "Conversa de teste",
        pastaRelativa: Armazenamento.caminhoRelativo(id: UUID()),
        espaco: EspacoID()
    )
}

@MainActor
@Test("Salvar cria a tarefa e persiste no disco")
func painelSalvaCriaEPersiste() {
    let vm = TarefasDoPainelViewModel()
    let conversa = conversaDeTeste()
    defer { TarefasDaConversa.remover(conversa.id) }
    let tarefa = TarefaDaConversa(titulo: "Nova", origem: conversa.titulo, prioridade: .media, status: .emAndamento, responsavel: nil, prazo: nil)

    vm.salvar(tarefa, em: conversa, substituindo: false)

    #expect(vm.tarefas(de: conversa).map(\.titulo) == ["Nova"])
    // E foi para o disco, não só para a memória do VM.
    #expect(TarefasGeraisStore.carregar(conversa).map(\.titulo) == ["Nova"])
}

@MainActor
@Test("Salvar substituindo atualiza, não duplica")
func painelSalvaSubstitui() {
    let vm = TarefasDoPainelViewModel()
    let conversa = conversaDeTeste()
    defer { TarefasDaConversa.remover(conversa.id) }
    let original = TarefaDaConversa(titulo: "Antes", origem: conversa.titulo, prioridade: .media, status: .emAndamento, responsavel: nil, prazo: nil)
    vm.salvar(original, em: conversa, substituindo: false)

    var editada = original
    editada.titulo = "Depois"
    vm.salvar(editada, em: conversa, substituindo: true)

    #expect(vm.tarefas(de: conversa).map(\.titulo) == ["Depois"])
}

@MainActor
@Test("Alternar conclusão inverte o status")
func painelAlternaConclusao() throws {
    let vm = TarefasDoPainelViewModel()
    let conversa = conversaDeTeste()
    defer { TarefasDaConversa.remover(conversa.id) }
    let tarefa = TarefaDaConversa(titulo: "Fazer", origem: conversa.titulo, prioridade: .media, status: .emAndamento, responsavel: nil, prazo: nil)
    vm.salvar(tarefa, em: conversa, substituindo: false)

    vm.alternarConclusao(tarefa, em: conversa)
    #expect(vm.tarefas(de: conversa).first?.status == .concluida)

    let concluida = try #require(vm.tarefas(de: conversa).first)
    vm.alternarConclusao(concluida, em: conversa)
    #expect(vm.tarefas(de: conversa).first?.status == .emAndamento)
}

@MainActor
@Test("Mover aplica o status do destino sem alterar a prioridade")
func painelMoveParaDestino() {
    let vm = TarefasDoPainelViewModel()
    let conversa = conversaDeTeste()
    defer { TarefasDaConversa.remover(conversa.id) }
    let tarefa = TarefaDaConversa(titulo: "Mover", origem: conversa.titulo, prioridade: .media, status: .emAndamento, responsavel: nil, prazo: nil)
    vm.salvar(tarefa, em: conversa, substituindo: false)

    vm.mover(tarefa.id, para: .concluida, em: conversa)

    let movida = try! #require(vm.tarefas(de: conversa).first)
    #expect(movida.prioridade == .media)
    #expect(movida.status == .concluida)
}

@MainActor
@Test("Recarga esquece conversas que ficaram sem tarefas")
func painelRecargaLimpaVazias() {
    let vm = TarefasDoPainelViewModel()
    let comTarefa = conversaDeTeste()
    let semTarefa = conversaDeTeste()
    defer {
        TarefasDaConversa.remover(comTarefa.id)
        TarefasDaConversa.remover(semTarefa.id)
    }
    vm.salvar(TarefaDaConversa(titulo: "Fica", origem: comTarefa.titulo, prioridade: .media, status: .emAndamento, responsavel: nil, prazo: nil), em: comTarefa, substituindo: false)

    vm.recarregar(conversas: [comTarefa, semTarefa])

    #expect(vm.tarefasPorConversa.keys.contains(comTarefa.id))
    #expect(!vm.tarefasPorConversa.keys.contains(semTarefa.id))
}

@MainActor
@Test("Mudar prazo no quadro aplica a regra de promoção de prioridade")
func painelMudarAplicaRegraDePrazo() throws {
    let vm = TarefasDoPainelViewModel()
    let conversa = conversaDeTeste()
    defer { TarefasDaConversa.remover(conversa.id) }
    let tarefa = TarefaDaConversa(
        titulo: "Urgente", origem: conversa.titulo, prioridade: .baixa,
        status: .naoIniciado, responsavel: nil, prazo: nil
    )
    vm.salvar(tarefa, em: conversa, substituindo: false)

    vm.mudar(tarefa.id, em: conversa) {
        $0.prazo = Calendar.current.date(byAdding: .day, value: 1, to: Date())
    }

    let atualizada = try #require(vm.tarefas(de: conversa).first)
    #expect(atualizada.prioridade == .alta)
}
