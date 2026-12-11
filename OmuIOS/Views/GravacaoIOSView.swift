import PapagaioCore
import SwiftUI
import UIKit

struct GravacaoIOSView: View {
    @Bindable var store: OmuIOSStore
    let aoDescartarGravacao: () -> Void
    let aoConcluirGravacao: (Arquivo) -> Void

    @State private var confirmandoDescarte = false

    var body: some View {
        VStack(spacing: 0) {
            Text("Gravar")
                .font(.largeTitle.bold())
                .foregroundStyle(OmuIOSTema.texto)
                .padding(.top, OmuIOSTema.Espaco.largo)
                .accessibilityAddTraits(.isHeader)

            conteudoDaGravacao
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

    private var conteudoDaGravacao: some View {
        GeometryReader { geometria in
            ScrollView {
                VStack(spacing: OmuIOSTema.Espaco.medio) {
                    Spacer(minLength: OmuIOSTema.Espaco.curto)

                    let tamanho = tamanhoDoOrbe(em: geometria.size)
                    OrbeDeVozIOSView(
                        nivel: store.nivelAtualMicrofone,
                        niveis: store.niveisWaveform,
                        gravando: store.gravando,
                        pausado: store.pausado
                    )
                    .frame(width: tamanho, height: tamanho)

                    let duracao = FormatadorDeTempoIOS.duracao(store.tempoDecorrido)
                    Text(duracao)
                        .font(.system(.largeTitle, design: .rounded, weight: .bold).monospacedDigit())
                        .contentTransition(.numericText())
                        .accessibilityLabel("Tempo de gravação")
                        .accessibilityValue(duracao)

                    mensagensDeGravacao

                    Spacer(minLength: OmuIOSTema.Espaco.curto)

                    if store.gravando {
                        controlesDeGravacao
                    }
                }
                .foregroundStyle(OmuIOSTema.texto)
                .padding(OmuIOSTema.Espaco.largo)
                .frame(maxWidth: .infinity)
                .frame(minHeight: geometria.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }

    private func tamanhoDoOrbe(em tamanho: CGSize) -> CGFloat {
        max(100, min(260, tamanho.width * 0.66, tamanho.height * 0.48))
    }

    @ViewBuilder
    private var mensagensDeGravacao: some View {
        if let erro = store.erroGravacao {
            Label(erro, systemImage: "exclamationmark.triangle.fill")
                .foregroundStyle(OmuIOSTema.perigo)
                .multilineTextAlignment(.center)

            if erro.localizedStandardContains("permissão") || erro.localizedStandardContains("microfone") {
                Button("Abrir Ajustes do iOS", systemImage: "gear") {
                    if let url = URL(string: UIApplication.openSettingsURLString) {
                        UIApplication.shared.open(url)
                    }
                }
            }
        }

        if let aviso = store.avisoGravacao {
            Text(aviso)
                .font(.footnote)
                .foregroundStyle(OmuIOSTema.textoSecundario)
                .multilineTextAlignment(.center)
        }
    }

    private var controlesDeGravacao: some View {
        HStack(spacing: OmuIOSTema.Espaco.largo) {
            Button {
                Task {
                    if store.pausado {
                        await store.retomarGravacao()
                    } else {
                        await store.pausarGravacao()
                    }
                }
            } label: {
                Label(
                    store.pausado ? "Retomar" : "Pausar",
                    systemImage: store.pausado ? "play.fill" : "pause.fill"
                )
                .foregroundStyle(OmuIOSTema.destaqueEscuro)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }

            Button(role: .destructive) {
                confirmandoDescarte = true
            } label: {
                Label("Descartar", systemImage: "trash")
                    .foregroundStyle(OmuIOSTema.perigo)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
            }
        }
        .font(.subheadline.weight(.semibold))
        .buttonStyle(.plain)
    }
}
