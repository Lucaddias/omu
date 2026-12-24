import SwiftUI

extension EnvironmentValues {
    /// Quanto a barra (com aviso e pílula) cobre do conteúdo, a partir da
    /// margem segura. Quem a mede é a raiz.
    @Entry var alturaDoRodape: CGFloat = 0
}

private struct FolgaDoRodape: ViewModifier {
    @Environment(\.alturaDoRodape) private var altura
    let extra: CGFloat

    func body(content: Content) -> some View {
        content
            .contentMargins(.bottom, altura + extra + OmuIOSTema.Espaco.largo, for: .scrollContent)
            .contentMargins(.bottom, altura + extra, for: .scrollIndicators)
    }
}

extension View {
    /// Obrigatório em toda `List`, `Form` e `ScrollView` dentro das abas. Uma
    /// `safeAreaInset` na raiz não atravessa a `NavigationStack`, e o fim do
    /// conteúdo ficaria preso atrás da barra. `extra` é para quem põe mais
    /// alguma coisa flutuando acima dela, como o player.
    func folgaDoRodape(extra: CGFloat = 0) -> some View {
        modifier(FolgaDoRodape(extra: extra))
    }
}
