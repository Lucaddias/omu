import Observation
import PapagaioCore
import SwiftUI
import UIKit

/// O que se faz com uma conversa a partir de uma linha: renomear, mover,
/// compartilhar e apagar. A lista e os resultados da busca usam a mesma.
@MainActor
@Observable
final class AcoesDeConversaIOS {
    struct TextoPronto: Identifiable {
        let id: ArquivoID
        let texto: String
    }

    var movendo: CartaoDaConversa?
    var renomeando: CartaoDaConversa?
    var nomeDigitado = ""
    var compartilhando: TextoPronto?

    func renomear(_ cartao: CartaoDaConversa) {
        nomeDigitado = cartao.titulo
        renomeando = cartao
    }

    func apagar(_ cartao: CartaoDaConversa, em store: OmuIOSStore) {
        Task { await store.biblioteca.apagar(cartao.id) }
    }

    /// A lista só tem o cartão: a transcrição é lida na hora de compartilhar.
    func compartilhar(_ cartao: CartaoDaConversa, de store: OmuIOSStore) {
        Task {
            guard let conversa = try? await store.abrirConversa(cartao.id) else {
                store.avisos.erro("Não foi possível abrir “\(cartao.titulo)” para compartilhar. Tente de novo.")
                return
            }
            let pronta = ConversaParaCompartilhar(
                conversa: conversa, titulo: cartao.titulo,
                nomes: NomesDasVozes.nomes(de: cartao.id, em: store.ambiente.defaults)
            )
            let texto = await Task.detached { pronta.texto() }.value
            compartilhando = TextoPronto(id: cartao.id, texto: texto)
        }
    }

}

extension SituacaoDaConversa.Acao {
    /// O botão que resolve, na linha da lista e dentro da conversa.
    @MainActor
    func executar(em id: ArquivoID, store: OmuIOSStore, navegador: NavegadorIOS?) {
        switch self {
        case .transcrever: store.processador.transcrever(id)
        case .resumir: store.processador.resumir(id)
        case .escolherTranscricao, .baixarModelo: navegador?.ajustes = .transcricao
        case .abrirAjustesDoIOS:
            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
            UIApplication.shared.open(url)
        }
    }
}

// MARK: - Na linha

private struct GestosDaConversa: ViewModifier {
    let cartao: CartaoDaConversa
    let store: OmuIOSStore
    let acoes: AcoesDeConversaIOS

    func body(content: Content) -> some View {
        let editavel = store.podeEditar(cartao.id)
        content
            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                if editavel {
                    Button("Apagar", systemImage: "trash", role: .destructive) { acoes.apagar(cartao, em: store) }
                        .tint(OmuIOSTema.deslizarApagar)
                }
            }
            .swipeActions(edge: .leading) {
                if editavel {
                    Button("Mover", systemImage: "folder") { acoes.movendo = cartao }
                        .tint(OmuIOSTema.deslizar)
                }
            }
            .contextMenu {
                if editavel {
                    Button("Renomear…", systemImage: "pencil") { acoes.renomear(cartao) }
                    Button("Mover para pasta…", systemImage: "folder") { acoes.movendo = cartao }
                }
                if cartao.temTranscricao || cartao.temResumo {
                    Button("Compartilhar texto…", systemImage: "square.and.arrow.up") {
                        acoes.compartilhar(cartao, de: store)
                    }
                }
                if editavel {
                    Divider()
                    Button("Apagar", systemImage: "trash", role: .destructive) { acoes.apagar(cartao, em: store) }
                }
            }
    }
}

// MARK: - Na lista

private struct FolhasDasAcoes: ViewModifier {
    @Bindable var acoes: AcoesDeConversaIOS
    let store: OmuIOSStore

    func body(content: Content) -> some View {
        content
            .sheet(item: $acoes.movendo) { SeletorDePastaIOS(store: store, arquivoID: $0.id) }
            .sheet(item: $acoes.compartilhando) { pronto in
                FolhaDeCompartilhar(pronto: pronto)
                    .presentationDetents([.medium, .large])
                    .ignoresSafeArea()
            }
            .alert(
                "Renomear conversa",
                isPresented: Binding(get: { acoes.renomeando != nil }, set: { if !$0 { acoes.renomeando = nil } }),
                presenting: acoes.renomeando
            ) { cartao in
                TextField("Nome da conversa", text: $acoes.nomeDigitado)
                    .textInputAutocapitalization(.sentences)
                Button("Cancelar", role: .cancel) {}
                Button("Salvar") {
                    let nome = acoes.nomeDigitado
                    Task { await store.biblioteca.renomear(cartao.id, para: nome) }
                }
            }
    }
}

extension View {
    /// Deslizar e segurar. Em conversa da equipe, só o que não muda nada.
    func gestosDaConversa(
        _ cartao: CartaoDaConversa, store: OmuIOSStore, acoes: AcoesDeConversaIOS
    ) -> some View {
        modifier(GestosDaConversa(cartao: cartao, store: store, acoes: acoes))
    }

    /// As folhas que esses gestos abrem, uma vez por lista.
    func folhasDasAcoes(_ acoes: AcoesDeConversaIOS, store: OmuIOSStore) -> some View {
        modifier(FolhasDasAcoes(acoes: acoes, store: store))
    }
}

private struct FolhaDeCompartilhar: UIViewControllerRepresentable {
    let pronto: AcoesDeConversaIOS.TextoPronto

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: [pronto.texto], applicationActivities: nil)
    }

    func updateUIViewController(_ controlador: UIActivityViewController, context: Context) {}
}
