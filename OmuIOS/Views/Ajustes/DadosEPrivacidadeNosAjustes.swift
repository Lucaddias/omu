import AVFoundation
import PapagaioCore
import Speech
import SwiftUI
import UIKit

struct ResumoNosAjustes: View {
    let store: OmuIOSStore
    var disponibilidadeSimulada: DisponibilidadeDaNuvemPrivada? = nil
    var cotaSimulada: CotaDaNuvemPrivada? = nil

    var body: some View {
        let disponibilidade = disponibilidadeSimulada ?? NuvemPrivada.disponibilidade
        let cota = cotaSimulada ?? NuvemPrivada.cota
        TelaDeAjustes {
            ExplicacaoDeAjustes("O resumo reúne os pontos principais e os próximos passos da conversa.")
            GrupoDeAjustes("Nuvem privada da Apple") {
                LinhaDeAjustes("Resumo", valor: disponibilidade == .disponivel ? "Disponível" : "Indisponível")
                if disponibilidade == .disponivel {
                    LinhaDeAjustes("Cota diária", valor: DadosDosAjustes.cota(cota))
                    if let reinicio = cota.reiniciaEm {
                        LinhaDeAjustes("Renova em", valor: FormatadorDeTempoIOS.dataComHora(reinicio))
                    }
                    if cota.podeAumentar {
                        Button("Ver opções de limite", action: NuvemPrivada.mostrarOpcoesDeLimite)
                            .frame(minHeight: OmuIOSTema.alvoDeToque)
                    }
                }
            }
            if disponibilidade != .disponivel { ExplicacaoDeAjustes(disponibilidade.mensagem) }
            GrupoDeAjustes("Depois de transcrever") {
                Toggle(isOn: Binding(get: { store.processador.resumirSozinho },
                                     set: { store.processador.resumirSozinho = $0 })) {
                    Text("Resumir sozinho depois de transcrever")
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.vertical, OmuIOSTema.Espaco.medio)
                .tint(OmuIOSTema.preenchimentoPrimario)
            }
            ExplicacaoDeAjustes("Para gerar o resumo, o texto da transcrição vai para a nuvem privada da Apple. O pedido de resumo não inclui o áudio e usa a cota diária.")
        }
    }
}

struct ICloudNosAjustes: View {
    let conta: ContaDosAjustes
    let consultar: () async -> Void
    @Environment(\.openURL) private var abrirURL

    var body: some View {
        TelaDeAjustes {
            GrupoDeAjustes("Conta Apple") {
                LinhaDeAjustes("iCloud", simbolo: "icloud", valor: conta.titulo)
                if conta == .indisponivel {
                    Button { Task { await consultar() } } label: { LinhaDeAjustes("Tentar novamente") }
                }
                if conta == .semConta || conta == .restrita {
                    Button {
                        if let url = URL(string: UIApplication.openSettingsURLString) { abrirURL(url) }
                    } label: { LinhaDeAjustes("Abrir Ajustes do iPhone", temSeta: true) }
                }
            }
            ExplicacaoDeAjustes(conta.explicacao)
            GrupoDeAjustes("O que sincroniza") {
                LinhaDeAjustes("Conversas, transcrições, resumos, notas e lixeira", simbolo: "text.bubble")
                LinhaDeAjustes("Áudios gravados ou importados", simbolo: "waveform")
            }
            ExplicacaoDeAjustes("Uma cópia do áudio sobe depois de gravar ou importar. Em outro aparelho, o áudio só baixa quando você abre a conversa.")
        }
    }
}

struct PrivacidadeNosAjustes: View {
    @Environment(\.scenePhase) private var fase
    @Environment(\.openURL) private var abrirURL
    @State private var microfone = ""
    @State private var fala = ""

    var body: some View {
        TelaDeAjustes {
            ExplicacaoDeAjustes("O Ōmu transcreve no aparelho. Com o iCloud ativo, áudio, transcrição, resumo e notas também ficam no seu iCloud. Para resumir, o texto da transcrição vai para a nuvem privada da Apple.")
            GrupoDeAjustes("Permissões") {
                LinhaDeAjustes("Microfone", simbolo: "mic", valor: microfone)
                LinhaDeAjustes("Reconhecimento de fala", simbolo: "waveform", valor: fala)
            }
            ExplicacaoDeAjustes("O microfone permite gravar. O reconhecimento de fala é usado pelo método iPhone.")
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            RodapeDosAjustes {
                Button("Abrir Ajustes do iPhone") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { abrirURL(url) }
                }
                .buttonStyle(.omuSecundario(larguraTotal: true))
            }
        }
        .task(id: fase) {
            switch AVAudioApplication.shared.recordPermission {
            case .granted: microfone = "Permitido"
            case .denied: microfone = "Negado"
            case .undetermined: microfone = "Ainda não solicitado"
            @unknown default: microfone = "Indisponível"
            }
            switch SFSpeechRecognizer.authorizationStatus() {
            case .authorized: fala = "Permitido"
            case .denied: fala = "Negado"
            case .restricted: fala = "Restrito"
            case .notDetermined: fala = "Ainda não solicitado"
            @unknown default: fala = "Indisponível"
            }
        }
    }
}

struct SobreNosAjustes: View {
    let store: OmuIOSStore

    var body: some View {
        TelaDeAjustes {
            VStack(spacing: OmuIOSTema.Espaco.medio) {
                BolaDoPapagaio(diametro: 112)
                VStack(spacing: 2) {
                    Text("Ōmu").font(.title2.bold())
                    ExplicacaoDeAjustes("Versão \(DadosDosAjustes.versao)")
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, OmuIOSTema.Espaco.medio)
            .accessibilityElement(children: .combine)
            GrupoDeAjustes("Suporte") {
                Button {
                    UIPasteboard.general.string = [
                        "Ōmu \(DadosDosAjustes.versao)",
                        "iOS \(UIDevice.current.systemVersion)",
                        "Transcrição: \(store.modelos.identificadorDaTranscricao)",
                        "Resumo: \(NuvemPrivadaEngine.identificador)",
                        "Separação de vozes: \(store.separaVozes ? "disponível" : "indisponível")"
                    ].joined(separator: "\n")
                    store.avisos.mostrar("Dados para o suporte copiados")
                } label: {
                    LinhaDeAjustes("Copiar dados para o suporte", simbolo: "document.on.document")
                }
                .buttonStyle(.plain)
            }
            ExplicacaoDeAjustes("A cópia inclui dados do app e do sistema, sem conversas ou dados da sua conta.")
        }
    }
}

struct ArmazenamentoNosAjustes<Atalhos: View>: View {
    let espaco: EspacoDosAjustes?
    @ViewBuilder var atalhos: () -> Atalhos

    var body: some View {
        TelaDeAjustes {
            GrupoDeAjustes("Espaço usado neste iPhone") {
                LinhaDeAjustes("Áudios", valor: espaco.map { EspacoDosAjustes.formatar($0.audios) } ?? "Medindo…")
                LinhaDeAjustes("Whisper", valor: espaco.map { EspacoDosAjustes.formatar($0.whisper) } ?? "Medindo…")
            }
            GrupoDeAjustes("Liberar espaço", conteudo: atalhos)
        }
    }
}
