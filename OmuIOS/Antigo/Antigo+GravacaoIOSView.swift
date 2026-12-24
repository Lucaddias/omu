import SwiftUI
import UIKit

extension Antigo {
struct GravacaoIOSView: View {
    @Bindable var store: OmuIOSStore
    let aoDescartarGravacao: () -> Void

    @State private var confirmandoDescarte = false

    var body: some View {
        GeometryReader { geometria in
            ScrollView {
                VStack(spacing: 0) {
                    Text("Gravar")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(OmuIOSTema.texto)
                        .frame(maxWidth: .infinity)
                        .padding(.top, OmuIOSTema.Espaco.largo)
                        .accessibilityAddTraits(.isHeader)

                    Spacer(minLength: OmuIOSTema.Espaco.largo)

                    let tamanhoOrbe = tamanhoDoOrbe(em: geometria.size)
                    OrbeDeVozIOSView(
                        nivel: store.nivelAtualMicrofone,
                        niveis: store.niveisWaveform,
                        gravando: store.gravando,
                        pausado: store.pausado
                    )
                    .frame(width: tamanhoOrbe, height: tamanhoOrbe)

                    let duracao = FormatadorDeTempoIOS.duracao(store.tempoDecorrido)
                    Text(duracao)
                        .font(.system(size: 48, weight: .semibold, design: .rounded).monospacedDigit())
                        .foregroundStyle(OmuIOSTema.texto)
                        .contentTransition(.numericText())
                        .padding(.top, OmuIOSTema.Espaco.medio)
                        .accessibilityLabel("Tempo de gravação")
                        .accessibilityValue(duracao)

                    mensagensDiscretas
                        .padding(.top, OmuIOSTema.Espaco.curto)
                        .padding(.horizontal, OmuIOSTema.Espaco.secao)

                    Spacer(minLength: OmuIOSTema.Espaco.largo)

                    ZStack {
                        if store.gravando {
                            controlesDeGravacao
                                .transition(.opacity.combined(with: .scale(scale: 0.92)))
                        }
                    }
                    .frame(minHeight: 74)
                    .padding(.bottom, OmuIOSTema.Espaco.secao)
                }
                .frame(maxWidth: .infinity)
                .frame(minHeight: geometria.size.height)
                .animation(.spring(response: 0.34, dampingFraction: 0.82), value: store.gravando)
                .animation(.easeInOut(duration: 0.2), value: store.pausado)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
        .background(OmuIOSTema.fundo.ignoresSafeArea())
        .confirmationDialog(
            "Descartar esta gravação?",
            isPresented: $confirmandoDescarte,
            titleVisibility: .visible
        ) {
            Button("Descartar gravação", role: .destructive) {
                Task {
                    await store.descartarGravacao()
                    aoDescartarGravacao()
                }
            }
            Button("Continuar gravando", role: .cancel) {}
        } message: {
            Text("O áudio gravado até agora será apagado permanentemente.")
        }
    }

    private func tamanhoDoOrbe(em tamanho: CGSize) -> CGFloat {
        max(168, min(276, tamanho.width * 0.72, tamanho.height * 0.44))
    }

    @ViewBuilder
    private var mensagensDiscretas: some View {
        VStack(spacing: OmuIOSTema.Espaco.curto) {
            if store.pausado {
                Text("Pausado")
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(OmuIOSTema.aviso)
            }

            if let erro = store.erroGravacao {
                Text(erro)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(OmuIOSTema.perigo)
                    .multilineTextAlignment(.center)

                if erro.localizedStandardContains("permissão") || erro.localizedStandardContains("microfone") {
                    Button("Abrir Ajustes do iOS") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(OmuIOSTema.destaqueEscuro)
                    .buttonStyle(.plain)
                }
            }

            if let aviso = store.avisoGravacao {
                Text(aviso)
                    .font(.footnote)
                    .foregroundStyle(OmuIOSTema.textoSecundario)
                    .multilineTextAlignment(.center)
            }

            if !store.previa.isEmpty {
                Text(String(store.previa.suffix(180)))
                    .lineLimit(3)
                    .font(.callout)
                    .accessibilityLabel("Transcrição ao vivo")
                    .accessibilityValue(store.previa)
            }
            if store.motor == .whisper && !store.whisperBaixado && store.erroGravacao == nil {
                Text("Baixe o Whisper em Ajustes para transcrever.")
                    .font(.caption)
                    .foregroundStyle(OmuIOSTema.textoSecundario)
                    .multilineTextAlignment(.center)
            }
        }
    }

    private var controlesDeGravacao: some View {
        HStack(spacing: 48) {
            Button {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                Task {
                    if store.pausado {
                        await store.retomarGravacao()
                    } else {
                        await store.pausarGravacao()
                    }
                }
            } label: {
                VStack(spacing: 6) {
                    Image(systemName: store.pausado ? "play.fill" : "pause.fill")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(OmuIOSTema.destaqueEscuro)
                        .frame(width: 48, height: 48)
                        .background(OmuIOSTema.superficieSuave, in: Circle())

                    Text(store.pausado ? "Retomar" : "Pausar")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(OmuIOSTema.textoSecundario)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(store.pausado ? "Retomar gravação" : "Pausar gravação")

            Button(role: .destructive) {
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                confirmandoDescarte = true
            } label: {
                VStack(spacing: 6) {
                    Image(systemName: "trash")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(OmuIOSTema.perigo)
                        .frame(width: 48, height: 48)
                        .background(OmuIOSTema.perigo.opacity(0.12), in: Circle())

                    Text("Descartar")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(OmuIOSTema.perigo)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Descartar gravação")
        }
    }
}
}
