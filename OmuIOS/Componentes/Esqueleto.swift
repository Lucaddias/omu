import SwiftUI

/// Linhas-fantasma no lugar do texto que ainda está sendo lido. Um brilho
/// discreto diz que há algo a caminho; com Reduzir Movimento, fica parado.
struct Esqueleto: View {
    var linhas = 3
    @State private var brilhando = false
    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento

    private let larguras: [CGFloat] = [1, 0.94, 0.62, 0.88, 0.97, 0.45]

    var body: some View {
        VStack(alignment: .leading, spacing: OmuIOSTema.Espaco.medio) {
            ForEach(0..<linhas, id: \.self) { indice in
                Capsule()
                    .fill(OmuIOSTema.superficieSuave)
                    .frame(height: 12)
                    .containerRelativeFrame(.horizontal, alignment: .leading) { largura, _ in
                        max(40, (largura - 2 * OmuIOSTema.Espaco.pagina) * larguras[indice % larguras.count])
                    }
            }
        }
        .opacity(brilhando ? 0.45 : 1)
        .onAppear {
            guard !reduzirMovimento else { return }
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) { brilhando = true }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Carregando")
    }
}
