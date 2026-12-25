import PapagaioCore
import SwiftUI

/// Título, quando foi, quanto durou e em que pasta está. Sai do cartão da
/// lista: aparece na hora, antes de a conversa ser lida.
struct CabecalhoDaConversa: View {
    let modelo: ModeloDoDetalhe

    @State private var renomeando = false
    @State private var movendo = false

    private var pasta: String? { modelo.podeEditar ? modelo.store.pastas.pasta(de: modelo.id) : nil }

    var body: some View {
        VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.minimo) {
            titulo
            metadados
            if let ausencia { Label(ausencia, systemImage: "speaker.slash").estiloDeMetadado().padding(.top, 2) }
        }
        .padding(.horizontal, OmuIOSTema.Espaco.pagina)
        .padding(.top, OmuIOSTema.Espaco.curto)
        .padding(.bottom, OmuIOSTema.Espaco.medio)
        .larguraDeLeitura()
        .renomearConversa(modelo, aberto: $renomeando)
        .sheet(isPresented: $movendo) { SeletorDePastaIOS(store: modelo.store, arquivoID: modelo.id) }
    }

    @ViewBuilder
    private var titulo: some View {
        let texto = Text(modelo.titulo)
            .font(.title2.bold())
            .foregroundStyle(OmuIOSTema.texto)
            .multilineTextAlignment(.leading)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
        if modelo.podeEditar {
            Button { renomeando = true } label: { texto }
                .buttonStyle(.plain)
                .accessibilityAddTraits(.isHeader)
                .accessibilityHint("Renomeia a conversa")
        } else {
            texto.accessibilityAddTraits(.isHeader)
        }
    }

    /// Lado a lado quando cabe inteiro; senão, a pasta desce.
    @ViewBuilder
    private var metadados: some View {
        if let pasta {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: OmuIOSTema.Espaco.medio) {
                    dataEDuracao.lineLimit(1)
                    botaoDaPasta(pasta)
                }
                VStack(alignment: .leading, spacing: 2) {
                    dataEDuracao
                    botaoDaPasta(pasta)
                }
            }
        } else {
            dataEDuracao
        }
    }

    @ViewBuilder
    private var dataEDuracao: some View {
        if let quando {
            Text(quando.visto).estiloDeMetadado().accessibilityLabel(quando.falado)
        }
    }

    private func botaoDaPasta(_ pasta: String) -> some View {
        Button { movendo = true } label: {
            HStack(spacing: 5) {
                Image(systemName: "folder").imageScale(.small)
                Text(pasta).lineLimit(1)
            }
            .font(.subheadline.weight(.medium))
            .foregroundStyle(OmuIOSTema.destaqueEscuro)
            // O alvo passa de 44 pt sem afastar a linha das vizinhas.
            .padding(.vertical, OmuIOSTema.Espaco.medio)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.vertical, -OmuIOSTema.Espaco.medio)
        .accessibilityLabel("Pasta \(pasta)")
        .accessibilityHint("Move a conversa para outra pasta")
    }

    private var quando: (visto: String, falado: String)? {
        guard let data = modelo.cartao?.criadoEm ?? modelo.conversa?.criadoEm else { return nil }
        let duracao = modelo.cartao?.duracao ?? modelo.conversa?.duracao ?? 0
        let dia = FormatadorDeTempoIOS.dataComHora(data)
        guard duracao > 0 else { return (dia, dia) }
        return (
            "\(dia) · \(FormatadorDeTempoIOS.duracao(duracao))",
            "\(dia), \(FormatadorDeTempoIOS.falado(duracao))"
        )
    }

    /// Sem áudio aqui e sem nada a fazer: basta dizer. Quando dá para baixar,
    /// quem fala é o player.
    private var ausencia: String? {
        switch modelo.escuta.audio {
        case .procurando, .baixando, .pronto, .foraDaqui(podeBaixar: true): nil
        case .foraDaqui(podeBaixar: false): "O áudio desta conversa não está neste aparelho"
        case .comQuemGravou: "O áudio fica com quem gravou"
        case .semAudio: "Esta conversa veio sem áudio"
        case .ilegivel: "O áudio desta conversa não abre"
        }
    }
}

private extension View {
    func estiloDeMetadado() -> some View {
        font(.subheadline)
            .foregroundStyle(OmuIOSTema.textoSecundario)
            .fixedSize(horizontal: false, vertical: true)
    }
}

extension View {
    /// O mesmo alerta para quem toca no título e para quem vem do menu.
    func renomearConversa(_ modelo: ModeloDoDetalhe, aberto: Binding<Bool>) -> some View {
        modifier(RenomearConversa(modelo: modelo, aberto: aberto))
    }
}

private struct RenomearConversa: ViewModifier {
    let modelo: ModeloDoDetalhe
    @Binding var aberto: Bool
    @State private var nome = ""

    func body(content: Content) -> some View {
        content
            .alert("Renomear conversa", isPresented: $aberto) {
                TextField("Nome da conversa", text: $nome)
                    .textInputAutocapitalization(.sentences)
                Button("Cancelar", role: .cancel) {}
                Button("Salvar") {
                    let novo = nome
                    Task { await modelo.store.biblioteca.renomear(modelo.id, para: novo) }
                }
                .disabled(nome.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .onChange(of: aberto) { _, abriu in if abriu { nome = modelo.titulo } }
    }
}
