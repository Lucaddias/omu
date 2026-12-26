import AppKit
import PapagaioCore
import SwiftUI

extension Notification.Name {
    static let abrirGravacaoNoApp = Notification.Name("abrirGravacaoNoApp")
    #if DEBUG
    static let mostrarPainelDemonstracao = Notification.Name("mostrarPainelDemonstracao")
    #endif
}

/// Escolhe o host antes de construir qualquer estado ou cena de produção.
@main
enum InicializacaoDoPapagaio {
    @MainActor
    static func main() {
#if OMU_PERF
        PerfProbe.inicializarAntesDoApp()
        let modoPerf = PerfProbe.ativada
#else
        let modoPerf = false
#endif
#if DEBUG
        let demonstracao = Demonstracao.ativa
#else
        let demonstracao = false
#endif
#if DEBUG
        // `-OmuInicializarEsquemaCloudKit`: cria no CloudKit de desenvolvimento
        // os tipos da biblioteca no iCloud, sem dados reais, e encerra.
        if CommandLine.arguments.contains("-OmuInicializarEsquemaCloudKit") {
            Task {
                do {
                    try await EsquemaDoCloudKit.inicializar(
                        containerDoICloud: ServicoDeEquipesCloudKit.identificadorDoContainer
                    )
                    print("OMU_ESQUEMA_OK")
                    exit(0)
                } catch {
                    print("OMU_ESQUEMA_ERRO \(error)")
                    exit(1)
                }
            }
            RunLoop.main.run()
            return
        }
#endif
        let politica = PoliticaDeInicializacaoExterna()
        if politica.permiteServicosExternos || modoPerf || demonstracao {
            PapagaioApp.main()
        } else {
            // Os testes comparam cópias PT-BR das mensagens. Registra apenas
            // um domínio volátil no host de testes; não persiste preferências.
            UserDefaults.standard.setVolatileDomain(
                ["AppleLanguages": ["pt-BR"], "AppleLocale": "pt_BR"],
                forName: UserDefaults.argumentDomain
            )
            HostDeTestesDoPapagaio.main()
        }
    }
}

private struct HostDeTestesDoPapagaio: App {
    var body: some Scene {
        WindowGroup { Color.clear }
    }
}

struct PapagaioApp: App {
    @NSApplicationDelegateAdaptor(DelegadoDeConvitesCloudKit.self) private var delegadoDeConvites

    /// Um só para a janela, os Ajustes, a barra de menus e o painel: a gravação é uma, e a biblioteca também.
    @State private var ambiente: AmbienteDoMac
    private var gravador: GravadorViewModel { ambiente.gravador }

    private static func criarGravador() -> GravadorViewModel {
#if OMU_PERF
        return GravadorViewModel(armazenamento: PerfProbe.configuracao.map { Armazenamento(raiz: $0.raiz) })
#elseif DEBUG
        return Demonstracao.ativa ? Demonstracao.gravador() : GravadorViewModel()
#else
        return GravadorViewModel()
#endif
    }

    init() {
        let novoAmbiente = AmbienteDoMac(gravador: Self.criarGravador())
        _ambiente = State(initialValue: novoAmbiente)
#if OMU_PERF
        PerfProbe.shared.registrarInicioDoApp()
        // A build de perf usa armazenamento e defaults isolados. Não execute
        // migrações do perfil real nem altere preferências nesta build.
        if PerfProbe.ativada {
            novoAmbiente.iniciarObservadoresDoApp()
            return
        }
#endif
        // Modo de diagnóstico do R-11: roda a matriz de configurações do tap
        // dentro deste bundle (que tem a permissão de TCC) e encerra.
        if DiagnosticoTap.pedido {
            DiagnosticoTap.executar()
            exit(0)
        }

        // Antes das views: tarefas gravadas antes de "Não iniciado" existir nasceram marcadas "Em andamento" pelo
        // único padrão que havia então.
        MigracaoDeStatusDeTarefas.executarUmaVez()
        novoAmbiente.iniciarObservadoresDoApp()
    }

    var body: some Scene {
        WindowGroup("", id: "principal") {
            ContentView(ambiente: ambiente)
        }
        .defaultSize(width: 1_000, height: 700)
        // Barra de título transparente pela janela inteira, e não só pela toolbar.
        .windowStyle(.hiddenTitleBar)
        // Sem isto o `minWidth` da `ContentView` é só uma sugestão: a janela continua arrastável abaixo
        // dele e o conteúdo transborda em vez de parar de encolher.
        .windowResizability(.contentMinSize)
        .commands {
            // O app tem uma janela só, com a biblioteca e a gravação.
            CommandGroup(replacing: .newItem) {}
        }

        Settings { AjustesDoMac(ambiente: ambiente) }

        // Único sinal de que o microfone está ligado quando o app está atrás de outra janela ou
        // minimizado. Some quando não há gravação — item de menu permanente vira ruído.
        MenuBarExtra(isInserted: .constant(gravador.gravando)) {
            Text(gravador.pausado ? "Gravação pausada".localized : "Gravando agora".localized)
            Text(TimeInterval(gravador.segundos).comoCronometro)

            Divider()

            Button(gravador.pausado ? "Continuar".localized : "Pausar".localized) {
                Task {
                    if gravador.pausado {
                        await gravador.continuar()
                    } else {
                        await gravador.pausar()
                    }
                }
            }

            Button("Finalizar gravação".localized) {
                Task { await ambiente.concluirGravacao() }
            }
            .disabled(!gravador.gravando || gravador.finalizando)

            Button("Cancelar gravação".localized) {
                Task { await gravador.cancelarComConfirmacao() }
            }
        } label: {
            // Ponto vermelho com o cronômetro: legível de canto de tela, sem depender de o app estar
            // visível.
            Label(
                TimeInterval(gravador.segundos).comoCronometro,
                systemImage: gravador.pausado ? "pause.circle.fill" : "record.circle"
            )
        }
        .menuBarExtraStyle(.menu)
    }
}
