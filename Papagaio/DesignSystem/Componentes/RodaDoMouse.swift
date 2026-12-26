import AppKit
import SwiftUI

extension View {
    /// A roda do mouse sobre a view, em passos. O SwiftUI só entrega esse evento ao que rola.
    func rodaDoMouse(_ aoRolar: @escaping (CGFloat) -> Void) -> some View {
        overlay { RodaDoMouse(aoRolar: aoRolar).accessibilityHidden(true) }
    }
}

private struct RodaDoMouse: NSViewRepresentable {
    let aoRolar: (CGFloat) -> Void

    func makeNSView(context: Context) -> Captura { Captura() }
    func updateNSView(_ captura: Captura, context: Context) { captura.aoRolar = aoRolar }

    final class Captura: NSView {
        var aoRolar: (CGFloat) -> Void = { _ in }

        /// Só existe para a roda: o clique e o ponteiro passam para o que está embaixo.
        override func hitTest(_ ponto: NSPoint) -> NSView? { NSApp.currentEvent?.type == .scrollWheel ? self : nil }

        override func scrollWheel(with evento: NSEvent) {
            // O trackpad manda dezenas de pontos por gesto; a roda, um ou dois passos.
            aoRolar(evento.hasPreciseScrollingDeltas ? evento.scrollingDeltaY / 10 : evento.scrollingDeltaY)
        }
    }
}
