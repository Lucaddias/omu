import PapagaioCore
import SwiftUI

/// Para onde cada destino leva, igual nas duas abas.
struct DestinoIOSView: View {
    let store: OmuIOSStore
    let destino: DestinoIOS

    var body: some View {
        switch destino {
        case let .conversa(id, foco): DetalheDaConversaIOSView(store: store, arquivoID: id, foco: foco)
        case let .pasta(nome): ConteudoDaPastaIOS(store: store, pasta: nome)
        case .semPasta: ConteudoDaPastaIOS(store: store, pasta: nil)
        }
    }
}
