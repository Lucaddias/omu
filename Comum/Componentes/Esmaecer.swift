import SwiftUI

/// O conteúdo some antes do que flutua no rodapé e não reaparece embaixo.
/// Alinhe pela base da área segura.
struct Esmaecer: View {
    /// Quanto o texto leva para sumir.
    let queda: CGFloat
    /// Daí até a base.
    let altura: CGFloat

    /// Passa do indicador de início e da folga da barra em ilha.
    private static let alem: CGFloat = 60

    var body: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [OmuTema.fundo.opacity(0), OmuTema.fundo], startPoint: .top, endPoint: .bottom
            )
            .frame(height: queda)
            OmuTema.fundo.frame(height: max(0, altura) + Self.alem)
        }
        .offset(y: Self.alem)
        .allowsHitTesting(false)
    }
}
