import Foundation
import Observation
import PapagaioCore

/// As tarefas de uma conversa: as que a pessoa já aceitou e as que o resumo sugeriu.
@MainActor
@Observable
final class TarefasDaConversaViewModel {
    private(set) var tarefas: [TarefaDaConversa] = []
    /// O formulário aberto numa folha.
    var rascunho: RascunhoDeTarefa?

    /// Tiradas do resumo, esperando a pessoa decidir. Não entram no quadro.
    var sugestoes: [TarefaDaConversa] { tarefas.filter(\.pendenteDeRevisao) }
    var tarefasAceitas: [TarefaDaConversa] { tarefas.filter { !$0.pendenteDeRevisao } }

    /// Quem notifica é de outra camada, que a tela só tem em mãos depois de montada.
    var aoNotificar: ((_ titulo: String, _ mensagem: String) -> Void)?

    private let arquivoID: ArquivoID
    private let espaco: EspacoID?

    init(arquivoID: ArquivoID, espaco: EspacoID? = nil) {
        self.arquivoID = arquivoID
        self.espaco = espaco
    }

    func carregar(base: [ProximoPasso], tituloDaConversa: String, dataDaConversa: Date) {
        let carregadas = TarefasDaConversa.carregar(
            arquivoID, base: base, tituloDaConversa: tituloDaConversa, dataDaConversa: dataDaConversa
        )
        tarefas = carregadas.map(RegraDePrazoDaTarefa.ajustada)
        // Só grava se o prazo mudou a prioridade de alguma: abrir a tela não é editar.
        if tarefas != carregadas { salvar() }
    }

    // MARK: - Criar e editar

    /// Só o título, do campo no alto da lista: o resto se acrescenta depois.
    func adicionar(_ titulo: String, origem: String) {
        let novo = RascunhoDeTarefa()
        novo.titulo = titulo
        guardar(novo, origem: origem)
    }

    func editar(_ tarefa: TarefaDaConversa) {
        rascunho = RascunhoDeTarefa(tarefa, conversa: arquivoID)
    }

    func guardar(_ rascunho: RascunhoDeTarefa, origem: String) {
        guard let tarefa = rascunho.tarefa(origem: origem) else { return }
        if let indice = tarefas.firstIndex(where: { $0.id == tarefa.id }) {
            tarefas[indice] = tarefa
        } else {
            tarefas.append(tarefa)
        }
        self.rascunho = nil
        salvar()
        notificarPrazoSeNecessario(tarefa)
    }

    /// Vai para as apagadas, de onde volta para esta conversa.
    func excluir(_ tarefa: TarefaDaConversa, conversaTitulo: String) {
        guard tarefas.contains(where: { $0.id == tarefa.id }) else { return }
        rascunho = nil
        tarefas.removeAll { $0.id == tarefa.id }
        salvar()
        LixeiraDeTarefas.mover(tarefa, arquivoID: arquivoID, conversaTitulo: conversaTitulo, espaco: espaco)
    }

    // MARK: - Sugestões

    /// Do jeito que o resumo escreveu, direto para o quadro.
    func aceitarSugestao(_ tarefa: TarefaDaConversa) {
        mudar(tarefa.id) { $0.sugestaoPendente = false }
    }

    /// Nunca chegou a entrar no quadro: não vai para as apagadas.
    func rejeitarSugestao(_ tarefa: TarefaDaConversa) {
        tarefas.removeAll { $0.id == tarefa.id }
        salvar()
    }

    // MARK: - Andamento

    func alternarConclusao(_ tarefa: TarefaDaConversa) {
        mover(tarefa.id, para: tarefa.status == .concluida ? .emAndamento : .concluida)
    }

    func mover(_ id: UUID, para status: StatusDaTarefa) {
        mudar(id) {
            $0.status = status
            // A pessoa disse onde a tarefa está: isso vale mais que o prazo vencido.
            $0.atrasoReconhecido = true
        }
    }

    private func mudar(_ id: UUID, _ mudanca: (inout TarefaDaConversa) -> Void) {
        guard let indice = tarefas.firstIndex(where: { $0.id == id }) else { return }
        mudanca(&tarefas[indice])
        tarefas[indice] = RegraDePrazoDaTarefa.ajustada(tarefas[indice])
        salvar()
        notificarPrazoSeNecessario(tarefas[indice])
    }

    private func notificarPrazoSeNecessario(_ tarefa: TarefaDaConversa) {
        guard tarefa.status != .concluida, let prazo = tarefa.prazo, RegraDePrazoDaTarefa.prazoEstaPerto(prazo) else { return }
        aoNotificar?(
            "Prazo perto".localized,
            "%@ vence %@ e foi marcada como prioridade alta.".localized(tarefa.titulo, prazo.formatted(.dateTime.day().month().year()))
        )
    }

    private func salvar() {
        TarefasDaConversa.salvar(tarefas, para: arquivoID)
    }
}
