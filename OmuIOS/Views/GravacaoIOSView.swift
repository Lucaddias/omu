import PapagaioCore
import SwiftUI
import UIKit

struct GravacaoIOSView: View {
    @Bindable var store: OmuIOSStore
    let aoConcluirGravacao: (Arquivo) -> Void

    @State private var confirmandoDescarte = false

    var body: some View {
        NavigationStack {
            VStack(spacing: OmuIOSTema.Espaco.secao) {
                Spacer(minLength: 12)

                // Status badge
                SeloDeStatusIOS(
                    texto: textoDeEstado,
                    simbolo: simboloDeEstado,
                    estilo: estiloDeEstado
                )

                // Timer grande monospaced
                Text(FormatadorDeTempoIOS.duracao(store.tempoDecorrido))
                    .font(.system(size: 62, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(OmuIOSTema.texto)
                    .contentTransition(.numericText())

                // Waveform animada com nivelMicrofone
                WaveformIOSView(
                    niveis: store.niveisWaveform,
                    ativa: store.gravando && !store.pausado
                )
                .frame(height: 96)
                .padding(.horizontal, OmuIOSTema.Espaco.largo)

                // Mensagens de aviso ou erro / permissão
                if let erro = store.erroGravacao {
                    VStack(spacing: 10) {
                        Label(erro, systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline)
                            .foregroundStyle(OmuIOSTema.perigo)
                            .multilineTextAlignment(.center)

                        if erro.localizedStandardContains("permissão") || erro.localizedStandardContains("microfone") {
                            Button {
                                if let url = URL(string: UIApplication.openSettingsURLString) {
                                    UIApplication.shared.open(url)
                                }
                            } label: {
                                Label("Abrir Ajustes do iOS", systemImage: "gear")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(OmuIOSTema.destaqueEscuro)
                            }
                        }
                    }
                    .padding(OmuIOSTema.Espaco.medio)
                    .frame(maxWidth: .infinity)
                    .cartaoOmu(raio: 12, borda: OmuIOSTema.perigo.opacity(0.4))
                    .padding(.horizontal, OmuIOSTema.Espaco.largo)
                }

                if let aviso = store.avisoGravacao {
                    Text(aviso)
                        .font(.footnote)
                        .foregroundStyle(OmuIOSTema.textoSecundario)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, OmuIOSTema.Espaco.secao)
                }

                if !store.whisperBaixado {
                    HStack(spacing: 8) {
                        Image(systemName: "info.circle")
                            .foregroundStyle(OmuIOSTema.aviso)
                        Text("Você pode gravar agora e baixar o Whisper (\(store.tamanhoWhisperTexto)) depois para transcrever.")
                            .font(.caption)
                            .foregroundStyle(OmuIOSTema.textoSecundario)
                    }
                    .padding(12)
                    .cartaoOmu(raio: 12)
                    .padding(.horizontal, OmuIOSTema.Espaco.largo)
                }

                Spacer()

                // Controles táteis grandes
                controlesDeGravacao
                    .padding(.horizontal, OmuIOSTema.Espaco.largo)
                    .padding(.bottom, OmuIOSTema.Espaco.secao)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(OmuIOSTema.fundo.ignoresSafeArea())
            .navigationTitle("Gravar")
            .confirmationDialog(
                "Descartar esta gravação?",
                isPresented: $confirmandoDescarte,
                titleVisibility: .visible
            ) {
                Button("Descartar gravação", role: .destructive) {
                    Task { await store.descartarGravacao() }
                }
                Button("Continuar gravando", role: .cancel) {}
            } message: {
                Text("O áudio gravado até agora será apagado permanentemente.")
            }
        }
    }

    private var textoDeEstado: String {
        if !store.gravando { return "Pronto para gravar" }
        return store.pausado ? "Gravação pausada" : "Gravando áudio"
    }

    private var simboloDeEstado: String {
        if !store.gravando { return "mic" }
        return store.pausado ? "pause.circle.fill" : "record.circle"
    }

    private var estiloDeEstado: EstiloDeSeloIOS {
        if !store.gravando { return .neutro }
        return store.pausado ? .aviso : .perigo
    }

    @ViewBuilder
    private var controlesDeGravacao: some View {
        if !store.gravando {
            Button {
                Task { await store.iniciarGravacao() }
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "mic.fill")
                        .font(.title2.weight(.semibold))
                    Text("Iniciar gravação")
                        .font(.headline)
                }
                .foregroundStyle(OmuIOSTema.textoSobrePrimario)
                .frame(maxWidth: .infinity)
                .frame(height: 58)
                .background(OmuIOSTema.preenchimentoPrimario, in: Capsule())
            }
            .buttonStyle(.plain)
        } else {
            VStack(spacing: OmuIOSTema.Espaco.medio) {
                Button {
                    Task {
                        if let salvo = await store.pararESalvarGravacao() {
                            aoConcluirGravacao(salvo)
                        }
                    }
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "stop.circle.fill")
                            .font(.title2)
                        Text("Concluir e transcrever")
                            .font(.headline)
                    }
                    .foregroundStyle(OmuIOSTema.textoSobrePrimario)
                    .frame(maxWidth: .infinity)
                    .frame(height: 56)
                    .background(OmuIOSTema.preenchimentoPrimario, in: Capsule())
                }
                .buttonStyle(.plain)

                HStack(spacing: OmuIOSTema.Espaco.medio) {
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
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(OmuIOSTema.destaqueEscuro)
                        .frame(maxWidth: .infinity)
                        .frame(height: 50)
                        .background(OmuIOSTema.superficie, in: Capsule())
                        .overlay {
                            Capsule().stroke(OmuIOSTema.borda, lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)

                    Button {
                        confirmandoDescarte = true
                    } label: {
                        Label("Descartar", systemImage: "trash")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(OmuIOSTema.perigo)
                            .frame(maxWidth: .infinity)
                            .frame(height: 50)
                            .background(OmuIOSTema.perigo.opacity(0.10), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private struct WaveformIOSView: View {
    let niveis: [Float]
    let ativa: Bool

    var body: some View {
        GeometryReader { geo in
            let quantidade = max(1, niveis.count)
            let espacamento: CGFloat = 4
            let larguraBarra = max(
                2,
                (geo.size.width - CGFloat(quantidade - 1) * espacamento) / CGFloat(quantidade)
            )

            HStack(alignment: .center, spacing: espacamento) {
                ForEach(Array(niveis.enumerated()), id: \.offset) { _, nivel in
                    let altura = max(8, CGFloat(nivel) * geo.size.height)
                    Capsule()
                        .fill(ativa ? OmuIOSTema.destaque : OmuIOSTema.borda)
                        .frame(width: larguraBarra, height: altura)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .animation(.easeOut(duration: 0.12), value: niveis)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 14)
        .cartaoOmu()
    }
}
