import SwiftUI

/// Obedece aos pedidos de rolagem e segue a fala. É uma view à parte porque lê
/// o que muda com o áudio correndo: a tela inteira não pode ler.
struct RolagemDaConversa: View {
    static let topoDaSecao = "topo-da-secao"

    let modelo: ModeloDoDetalhe
    let rolagem: ScrollViewProxy

    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento
    @Environment(\.accessibilityVoiceOverEnabled) private var comVoiceOver
    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto

    var body: some View {
        Color.clear
            .onChange(of: modelo.rolagem) { _, pedido in if let pedido { rolar(pedido) } }
            .onChange(of: modelo.escuta.falaAtiva) { modelo.seguirAFala(comVoiceOver: comVoiceOver) }
    }

    private func rolar(_ pedido: ModeloDoDetalhe.Rolagem) {
        let animacao = pedido.animada && !reduzirMovimento ? OmuTema.Movimento.padrao : nil
        // Com o tipo exato de cada id: dentro de `AnyHashable`, a pilha
        // preguiçosa não acha a fala.
        func ir(_ alvo: some Hashable, _ altura: CGFloat) {
            withAnimation(animacao) { rolagem.scrollTo(alvo, anchor: UnitPoint(x: 0.5, y: altura)) }
        }
        switch pedido.destino {
        // No terço de cima: sobra tela para o que vem depois. Com texto
        // enorme, as seções presas no alto ocupam esse terço.
        case let .fala(id): ir(id, tamanhoDoTexto.isAccessibilitySize ? 0.44 : 0.28)
        case let .nota(id): ir(id, 0.4)
        case let .resumo(lugar): ir(lugar, 0.3)
        case .topoDaSecao: ir(Self.topoDaSecao, 0)
        }
    }
}
