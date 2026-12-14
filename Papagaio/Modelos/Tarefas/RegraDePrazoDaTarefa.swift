import Foundation

/// Prioridade sugerida pela proximidade do prazo — só promove, nunca rebaixa. Inspirada no cálculo de
/// urgência por deadline do Antikaos: lá, quanto mais perto o prazo, maior o peso da tarefa. Sem prazo, ou
/// com prazo longe, a prioridade continua sendo o que já era.
enum RegraDePrazoDaTarefa {
    /// Mesmo limite do Antikaos para "prazo perto" (`nearDeadlineDayLimit`).
    private static let diasParaAlta = 2
    /// Uma semana: perto o bastante para merecer atenção, longe o bastante para não empurrar tudo para
    /// Alta.
    private static let diasParaMedia = 7

    /// Aplica a régua a uma tarefa.
    static func ajustada(_ tarefa: TarefaDaConversa) -> TarefaDaConversa {
        var ajustada = tarefa
        guard !ajustada.prioridadeEhManual,
              ajustada.status != .concluida,
              let dias = diasAte(ajustada.prazo)
        else { return ajustada }

        if dias <= diasParaAlta {
            ajustada.prioridade = .alta
        } else if dias <= diasParaMedia, ajustada.prioridade == .baixa {
            ajustada.prioridade = .media
        }
        return ajustada
    }

    /// Perto o bastante para avisar a pessoa — o mesmo limite que promove para Alta.
    static func prazoEstaPerto(_ prazo: Date?) -> Bool {
        guard let dias = diasAte(prazo) else { return false }
        return dias <= diasParaAlta
    }

    private static func diasAte(_ prazo: Date?) -> Int? {
        guard let prazo else { return nil }
        let calendario = Calendar.current
        let hoje = calendario.startOfDay(for: Date())
        let diaDoPrazo = calendario.startOfDay(for: prazo)
        return calendario.dateComponents([.day], from: hoje, to: diaDoPrazo).day
    }
}
