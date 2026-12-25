import SwiftUI

/// Ação principal da tela: uma por vez.
struct EstiloPrincipalOmu: ButtonStyle {
    var larguraTotal = false
    @Environment(\.isEnabled) private var habilitado

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(OmuIOSTema.textoSobrePrimario)
            .padding(.horizontal, OmuIOSTema.Espaco.pagina)
            .padding(.vertical, OmuIOSTema.Espaco.medio)
            .frame(maxWidth: larguraTotal ? .infinity : nil, minHeight: 50)
            .background(OmuIOSTema.preenchimentoPrimario, in: Capsule())
            .contentShape(Capsule())
            .opacity(habilitado ? (configuration.isPressed ? 0.82 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(OmuIOSTema.Movimento.rapido, value: configuration.isPressed)
    }
}

/// Ação ao lado da principal, ou sozinha quando não merece o peso dela.
struct EstiloSecundarioOmu: ButtonStyle {
    var larguraTotal = false
    @Environment(\.isEnabled) private var habilitado

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(OmuIOSTema.destaqueEscuro)
            .padding(.horizontal, OmuIOSTema.Espaco.largo)
            .padding(.vertical, 10)
            .frame(maxWidth: larguraTotal ? .infinity : nil, minHeight: OmuIOSTema.alvoDeToque)
            .background(OmuIOSTema.destaqueSuave, in: Capsule())
            .contentShape(Capsule())
            .opacity(habilitado ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(OmuIOSTema.Movimento.rapido, value: configuration.isPressed)
    }
}

extension ButtonStyle where Self == EstiloPrincipalOmu {
    static var omuPrincipal: EstiloPrincipalOmu { .init() }
    static func omuPrincipal(larguraTotal: Bool) -> EstiloPrincipalOmu { .init(larguraTotal: larguraTotal) }
}

extension ButtonStyle where Self == EstiloSecundarioOmu {
    static var omuSecundario: EstiloSecundarioOmu { .init() }
    static func omuSecundario(larguraTotal: Bool) -> EstiloSecundarioOmu { .init(larguraTotal: larguraTotal) }
}
