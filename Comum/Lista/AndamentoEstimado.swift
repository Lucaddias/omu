import SwiftUI

/// Quanto falta de um trabalho que não diz a porcentagem: o tempo que passou sobre o que costuma levar neste
/// aparelho.
struct AndamentoEstimado: Equatable {
    let inicio: Date
    let estimativa: TimeInterval

    /// Para em 99: quem diz que acabou é o trabalho, não o relógio.
    func porcentagem(em agora: Date) -> Int {
        guard estimativa > 0 else { return 0 }
        return min(99, max(0, Int(agora.timeIntervalSince(inicio) / estimativa * 100)))
    }
}

/// "Transcrevendo… 42%". Sem estimativa, só o texto.
struct TextoComAndamento: View {
    let texto: String
    let andamento: AndamentoEstimado?

    var body: some View {
        if let andamento {
            TimelineView(.periodic(from: .now, by: 1)) { agora in
                Text("\(texto) \(andamento.porcentagem(em: agora.date))%").monospacedDigit()
            }
        } else {
            Text(texto)
        }
    }
}
