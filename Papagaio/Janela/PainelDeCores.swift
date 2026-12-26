import AppKit
import SwiftUI

/// O painel de cores do sistema, para quando a cor da pasta não está na lista.
@MainActor
final class PainelDeCores: NSObject {
    static let compartilhado = PainelDeCores()
    private var aoMudar: (Color) -> Void = { _ in }

    func abrir(com cor: Color, aoMudar: @escaping (Color) -> Void) {
        let painel = NSColorPanel.shared
        // Solto primeiro: trocar a cor avisaria a pasta anterior.
        painel.setTarget(nil)
        painel.showsAlpha = false
        painel.color = NSColor(cor)
        self.aoMudar = aoMudar
        painel.setTarget(self)
        painel.setAction(#selector(mudou))
        painel.orderFront(nil)
    }

    @objc private func mudou(_ painel: NSColorPanel) { aoMudar(Color(nsColor: painel.color)) }
}
