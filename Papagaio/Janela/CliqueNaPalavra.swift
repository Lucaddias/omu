import SwiftUI

extension View {
    /// O texto se seleciona com o ponteiro, e um clique diz em que letra foi, contando do começo. Arrastar para
    /// selecionar não conta como clique.
    func aoClicarNaLetra(_ acao: @escaping (Int) -> Void) -> some View { modifier(CliqueNaLetra(acao: acao)) }
}

private struct CliqueNaLetra: ViewModifier {
    let acao: (Int) -> Void
    @State private var desenho = Desenho()

    /// Fora do estado observado: saber onde estão as letras não pode redesenhar o texto.
    @MainActor
    private final class Desenho { var texto: Text.Layout? }

    func body(content: Content) -> some View {
        content
            .textSelection(.enabled)
            .onPreferenceChange(Text.LayoutKey.self) { [desenho] textos in
                MainActor.assumeIsolated { desenho.texto = textos.first?.layout }
            }
            .simultaneousGesture(SpatialTapGesture().onEnded { toque in
                if let letra = desenho.texto?.letra(em: toque.location) { acao(letra) }
            })
    }
}

private extension Text.Layout {
    func letra(em ponto: CGPoint) -> Int? {
        guard let primeira = first?.first?.characterIndices.first else { return nil }
        // Entre duas linhas, ou depois do fim de uma, vale a mais perto.
        let linha = self.min { $0.distancia(ate: ponto.y) < $1.distancia(ate: ponto.y) }
        let pedacos = linha.map { $0.flatMap { corrida in corrida.map { $0 } } } ?? []
        let perto = pedacos.min { $0.distancia(ate: ponto.x) < $1.distancia(ate: ponto.x) }
        return perto?.characterIndices.first.map { primeira.distance(to: $0) }
    }
}

private extension Text.Layout.Line {
    func distancia(ate y: CGFloat) -> CGFloat {
        let area = typographicBounds.rect
        return Swift.max(0, area.minY - y, y - area.maxY)
    }
}

private extension Text.Layout.RunSlice {
    func distancia(ate x: CGFloat) -> CGFloat {
        let area = typographicBounds.rect
        return Swift.max(0, area.minX - x, x - area.maxX)
    }
}
