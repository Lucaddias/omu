import Foundation
import Observation
import PapagaioCore

/// As tarefas de todas as conversas, para o quadro.
@MainActor
@Observable
final class TarefasDoPainelViewModel {
    private(set) var tarefasPorConversa: [ArquivoID: [TarefaDaConversa]] = [:]

    /// Relê o que está guardado: as conversas também mudam as próprias tarefas.
    func recarregar(conversas: [Arquivo]) {
        var novo: [ArquivoID: [TarefaDaConversa]] = [:]
        for arquivo in conversas {
            let tarefas = TarefasGeraisStore.carregar(arquivo)
            if !tarefas.isEmpty {
                novo[arquivo.id] = tarefas
            }
        }
        tarefasPorConversa = novo
    }

    func tarefas(de arquivo: Arquivo) -> [TarefaDaConversa] {
        tarefasPorConversa[arquivo.id] ?? []
    }

    func salvar(_ tarefa: TarefaDaConversa, em arquivo: Arquivo, substituindo existente: Bool) {
        var tarefas = tarefas(de: arquivo)
        if existente, let indice = tarefas.firstIndex(where: { $0.id == tarefa.id }) {
            tarefas[indice] = tarefa
        } else {
            tarefas.append(tarefa)
        }
        persistir(tarefas, em: arquivo)
    }

    func alternarConclusao(_ tarefa: TarefaDaConversa, em arquivo: Arquivo) {
        mover(tarefa.id, para: tarefa.status == .concluida ? .emAndamento : .concluida, em: arquivo)
    }

    func mover(_ id: UUID, para status: StatusDaTarefa, em arquivo: Arquivo) {
        mudar(id, em: arquivo) {
            $0.status = status
            // A pessoa escolheu a coluna: com o prazo vencido, a tarefa fica nela mesmo assim.
            $0.atrasoReconhecido = true
        }
    }

    func mudar(_ id: UUID, em arquivo: Arquivo, _ mudanca: (inout TarefaDaConversa) -> Void) {
        var tarefas = tarefas(de: arquivo)
        guard let indice = tarefas.firstIndex(where: { $0.id == id }) else { return }
        mudanca(&tarefas[indice])
        tarefas[indice] = RegraDePrazoDaTarefa.ajustada(tarefas[indice])
        persistir(tarefas, em: arquivo)
    }

    func excluir(_ tarefa: TarefaDaConversa, em arquivo: Arquivo, conversaTitulo: String) {
        let restantes = tarefas(de: arquivo).filter { $0.id != tarefa.id }
        persistir(restantes, em: arquivo)
        LixeiraDeTarefas.mover(tarefa, arquivoID: arquivo.id, conversaTitulo: conversaTitulo, espaco: arquivo.espaco)
    }

    private func persistir(_ tarefas: [TarefaDaConversa], em arquivo: Arquivo) {
        TarefasGeraisStore.salvar(tarefas, para: arquivo.id)
        tarefasPorConversa[arquivo.id] = tarefas.isEmpty ? nil : tarefas
    }
}
