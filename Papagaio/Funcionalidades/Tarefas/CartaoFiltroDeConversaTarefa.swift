import SwiftUI

struct CartaoFiltroDeConversaTarefa: View {
    let conversa: TarefasDaConversaGeral
    let selecionado: Bool
    let vencimento: Date?
    let acao: () -> Void

    var body: some View {
        CartaoFiltroDeConversa(
            id: conversa.arquivo.id,
            titulo: conversa.titulo,
            selecionado: selecionado,
            acao: acao
        ) {
            Label("\(conversa.tarefas.count) \(conversa.tarefas.count == 1 ? "Tarefa".localized : "Tarefas".localized)", systemImage: "list.clipboard")

            if let vencimento {
                Label(rotuloDoVencimento(vencimento), systemImage: "calendar")
            } else {
                Label("Sem data".localized, systemImage: "calendar.badge.clock")
            }
        }
    }

    /// Rótulo derivado: menor prazo entre as não-concluídas, não a data da conversa. "Vence" deixa isso
    /// explícito — "Hoje" sozinho parecia que mover no Kanban reescrevia a data.
    private func rotuloDoVencimento(_ data: Date) -> String {
        if Calendar.current.isDateInToday(data) { return "Vence hoje".localized }
        if Calendar.current.isDateInTomorrow(data) { return "Vence amanhã".localized }
        return data.formatted(.dateTime.day().month(.abbreviated))
    }
}
