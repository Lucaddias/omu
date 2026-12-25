import SwiftUI
import UIKit

extension Antigo {
struct BarraNavegacaoIOSView: View {
    @Binding var abaSelecionada: AbaOmuIOS
    let gravando: Bool
    let pausado: Bool
    let aoTocarGravar: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento

    private let alturaDaBarra: CGFloat = 68
    private let diametroBotaoCentral: CGFloat = 68
    private let larguraAnelRecorte: CGFloat = 3
    private let salienciaSuperior: CGFloat = 18

    private var podeConcluir: Bool { gravando && abaSelecionada == .gravar }
    private var gravandoEmOutraAba: Bool { gravando && abaSelecionada != .gravar }
    private var devePulsar: Bool { gravando && !pausado && !reduzirMovimento }

    private enum EstadoBotaoCentral: Equatable {
        case ocioso
        case gravandoNaTela
        case gravandoEmOutraAba
    }

    private var estadoBotaoCentral: EstadoBotaoCentral {
        if podeConcluir { return .gravandoNaTela }
        if gravandoEmOutraAba { return .gravandoEmOutraAba }
        return .ocioso
    }

    private var rotuloDeGravacao: String {
        if podeConcluir { return "Concluir gravação" }
        return gravando ? "Abrir gravação" : "Gravar"
    }

    private var margemInferiorBotaoCentral: CGFloat {
        max(0, alturaDaBarra + salienciaSuperior - diametroBotaoCentral - larguraAnelRecorte)
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: OmuIOSTema.Espaco.medio) {
            botaoDeAba(
                .ajustes,
                legenda: "Ajustes",
                acessibilidade: "Configurações",
                simboloAtivo: "gearshape.fill",
                simboloInativo: "gearshape"
            )
            .frame(maxWidth: .infinity)
            .padding(.bottom, 4)

            botaoCentralDeGravacao
                .padding(.bottom, margemInferiorBotaoCentral)

            botaoDeAba(
                .conversas,
                legenda: "Conversas",
                acessibilidade: "Conversas",
                simboloAtivo: "bubble.left.and.text.bubble.right.fill",
                simboloInativo: "bubble.left.and.text.bubble.right"
            )
            .frame(maxWidth: .infinity)
            .padding(.bottom, 4)
        }
        .padding(.horizontal, OmuIOSTema.Espaco.largo)
        .background(alignment: .bottom) {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(OmuIOSTema.borda.opacity(0.45))
                    .frame(height: 0.5)
                Spacer(minLength: 0)
            }
            .frame(height: alturaDaBarra)
            .background(OmuIOSTema.superficie, ignoresSafeAreaEdges: .bottom)
        }
    }

    private var botaoCentralDeGravacao: some View {
        let diametroExterno = diametroBotaoCentral + larguraAnelRecorte * 2

        return Button {
            let impacto = UIImpactFeedbackGenerator(style: .medium)
            impacto.impactOccurred()
            aoTocarGravar()
        } label: {
            TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !devePulsar)) { timeline in
                let tempo = timeline.date.timeIntervalSinceReferenceDate
                let pulso = devePulsar ? (0.5 + 0.5 * sin(tempo * 3.4)) : 0

                ZStack {
                    if podeConcluir && !pausado {
                        Circle()
                            .stroke(
                                OmuIOSTema.perigo.opacity(reduzirMovimento ? 0.24 : (0.14 + 0.22 * (1 - pulso))),
                                lineWidth: 2.5
                            )
                            .frame(
                                width: diametroExterno + (reduzirMovimento ? 4 : CGFloat(2 + 10 * pulso)),
                                height: diametroExterno + (reduzirMovimento ? 4 : CGFloat(2 + 10 * pulso))
                            )
                            .allowsHitTesting(false)
                    }

                    Circle()
                        .fill(OmuIOSTema.fundo)
                        .frame(width: diametroExterno, height: diametroExterno)

                    Circle()
                        .fill(OmuIOSTema.perigo)
                        .frame(width: diametroBotaoCentral, height: diametroBotaoCentral)
                        .shadow(color: OmuIOSTema.perigo.opacity(0.28), radius: 12, y: 4)

                    if podeConcluir && pausado {
                        Circle()
                            .stroke(OmuIOSTema.aviso, lineWidth: 2.5)
                            .frame(width: diametroBotaoCentral + 3, height: diametroBotaoCentral + 3)
                            .allowsHitTesting(false)
                    }

                    iconeDoBotaoCentral(pulso: pulso)
                }
                .frame(width: diametroExterno, height: diametroExterno)
                .contentShape(Circle())
            }
        }
        .buttonStyle(.plain)
        .animation(.spring(response: 0.32, dampingFraction: 0.74), value: estadoBotaoCentral)
        .animation(.easeInOut(duration: 0.22), value: pausado)
        .accessibilityLabel(rotuloDeGravacao)
        .accessibilityValue(gravando ? (pausado ? "Pausada" : "Em andamento") : "")
    }

    @ViewBuilder
    private func iconeDoBotaoCentral(pulso: Double) -> some View {
        switch estadoBotaoCentral {
        case .ocioso:
            Image(systemName: "mic.fill")
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(.white)
                .transition(.scale(scale: 0.68).combined(with: .opacity))

        case .gravandoNaTela:
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(.white)
                .frame(width: 22, height: 22)
                .transition(.scale(scale: 0.68).combined(with: .opacity))

        case .gravandoEmOutraAba:
            Image(systemName: "waveform")
                .font(.system(size: 23, weight: .semibold))
                .foregroundStyle(.white.opacity(devePulsar ? (0.78 + 0.22 * pulso) : 1))
                .scaleEffect(devePulsar ? CGFloat(0.95 + 0.08 * pulso) : 1)
                .transition(.scale(scale: 0.68).combined(with: .opacity))
        }
    }

    private func botaoDeAba(
        _ aba: AbaOmuIOS,
        legenda: String,
        acessibilidade: String,
        simboloAtivo: String,
        simboloInativo: String
    ) -> some View {
        let selecionada = abaSelecionada == aba
        return Button {
            abaSelecionada = aba
        } label: {
            VStack(spacing: 3) {
                Image(systemName: selecionada ? simboloAtivo : simboloInativo)
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(selecionada ? OmuIOSTema.destaqueEscuro : OmuIOSTema.textoSecundario)
                    .frame(width: 44, height: 44)
                    .background(
                        selecionada ? OmuIOSTema.destaqueSuave : OmuIOSTema.superficieSuave,
                        in: Circle()
                    )

                Text(legenda)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(selecionada ? OmuIOSTema.destaqueEscuro : OmuIOSTema.textoSecundario)
                    .lineLimit(1)
            }
            .frame(minWidth: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(.easeInOut(duration: 0.18), value: selecionada)
        .accessibilityLabel(acessibilidade)
        .accessibilityAddTraits(selecionada ? .isSelected : [])
    }
}
}
