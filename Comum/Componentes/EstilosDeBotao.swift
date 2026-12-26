import SwiftUI

/// Ação principal da tela: uma por vez. Com o ponteiro, o botão tem o tamanho do texto.
struct EstiloPrincipalOmu: ButtonStyle {
    var larguraTotal = false
    #if os(macOS)
    private let medida = (altura: OmuTema.alvoDeToque, folga: CGFloat(6), letra: OmuTema.Tipo.apoio)
    #else
    private let medida = (altura: CGFloat(50), folga: OmuTema.Espaco.medio, letra: OmuTema.Tipo.leitura)
    #endif
    @Environment(\.isEnabled) private var habilitado

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(medida.letra.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(OmuTema.textoSobrePrimario)
            .padding(.horizontal, OmuTema.Espaco.pagina)
            .padding(.vertical, medida.folga)
            .frame(maxWidth: larguraTotal && !Plataforma.comTeclado ? .infinity : nil, minHeight: medida.altura)
            .background(OmuTema.preenchimentoPrimario, in: Capsule())
            .contentShape(Capsule())
            .opacity(habilitado ? (configuration.isPressed ? 0.82 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(OmuTema.Movimento.rapido, value: configuration.isPressed)
    }
}

/// Ação ao lado da principal, ou sozinha quando não merece o peso dela.
struct EstiloSecundarioOmu: ButtonStyle {
    var larguraTotal = false
    @Environment(\.isEnabled) private var habilitado

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(OmuTema.Tipo.apoio.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(OmuTema.destaqueEscuro)
            .padding(.horizontal, OmuTema.Espaco.largo)
            .padding(.vertical, Plataforma.comTeclado ? 6 : 10)
            .frame(maxWidth: larguraTotal && !Plataforma.comTeclado ? .infinity : nil, minHeight: OmuTema.alvoDeToque)
            .background(OmuTema.destaqueSuave, in: Capsule())
            .contentShape(Capsule())
            .opacity(habilitado ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(OmuTema.Movimento.rapido, value: configuration.isPressed)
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
