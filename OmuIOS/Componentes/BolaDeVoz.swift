import SwiftUI

/// A bola coral: a mesma na abertura, no botão da barra e no orbe da
/// gravação. A luz é discreta e vem do alto à esquerda; a média sobre o
/// círculo é `OmuIOSTema.gravar`.
struct BolaDeVoz: View {
    let diametro: CGFloat

    static let preenchimento = EllipticalGradient(
        colors: [
            Color(red: 0.880, green: 0.265, blue: 0.175),
            Color(red: 0.803, green: 0.161, blue: 0.097),
        ],
        center: UnitPoint(x: 0.34, y: 0.28),
        startRadiusFraction: 0,
        endRadiusFraction: 0.80
    )

    var body: some View {
        Circle()
            .fill(Self.preenchimento)
            .frame(width: diametro, height: diametro)
    }
}
