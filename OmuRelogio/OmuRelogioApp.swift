import SwiftUI
import WatchKit

@main
struct OmuRelogioApp: App {
    @WKApplicationDelegateAdaptor(DelegadoDoRelogio.self) private var delegado
    @Environment(\.scenePhase) private var fase

    var body: some Scene {
        WindowGroup {
            RaizDoRelogio(store: delegado.store)
                .task { await delegado.store.iniciar() }
                .onChange(of: fase) { _, nova in
                    if nova == .active { delegado.store.sincronizar(consultar: true) }
                }
        }
    }
}

@MainActor
final class DelegadoDoRelogio: NSObject, WKApplicationDelegate {
    let store = RelogioStore()

    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for tarefa in backgroundTasks {
            if let conectividade = tarefa as? WKWatchConnectivityRefreshBackgroundTask {
                Task { @MainActor [weak self] in
                    guard let self else {
                        conectividade.setTaskCompletedWithSnapshot(false)
                        return
                    }
                    await self.store.iniciar()
                    self.store.sincronizar(consultar: true)
                    let limite = ContinuousClock.now + .seconds(20)
                    while self.store.temEntregasPendentes, ContinuousClock.now < limite {
                        try? await Task.sleep(for: .milliseconds(100))
                    }
                    self.store.sincronizar(consultar: false)
                    conectividade.setTaskCompletedWithSnapshot(false)
                }
            } else {
                tarefa.setTaskCompletedWithSnapshot(false)
            }
        }
    }
}

/// Uma tela de cada vez: gravando, a bola da entrada cresce e ocupa o lugar dela.
private struct RaizDoRelogio: View {
    let store: RelogioStore

    private var gravando: Bool { store.gravador.atual != nil }

    var body: some View {
        ZStack {
            if gravando {
                GravandoNoRelogio(store: store).transition(.scale(scale: 0.7).combined(with: .opacity))
            } else {
                InicioNoRelogio(store: store).transition(.opacity)
            }
        }
        .animation(OmuTema.Movimento.bola, value: gravando)
        .tint(OmuTema.destaque)
        .alert("Não deu para gravar", isPresented: Binding { avisoFora != nil } set: { if !$0 { store.gravador.dispensarAviso() } }) {
            Button("OK") { store.gravador.dispensarAviso() }
        } message: {
            Text(avisoFora ?? "")
        }
    }

    /// Durante a gravação, o aviso aparece na própria tela dela.
    private var avisoFora: String? { gravando ? nil : store.gravador.aviso }
}
