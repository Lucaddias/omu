import SwiftUI

/// O hover expõe a ajuda. O popover evita recorte entre contêineres, onde zIndex só ordena irmãos
/// diretos. A abertura inferior mantém o ponteiro sobre o ícone, mas a janela do popover captura cliques na
/// área coberta.
struct BotaoDeAjudaPapagaio: View {
    let texto: String
    var ajuda: String = "Sobre esta tela".localized
    /// Largura da caixa de texto. Frases curtas pedem menos.
    var largura: CGFloat = 300

    @State private var pairando = false

    var body: some View {
        Image(systemName: "info.circle")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(
                pairando ? PapagaioTema.destaqueEscuro : PapagaioTema.textoSecundario
            )
            .frame(width: 22, height: 22)
            .contentShape(Circle())
            .onHover { pairando = $0 }
            .popover(isPresented: $pairando, arrowEdge: .bottom) {
                Text(texto.localized)
                    .font(PapagaioTema.Tipo.apoio)
                    .foregroundStyle(PapagaioTema.texto)
                    .fixedSize(horizontal: false, vertical: true)
                    .multilineTextAlignment(.leading)
                    .frame(width: largura, alignment: .leading)
                    .padding(PapagaioTema.Espaco.largo)
            }
            .accessibilityLabel(ajuda.localized)
            .accessibilityHint(texto.localized)
            .help(texto.localized)
    }
}
