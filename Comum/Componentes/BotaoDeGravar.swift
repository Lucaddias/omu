import SwiftUI

/// O que a bola precisa saber da gravação.
struct EstadoDaBola: Equatable {
    var emCurso = false
    var captando = false
    /// O sistema interrompeu: uma ligação, o disco cheio.
    var parou = false
    var segundos = 0
}

/// A bola de voz na barra. Parada, começa uma gravação; com uma gravação
/// aberta, mostra o tempo e só reabre a tela.
struct BotaoDeGravar: View {
    let estado: EstadoDaBola
    let diametro: CGFloat
    let aoTocar: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento

    var body: some View {
        Button {
            Plataforma.confirmarGravacao()
            aoTocar()
        } label: {
            ZStack {
                if estado.captando && !reduzirMovimento {
                    AnelPulsante(diametro: diametro)
                }
                BolaDeVoz(diametro: diametro)
                    .shadow(color: OmuTema.gravar.opacity(0.3), radius: 8, y: 3)
                conteudo
                    .foregroundStyle(.white)
            }
            .frame(width: diametro, height: diametro)
            .contentShape(Circle())
            .accessibilityHidden(true)
        }
        .buttonStyle(.bola)
        .animation(OmuTema.Movimento.padrao, value: estado.emCurso)
        .accessibilityLabel(estado.emCurso ? "Abrir gravação".localized : "Gravar conversa".localized)
        .accessibilityValue(valorFalado)
        #if os(iOS)
        .accessibilityShowsLargeContentViewer {
            Label(estado.emCurso ? "Abrir gravação" : "Gravar", systemImage: "mic.fill")
        }
        #endif
    }

    @ViewBuilder
    private var conteudo: some View {
        if estado.emCurso {
            VStack(spacing: 2) {
                // Parada, escreve o estado: um ⏸ aqui pareceria um botão de
                // pausar, e a pessoa acharia que ainda está gravando.
                if estado.captando {
                    Image(systemName: "waveform")
                        .font(.system(size: diametro * 0.24, weight: .semibold))
                        .symbolEffect(.variableColor.iterative, isActive: !reduzirMovimento)
                } else {
                    Text(estado.parou ? "Parou".localized : "Pausada".localized)
                        .font(.system(size: max(12, diametro * 0.15), weight: .bold, design: .rounded))
                }
                Text(FormatadorDeTempo.relogio(TimeInterval(estado.segundos)))
                    .font(.system(size: max(12, diametro * 0.145), weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            .transition(.scale.combined(with: .opacity))
        } else {
            Image(systemName: "mic.fill")
                .font(.system(size: diametro * 0.41, weight: .semibold))
                .transition(.scale.combined(with: .opacity))
        }
    }

    private var valorFalado: String {
        guard estado.emCurso else { return "" }
        let tempo = FormatadorDeTempo.falado(TimeInterval(estado.segundos))
        if estado.parou { return "Interrompida, %@".localized(tempo) }
        return estado.captando ? tempo : "Pausada, %@".localized(tempo)
    }
}

/// Afunda um pouco ao toque, como uma bola de verdade.
private struct EstiloDeBola: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduzirMovimento ? 0.93 : 1)
            .brightness(configuration.isPressed ? -0.05 : 0)
            .animation(.spring(response: 0.26, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

private extension ButtonStyle where Self == EstiloDeBola {
    static var bola: EstiloDeBola { .init() }
}

private struct AnelPulsante: View {
    let diametro: CGFloat
    @State private var expandido = false

    var body: some View {
        Circle()
            .stroke(OmuTema.gravar.opacity(expandido ? 0 : 0.45), lineWidth: 3)
            .frame(width: diametro, height: diametro)
            .scaleEffect(expandido ? 1.3 : 1)
            .onAppear {
                withAnimation(.easeOut(duration: 1.5).repeatForever(autoreverses: false)) { expandido = true }
            }
            .allowsHitTesting(false)
    }
}
