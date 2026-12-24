import PapagaioCore
import SwiftUI

struct LixeiraNosAjustes: View {
    let store: OmuIOSStore
    @State private var carregando = true
    @State private var executando = false
    @State private var confirmarEsvaziamento = false

    var body: some View {
        TelaDeAjustes {
            if carregando && store.biblioteca.lixeira.isEmpty {
                ProgressView("Carregando conversas…")
            } else if store.biblioteca.lixeira.isEmpty {
                EstadoVazio(titulo: "Nenhuma conversa apagada",
                            mensagem: "Conversas apagadas ficam aqui por 30 dias antes de sumir para sempre.",
                            simbolo: "trash")
                    .frame(maxWidth: .infinity)
            } else {
                ExplicacaoDeAjustes("As conversas ficam aqui por 30 dias. Restaure uma conversa para devolvê-la à biblioteca.")
                GrupoDeAjustes("Conversas apagadas") {
                    ForEach(store.biblioteca.lixeira) { conversa in
                        ConversaApagadaNosAjustes(
                            conversa: conversa, dias: store.biblioteca.diasRestantes(conversa),
                            restaurar: { executar { await store.biblioteca.restaurar(conversa.id) } },
                            apagar: { executar { await store.biblioteca.apagarDeVez(conversa.id) } }
                        )
                        .disabled(executando)
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !store.biblioteca.lixeira.isEmpty {
                RodapeDosAjustes {
                    Button("Esvaziar lixeira") { confirmarEsvaziamento = true }
                        .buttonStyle(.omuSecundario(larguraTotal: true))
                        .disabled(executando)
                        .confirmationDialog(
                            tituloDaConfirmacao,
                            isPresented: $confirmarEsvaziamento, titleVisibility: .visible
                        ) {
                            Button("Apagar todas para sempre", role: .destructive) {
                                executar { await store.biblioteca.esvaziarLixeira() }
                            }
                            Button("Cancelar", role: .cancel) {}
                        } message: {
                            Text("Os áudios, transcrições, resumos e notas dessas conversas serão apagados do iPhone e do iCloud.")
                        }
                }
            }
        }
        .task {
            await store.biblioteca.carregarLixeira()
            carregando = false
        }
    }

    private var tituloDaConfirmacao: String {
        let conversas = store.biblioteca.lixeira
        if conversas.count == 1, let primeira = conversas.first {
            return "Apagar “\(primeira.titulo)” para sempre?"
        }
        return "Apagar as \(conversas.count) conversas da lixeira?"
    }

    private func executar(_ acao: @escaping @MainActor () async -> Void) {
        guard !executando else { return }
        executando = true
        Task {
            await acao()
            executando = false
        }
    }
}

private struct ConversaApagadaNosAjustes: View {
    let conversa: CartaoDaConversa
    let dias: Int
    let restaurar: () -> Void
    let apagar: () -> Void
    @State private var confirmar = false
    @Environment(\.dynamicTypeSize) private var tamanho

    var body: some View {
        VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.curto) {
            VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.minimo) {
                Text(conversa.titulo).font(.body.weight(.semibold))
                ExplicacaoDeAjustes(DadosDosAjustes.diasRestantes(dias))
            }
            .accessibilityElement(children: .combine)
            let layout = tamanho.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
                : AnyLayout(HStackLayout(spacing: OmuIOSTema.Espaco.medio))
            layout {
                Button("Restaurar", action: restaurar)
                    .buttonStyle(.omuSecundario)
                    .accessibilityLabel("Restaurar \(conversa.titulo)")
                Button("Apagar para sempre") { confirmar = true }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(OmuIOSTema.perigo)
                    .frame(minHeight: OmuIOSTema.alvoDeToque)
                    .confirmationDialog(
                        "Apagar “\(conversa.titulo)” para sempre?", isPresented: $confirmar, titleVisibility: .visible
                    ) {
                        Button("Apagar para sempre", role: .destructive, action: apagar)
                        Button("Cancelar", role: .cancel) {}
                    } message: {
                        Text("O áudio, a transcrição, o resumo e as notas da conversa serão apagados do iPhone e do iCloud.")
                    }
                    .accessibilityLabel("Apagar \(conversa.titulo) para sempre")
            }
        }
        .padding(.vertical, OmuIOSTema.Espaco.medio)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
