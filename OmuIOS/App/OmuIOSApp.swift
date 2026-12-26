import SwiftUI
import UIKit

@main
struct OmuIOSApp: App {
    @UIApplicationDelegateAdaptor(DelegadoOmuIOS.self) private var delegado

    var body: some Scene {
        WindowGroup {
            if let store = delegado.store { Raiz(store: store) } else { Color.clear }
        }
    }
}

/// Dono do estado: o iOS pode abrir o app em segundo plano, sem janela, só para entregar uma gravação do relógio.
@MainActor
final class DelegadoOmuIOS: NSObject, UIApplicationDelegate {
    /// `nil` nos testes de unidade: o hospedeiro não pode abrir a biblioteca de verdade.
    let store: OmuIOSStore?

    override init() {
        let emTestes = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        store = emTestes ? nil : OmuIOSStore()
        super.init()
    }

    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        store?.relogio.ativar()
        return true
    }
}

private struct Raiz: View {
    let store: OmuIOSStore
    @State private var navegador = NavegadorIOS()

    var body: some View {
        OmuIOSRootView(store: store, navegador: navegador)
            .environment(navegador)
    }
}
