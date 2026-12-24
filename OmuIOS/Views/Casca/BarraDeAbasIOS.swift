import SwiftUI
import UIKit

/// A barra do rodapé: uma peça só, com o botão de gravar no bump central.
struct BarraDeAbasIOS: View {
    let navegador: NavegadorIOS
    let gravador: GravadorIOS
    var medidas = MedidasDaBarra.padrao
    /// A abertura esconde o botão enquanto a bola ainda está no ar.
    var mostraBola = true
    let espacoDaBola: Namespace.ID
    let idDaBola: String
    let aoTocarGravar: () -> Void

    var body: some View {
        HStack(alignment: .bottom, spacing: 0) {
            botaoDeAba(.conversas, titulo: "Conversas", simbolo: "waveform")
            BotaoDeGravar(gravador: gravador, diametro: medidas.bola, aoTocar: aoTocarGravar)
                // A tela de gravação cresce a partir da bola e volta para ela.
                .matchedTransitionSource(id: idDaBola, in: espacoDaBola) {
                    $0.clipShape(.rect(cornerRadius: medidas.bola / 2))
                }
                .opacity(mostraBola ? 1 : 0)
                .padding(.horizontal, OmuIOSTema.Espaco.curto)
                .frame(height: medidas.alturaTotal)
            botaoDeAba(.pastas, titulo: "Pastas", simbolo: "folder")
        }
        .padding(.horizontal, OmuIOSTema.Espaco.medio)
        .frame(height: medidas.alturaTotal, alignment: .bottom)
        .frame(maxWidth: medidas.flutuante ? OmuIOSTema.Largura.barra : .infinity)
        .background { fundo }
    }

    private var forma: FormaDaBarraComBump {
        FormaDaBarraComBump(
            bump: medidas.bump, larguraDoBump: medidas.larguraDoBump,
            raio: medidas.flutuante ? 30 : 0
        )
    }

    private var fundo: some View {
        GeometryReader { geo in
            let borda = CGRect(origin: .zero, size: geo.size)
            forma
                .fill(OmuIOSTema.superficie)
                .shadow(color: .black.opacity(0.10), radius: 14, y: medidas.flutuante ? 4 : -3)
                .overlay {
                    forma.contornoSuperior(em: borda)
                        .stroke(OmuIOSTema.borda.opacity(0.6), lineWidth: 0.5)
                }
        }
        .ignoresSafeArea(edges: medidas.flutuante ? [] : .bottom)
    }

    private func botaoDeAba(_ aba: AbaOmuIOS, titulo: String, simbolo: String) -> some View {
        let selecionada = navegador.aba == aba
        return Button {
            if !selecionada { UISelectionFeedbackGenerator().selectionChanged() }
            navegador.escolher(aba)
        } label: {
            VStack(spacing: 4) {
                Image(systemName: simbolo)
                    .font(.system(size: 21, weight: .semibold))
                    .symbolVariant(selecionada ? .fill : .none)
                    .frame(height: 24)
                Text(titulo)
                    .font(.caption2.weight(.semibold))
                    .lineLimit(1)
            }
            // Como nas barras do sistema, o texto não cresce sem limite:
            // segurar o dedo mostra a versão grande.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .foregroundStyle(selecionada ? OmuIOSTema.destaqueEscuro : OmuIOSTema.textoSecundario)
            .frame(maxWidth: .infinity, minHeight: OmuIOSTema.alvoDeToque)
            .frame(height: medidas.altura)
            .contentShape(Rectangle())
            // Sem isto o texto vira um segundo botão com o mesmo nome.
            .accessibilityHidden(true)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(titulo)
        .accessibilityAddTraits(selecionada ? .isSelected : [])
        .accessibilityShowsLargeContentViewer { Label(titulo, systemImage: simbolo) }
    }
}

/// A bola de voz na barra. Parada, começa uma gravação; com uma gravação
/// aberta, mostra o tempo e só reabre a tela.
struct BotaoDeGravar: View {
    let gravador: GravadorIOS
    let diametro: CGFloat
    let aoTocar: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento

    private var parou: Bool {
        if case .interrompido = gravador.estado { true } else { false }
    }

    var body: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            aoTocar()
        } label: {
            ZStack {
                if gravador.captando && !reduzirMovimento {
                    AnelPulsante(diametro: diametro)
                }
                BolaDeVoz(diametro: diametro)
                    .shadow(color: OmuIOSTema.gravar.opacity(0.3), radius: 8, y: 3)
                conteudo
                    .foregroundStyle(.white)
            }
            .frame(width: diametro, height: diametro)
            .contentShape(Circle())
            .accessibilityHidden(true)
        }
        .buttonStyle(.bola)
        .animation(OmuIOSTema.Movimento.padrao, value: gravador.emCurso)
        .accessibilityLabel(gravador.emCurso ? "Abrir gravação" : "Gravar conversa")
        .accessibilityValue(valorFalado)
        .accessibilityShowsLargeContentViewer {
            Label(gravador.emCurso ? "Abrir gravação" : "Gravar", systemImage: "mic.fill")
        }
    }

    @ViewBuilder
    private var conteudo: some View {
        if gravador.emCurso {
            VStack(spacing: 2) {
                // Parada, escreve o estado: um ⏸ aqui pareceria um botão de
                // pausar, e a pessoa acharia que ainda está gravando.
                if gravador.captando {
                    Image(systemName: "waveform")
                        .font(.system(size: diametro * 0.24, weight: .semibold))
                        .symbolEffect(.variableColor.iterative, isActive: !reduzirMovimento)
                } else {
                    Text(parou ? "Parou" : "Pausada")
                        .font(.system(size: max(12, diametro * 0.15), weight: .bold, design: .rounded))
                }
                Text(FormatadorDeTempoIOS.relogio(TimeInterval(gravador.segundos)))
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
        guard gravador.emCurso else { return "" }
        let tempo = FormatadorDeTempoIOS.falado(TimeInterval(gravador.segundos))
        if parou { return "Interrompida, \(tempo)" }
        return gravador.captando ? tempo : "Pausada, \(tempo)"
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
            .stroke(OmuIOSTema.gravar.opacity(expandido ? 0 : 0.45), lineWidth: 3)
            .frame(width: diametro, height: diametro)
            .scaleEffect(expandido ? 1.3 : 1)
            .onAppear {
                withAnimation(.easeOut(duration: 1.5).repeatForever(autoreverses: false)) { expandido = true }
            }
            .allowsHitTesting(false)
    }
}
