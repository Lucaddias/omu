import SwiftUI

/// As conversas de uma pasta, na mesma lista de sempre.
struct ConteudoDaPastaIOS: View {
    let store: OmuIOSStore
    /// `nil`: as conversas que não estão em pasta nenhuma.
    let pasta: String?

    var body: some View {
        ListaDeConversasIOS(
            store: store,
            cartoes: store.pastas.conversas(em: pasta, de: store.biblioteca.cartoes),
            mostrarPasta: false
        ) {
            if let pasta { PastaVaziaIOS(pasta: pasta) } else { TudoOrganizadoIOS() }
        }
        .navigationTitle(pasta ?? "Sem pasta")
        .toolbarTitleDisplayMode(.inline)
        .refreshable { await store.atualizar() }
    }
}
