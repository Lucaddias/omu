import Foundation
import Observation
import PapagaioCore

/// O formulário de uma tarefa, nova ou que já existe. Nada muda até guardar.
@MainActor
@Observable
final class RascunhoDeTarefa: Identifiable {
    /// `nil`: a tarefa é nova.
    let original: TarefaDaConversa?
    /// Em que conversa ela fica. Só uma tarefa nova escolhe.
    var conversa: ArquivoID?
    var titulo: String
    var descricao: String
    var responsavel: String
    var prioridade: PrioridadeDaTarefa
    var status: StatusDaTarefa
    /// `nil`: sem prazo. Quem escreve uma tarefa sem data não pode ganhar uma por baixo.
    var prazo: Date?

    init(_ original: TarefaDaConversa? = nil, conversa: ArquivoID? = nil) {
        self.original = original
        self.conversa = conversa
        titulo = original?.titulo ?? ""
        descricao = original?.descricao ?? ""
        responsavel = original?.responsavelValido ?? ""
        prioridade = original?.prioridade ?? .media
        status = original?.status ?? .naoIniciado
        prazo = original?.prazo
    }

    /// Uma semana à frente: perto o bastante para lembrar, longe o bastante para não parecer urgente.
    static var prazoSugerido: Date { Calendar.current.date(byAdding: .day, value: 7, to: .now) ?? .now }

    /// O prazo perto muda a prioridade ao salvar, a não ser que a pessoa a tenha escolhido: ela precisa saber antes.
    var vaiSubirParaAlta: Bool {
        let escolhida = original?.prioridadeEhManual == true || prioridade != (original?.prioridade ?? .media)
        return !escolhida && prioridade != .alta && status != .concluida && RegraDePrazoDaTarefa.prazoEstaPerto(prazo)
    }

    /// `nil`: sem título não há tarefa.
    func tarefa(origem: String) -> TarefaDaConversa? {
        func limpo(_ texto: String) -> String? {
            let sem = texto.trimmingCharacters(in: .whitespacesAndNewlines)
            return sem.isEmpty ? nil : sem
        }
        guard let titulo = limpo(titulo) else { return nil }
        var nova = original ?? TarefaDaConversa(
            titulo: titulo, origem: origem, prioridade: .media, status: .naoIniciado, responsavel: nil, prazo: nil
        )
        nova.titulo = titulo
        nova.descricao = limpo(descricao)
        nova.responsavel = limpo(responsavel)
        nova.status = status
        // Escolhida pela pessoa, a prioridade não sobe mais sozinha quando o prazo chega perto.
        if nova.prioridade != prioridade { nova.prioridadeDefinidaManualmente = true }
        nova.prioridade = prioridade
        if nova.prazo != prazo { nova.atrasoReconhecido = nil }
        nova.prazo = prazo
        // Mexer numa sugestão é aceitá-la.
        nova.sugestaoPendente = false
        return RegraDePrazoDaTarefa.ajustada(nova)
    }
}

extension TarefaDaConversa {
    /// O dia do prazo já passou e ninguém disse que tudo bem. Compara dias, não horas: vencer hoje às 23h não é
    /// estar atrasada às 9h.
    var atrasada: Bool {
        guard let prazo, status != .concluida, !atrasoFoiReconhecido else { return false }
        return Calendar.current.startOfDay(for: prazo) < Calendar.current.startOfDay(for: .now)
    }
}
