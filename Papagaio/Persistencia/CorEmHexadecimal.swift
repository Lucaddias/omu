import AppKit
import SwiftUI

extension Color {
    /// Aceita `#RRGGBB` e `RRGGBB`, com ou sem `#`, em qualquer caixa. Digitar cor em hexadecimal é como
    /// designer troca cor — é o que o Figma, o Sketch e o próprio painel do macOS aceitam.
    init?(hexadecimal: String) {
        var texto = hexadecimal.trimmingCharacters(in: .whitespacesAndNewlines)
        if texto.hasPrefix("#") { texto.removeFirst() }
        guard texto.count == 6, let valor = UInt32(texto, radix: 16) else { return nil }

        self.init(
            red: Double((valor >> 16) & 0xFF) / 255,
            green: Double((valor >> 8) & 0xFF) / 255,
            blue: Double(valor & 0xFF) / 255
        )
    }

    /// A conversão passa por `NSColor` porque uma `Color` do SwiftUI pode ser dinâmica (clara/escura) ou
    /// vir de outro espaço de cor; sem converter para sRGB, os componentes vêm errados ou nem existem.
    var hexadecimal: String? {
        guard let sRGB = NSColor(self).usingColorSpace(.sRGB) else { return nil }
        let r = Int((sRGB.redComponent * 255).rounded())
        let g = Int((sRGB.greenComponent * 255).rounded())
        let b = Int((sRGB.blueComponent * 255).rounded())
        return String(format: "#%02X%02X%02X", r, g, b)
    }
}
