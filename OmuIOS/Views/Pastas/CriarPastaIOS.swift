import SwiftUI

extension PastasIOS {
    /// A pasta que já usa este nome, como ela está escrita.
    func nomeIgual(a nome: String) -> String? {
        let limpo = nome.trimmingCharacters(in: .whitespacesAndNewlines)
        return nomes.first { $0.localizedCaseInsensitiveCompare(limpo) == .orderedSame }
    }
}

private struct CriarPasta: ViewModifier {
    @Binding var aberto: Bool
    let store: OmuIOSStore
    @State private var nome = ""

    func body(content: Content) -> some View {
        content
            .alert("Nova pasta", isPresented: $aberto) {
                TextField("Nome", text: $nome)
                    .textInputAutocapitalization(.sentences)
                Button("Cancelar", role: .cancel) {}
                Button("Criar", action: criar)
            } message: {
                Text("Um nome curto, como o cliente ou o projeto.")
            }
            .onChange(of: aberto) { if aberto { nome = "" } }
    }

    private func criar() {
        let limpo = nome.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpo.isEmpty else { return }
        if let existente = store.pastas.nomeIgual(a: limpo) {
            store.avisos.erro("Já existe uma pasta chamada “\(existente)”.")
        } else if store.pastas.criar(limpo) != nil {
            store.avisos.mostrar("Pasta “\(limpo)” criada", simbolo: "folder.fill", tom: .sucesso)
        }
    }
}

extension View {
    func criarPasta(_ aberto: Binding<Bool>, store: OmuIOSStore) -> some View {
        modifier(CriarPasta(aberto: aberto, store: store))
    }
}
