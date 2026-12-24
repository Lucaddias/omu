import SwiftUI

@main
struct OmuIOSApp: App {
    var body: some Scene {
        WindowGroup {
            // Os testes de unidade rodam dentro do app e criam os próprios
            // objetos: o hospedeiro não pode abrir a biblioteca de verdade.
            if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
                Color.clear
            } else {
                Raiz()
            }
        }
    }
}

private struct Raiz: View {
    @State private var store = OmuIOSStore()
    @State private var navegador = NavegadorIOS()

    var body: some View {
        OmuIOSRootView(store: store, navegador: navegador)
            .environment(navegador)
    }
}
