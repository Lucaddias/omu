import SwiftUI

/// As pastas como filtro, logo abaixo da busca. Começa na margem do texto e
/// sangra até a borda da tela: a última pílula cortada diz que há mais.
struct AtalhosDePastasIOS: View {
    let nomes: [String]
    @Binding var escolhida: String?

    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto
    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento

    var body: some View {
        if tamanhoDoTexto.isAccessibilitySize {
            menu
        } else {
            pilulas
        }
    }

    private var pilulas: some View {
        ScrollViewReader { rolagem in
            ScrollView(.horizontal) {
                HStack(spacing: OmuIOSTema.Espaco.curto) {
                    pilula("Todas", valor: nil)
                    ForEach(nomes, id: \.self) { pilula($0, valor: $0) }
                }
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
            // O respiro conta a partir da pílula, não da área de toque.
            .padding(.vertical, -5)
            .onChange(of: escolhida) { _, nova in
                withAnimation(reduzirMovimento ? nil : OmuIOSTema.Movimento.padrao) {
                    rolagem.scrollTo(nova ?? "", anchor: .center)
                }
            }
        }
        .sensoryFeedback(.selection, trigger: escolhida)
    }

    private func pilula(_ titulo: String, valor: String?) -> some View {
        let ligada = escolhida == valor
        return Button {
            escolhida = ligada ? nil : valor
        } label: {
            Text(titulo)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ligada ? OmuIOSTema.textoSobrePrimario : OmuIOSTema.texto)
                .padding(.horizontal, 14)
                .frame(minHeight: 34)
                .background(ligada ? OmuIOSTema.preenchimentoPrimario : OmuIOSTema.superficie, in: Capsule())
                // A pílula é baixa; o alvo não.
                .frame(minHeight: OmuIOSTema.alvoDeToque)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .animation(OmuIOSTema.Movimento.rapido, value: ligada)
        .accessibilityAddTraits(ligada ? .isSelected : [])
        .accessibilityHint(valor == nil ? "" : "Mostra só as conversas desta pasta")
        .id(valor ?? "")
    }

    /// Com texto enorme só caberia uma pílula e meia.
    private var menu: some View {
        Menu {
            Picker("Pasta", selection: $escolhida) {
                Text("Todas").tag(String?.none)
                ForEach(nomes, id: \.self) { Text($0).tag(Optional($0)) }
            }
        } label: {
            HStack(spacing: OmuIOSTema.Espaco.curto) {
                Image(systemName: "folder")
                Text(escolhida ?? "Todas")
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .font(.headline)
            .foregroundStyle(OmuIOSTema.destaqueEscuro)
            .frame(maxWidth: .infinity, minHeight: OmuIOSTema.alvoDeToque, alignment: .leading)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Pasta")
        .accessibilityValue(escolhida ?? "Todas")
    }
}
