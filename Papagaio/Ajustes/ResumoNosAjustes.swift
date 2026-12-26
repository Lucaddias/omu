import PapagaioCore
import SwiftUI

/// Onde o resumo é feito. Trocar muda uma promessa do app: na nuvem, o texto da conversa sai do Mac. Por isso o
/// que sai e o limite do dia ficam à vista, ao lado da escolha.
struct ResumoNosAjustes: View {
    let ambiente: AmbienteDoMac

    var body: some View {
        PaginaDosAjustes {
            if let modelos = ambiente.modelos {
                onde(modelos)
                if modelos.modo == .nuvemPrivada { nuvem(modelos) } else { neste(modelos) }
                if let erro = modelos.erro { Section { ExplicacaoNosAjustes(erro.localized, tom: OmuTema.perigo) } }
            } else {
                Section { ExplicacaoNosAjustes("Abrindo a biblioteca…".localized) }
            }
        }
        .onAppear { ambiente.modelos?.verificar() }
    }

    @ViewBuilder
    private func onde(_ modelos: ModelosViewModel) -> some View {
        let podeEscolher = modelos.nuvemDisponivel || modelos.modo == .nuvemPrivada
        Section("Onde o resumo é feito".localized) {
            Picker("Onde o resumo é feito".localized, selection: Binding { modelos.modo } set: { modelos.escolherModo($0) }) {
                opcao("Neste Mac".localized, "Nada sai daqui. Precisa de 6,2 GB em disco e 18 GB de memória.".localized).tag(ModoDeResumo.local)
                opcao(
                    "Nuvem privada da Apple".localized,
                    podeEscolher
                        ? "O texto da conversa vai para a Apple, que não o guarda. O áudio continua aqui.".localized
                        : modelos.motivoDaNuvemIndisponivel.localized
                )
                .tag(ModoDeResumo.nuvemPrivada)
            }
            .pickerStyle(.radioGroup)
            .labelsHidden()
            .disabled(!podeEscolher)
        }
    }

    private func opcao(_ titulo: String, _ detalhe: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(titulo)
            ExplicacaoNosAjustes(detalhe)
        }
        .padding(.vertical, 3)
    }

    @ViewBuilder
    private func neste(_ modelos: ModelosViewModel) -> some View {
        Section("Modelo do resumo".localized) {
            if modelos.qwenBaixado {
                Label("Pronto para usar".localized, systemImage: "checkmark.circle.fill").foregroundStyle(OmuTema.sucesso)
            } else if modelos.baixandoResumo {
                ProgressoDoDownload(modelos: modelos)
            } else if modelos.pastaEscolhida == nil {
                LabeledContent {
                    Button("Baixar %@".localized(ModelosViewModel.formatarTamanho(Pesos.qwen35_9B.bytes))) { modelos.baixarResumo() }
                        .disabled(modelos.baixando)
                } label: {
                    Text("Falta baixar".localized)
                    ExplicacaoNosAjustes("Dá para transcrever sem ele: só o resumo espera.".localized)
                }
            } else {
                ExplicacaoNosAjustes("O modelo do resumo não está nesta pasta.".localized, tom: OmuTema.aviso)
            }
            PastaDosModelos(ambiente: ambiente, modelos: modelos)
        }
    }

    @ViewBuilder
    private func nuvem(_ modelos: ModelosViewModel) -> some View {
        let cota = NuvemPrivada.cota
        Section {
            LabeledContent("Limite de hoje".localized) {
                Text(texto(da: cota)).foregroundStyle(cota.limiteAtingido || cota.proximaDoLimite ? OmuTema.aviso : OmuTema.textoSecundario)
            }
            if cota.podeAumentar { Button("Ver opções de limite".localized) { NuvemPrivada.mostrarOpcoesDeLimite() } }
        } footer: {
            ExplicacaoNosAjustes("Sem internet, ou com o limite atingido, o resumo espera e sai sozinho depois.".localized)
        }
        if modelos.podeRemoverModeloLocal {
            Section {
                LabeledContent {
                    Button("Remover".localized, role: .destructive, action: modelos.removerModeloLocal)
                } label: {
                    Text("Modelo guardado neste Mac".localized)
                    ExplicacaoNosAjustes("Ocupa 6,2 GB e resume quando a nuvem não puder.".localized)
                }
            }
        }
    }

    private func texto(da cota: CotaDaNuvemPrivada) -> String {
        guard cota.limiteAtingido else { return (cota.proximaDoLimite ? "Perto do fim" : "Disponível").localized }
        return cota.reiniciaEm.map {
            let quando = FormatadorDeTempo.dataComHora($0)
            let emPortugues = FormatadorDeTempo.locale.language.languageCode == .portuguese
            return "Atingido. Volta %@".localized(emPortugues ? quando.lowercased() : quando)
        } ?? "Atingido".localized
    }
}
