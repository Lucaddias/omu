import SwiftUI

/// Com a barra lateral escondida, a bola de gravar também está: isto diz que a gravação continua e leva até ela.
struct PilulaDaGravacao: View {
    let bola: EstadoDaBola
    let aoVoltar: () -> Void

    var body: some View {
        Button(action: aoVoltar) {
            HStack(spacing: OmuTema.Espaco.curto) {
                BolaDeVoz(diametro: 14).opacity(bola.captando ? 1 : 0.5)
                Text(FormatadorDeTempo.relogio(TimeInterval(bola.segundos)))
                    .font(OmuTema.Tipo.relogio.weight(.semibold))
                    .monospacedDigit()
                Text(bola.captando ? "Voltar para a gravação".localized : "Gravação pausada".localized)
                    .font(OmuTema.Tipo.apoio)
            }
            .foregroundStyle(OmuTema.texto)
            .padding(.horizontal, OmuTema.Espaco.largo)
            .frame(height: 36)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: Capsule())
        .accessibilityLabel("Voltar para a gravação".localized)
        .accessibilityValue(FormatadorDeTempo.falado(TimeInterval(bola.segundos)))
    }
}
