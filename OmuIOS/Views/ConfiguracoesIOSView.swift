import PapagaioCore
import SwiftUI

struct ConfiguracoesIOSView: View {
    @Bindable var store: OmuIOSStore
    @State private var confirmandoRemocao = false

    private var versaoApp: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.3.4"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        NavigationStack {
            Form {
                // MARK: - Transcrição local (Whisper)
                Section {
                    LabeledContent("Modelo") {
                        Text(Pesos.whisper.nomeArquivo)
                            .font(.caption.monospaced())
                            .foregroundStyle(OmuIOSTema.textoSecundario)
                    }

                    LabeledContent("Tamanho") {
                        Text(store.tamanhoWhisperTexto)
                    }

                    LabeledContent("Status em disco") {
                        if store.whisperBaixado {
                            SeloDeStatusIOS(texto: "Instalado", simbolo: "checkmark.circle.fill", estilo: .sucesso)
                        } else if store.baixandoModelo {
                            let pct = Int((store.progressoDownload * 100).rounded())
                            SeloDeStatusIOS(texto: "Baixando \(pct)%", simbolo: "arrow.down.circle", estilo: .destaque)
                        } else {
                            SeloDeStatusIOS(texto: "Não baixado", simbolo: "arrow.down.circle", estilo: .aviso)
                        }
                    }

                    if store.baixandoModelo {
                        VStack(alignment: .leading, spacing: 6) {
                            ProgressView(value: store.progressoDownload)
                                .tint(OmuIOSTema.destaqueEscuro)
                            Text(
                                ByteCountFormatter.string(fromByteCount: store.bytesBaixados, countStyle: .file)
                                    + " de "
                                    + ByteCountFormatter.string(fromByteCount: store.bytesTotais, countStyle: .file)
                            )
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(OmuIOSTema.textoSecundario)
                        }

                        Button("Cancelar download", role: .destructive) {
                            store.cancelarDownload()
                        }
                    } else if store.whisperBaixado {
                        Button("Remover modelo Whisper", role: .destructive) {
                            confirmandoRemocao = true
                        }
                    } else {
                        Button {
                            store.baixarWhisper()
                        } label: {
                            Label("Baixar Whisper (\(store.tamanhoWhisperTexto))", systemImage: "arrow.down.circle.fill")
                        }
                    }

                    if let erro = store.erroDownload {
                        Text(erro)
                            .font(.caption)
                            .foregroundStyle(OmuIOSTema.perigo)
                    }
                } header: {
                    Text("Transcrição local (Whisper)")
                } footer: {
                    Text("A transcrição roda 100% no dispositivo com whisper.cpp e aceleração Metal.")
                }

                // MARK: - Resumo na nuvem (Apple Private Cloud Compute)
                Section {
                    let disponibilidade = store.disponibilidadeNuvem
                    let cota = store.cotaNuvem

                    LabeledContent("Disponibilidade") {
                        SeloDeStatusIOS(
                            texto: disponibilidade == .disponivel ? "Disponível" : "Indisponível",
                            simbolo: disponibilidade == .disponivel ? "checkmark.icloud.fill" : "icloud.slash",
                            estilo: disponibilidade == .disponivel ? .sucesso : .aviso
                        )
                    }

                    Text(disponibilidade.mensagem)
                        .font(.footnote)
                        .foregroundStyle(OmuIOSTema.textoSecundario)

                    LabeledContent("Cota diária") {
                        Text(textoDaCota(cota))
                            .foregroundStyle(
                                cota.limiteAtingido
                                    ? OmuIOSTema.perigo
                                    : (cota.proximaDoLimite ? OmuIOSTema.aviso : OmuIOSTema.sucesso)
                            )
                    }

                    if let reiniciaEm = cota.reiniciaEm {
                        LabeledContent("Renovação") {
                            Text(FormatadorDeTempoIOS.dataComHora(reiniciaEm))
                                .font(.caption)
                        }
                    }

                    if cota.podeAumentar {
                        Button("Ver opções") {
                            store.abrirOpcoesDeLimiteNuvem()
                        }
                    }
                } header: {
                    Text("Resumo na nuvem (Apple Private Cloud Compute)")
                } footer: {
                    Text("No iOS, o resumo usa automaticamente o Apple Private Cloud Compute, dispensando o download do modelo Qwen de 6,2 GB. Se a nuvem não estiver disponível, as transcrições continuam sendo salvas localmente.")
                }

                // MARK: - Diagnóstico
                Section("Diagnóstico") {
                    LabeledContent("Versão do app", value: versaoApp)
                    LabeledContent("Transcrição") {
                        Text(store.identificadorTranscricao)
                            .font(.caption.monospaced())
                            .foregroundStyle(OmuIOSTema.textoSecundario)
                    }
                    LabeledContent("Resumo") {
                        Text(store.identificadorResumo)
                            .font(.caption.monospaced())
                            .foregroundStyle(OmuIOSTema.textoSecundario)
                    }
                    LabeledContent("Diarização") {
                        Text(
                            store.diarizacaoDisponivel
                                ? GerenciadorDeModelosDeDiarizacao.identificador
                                : "Indisponível"
                        )
                        .font(.caption.monospaced())
                        .foregroundStyle(OmuIOSTema.textoSecundario)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(OmuIOSTema.fundo.ignoresSafeArea())
            .navigationTitle("Ajustes")
            .onAppear {
                store.atualizarEstadoDoModelo()
            }
            .confirmationDialog(
                "Remover o modelo Whisper (\(store.tamanhoWhisperTexto))?",
                isPresented: $confirmandoRemocao,
                titleVisibility: .visible
            ) {
                Button("Remover modelo", role: .destructive) {
                    Task { await store.removerWhisper() }
                }
                Button("Cancelar", role: .cancel) {}
            } message: {
                Text("Suas conversas e transcrições continuam salvas. Você poderá baixar o modelo novamente quando precisar transcrever.")
            }
        }
    }

    private func textoDaCota(_ cota: CotaDaNuvemPrivada) -> String {
        if cota.limiteAtingido { return "Limite diário atingido" }
        if cota.proximaDoLimite { return "Próxima do limite" }
        return "Normal"
    }
}
