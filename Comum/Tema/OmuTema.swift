import SwiftUI

private typealias RGB = (Double, Double, Double)

/// Cor que acompanha o modo claro e escuro. `forte` é a variante para quem liga Aumentar Contraste.
private func corAdaptativa(
    claro: RGB,
    escuro: RGB,
    forte: (claro: RGB, escuro: RGB)? = nil
) -> Color {
    func escolher(noEscuro: Bool, comContraste: Bool) -> RGB {
        let par = comContraste ? forte ?? (claro, escuro) : (claro, escuro)
        return noEscuro ? par.1 : par.0
    }
    #if os(macOS)
    return Color(nsColor: NSColor(name: nil) { aparencia in
        let nome = aparencia.bestMatch(from: [
            .aqua, .darkAqua, .accessibilityHighContrastAqua, .accessibilityHighContrastDarkAqua,
        ])
        let (r, g, b) = escolher(
            noEscuro: nome == .darkAqua || nome == .accessibilityHighContrastDarkAqua,
            comContraste: nome == .accessibilityHighContrastAqua || nome == .accessibilityHighContrastDarkAqua
        )
        return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
    })
    #elseif os(watchOS)
    return Color(red: escuro.0, green: escuro.1, blue: escuro.2)
    #else
    return Color(uiColor: UIColor { traits in
        let (r, g, b) = escolher(
            noEscuro: traits.userInterfaceStyle == .dark,
            comContraste: traits.accessibilityContrast == .high
        )
        return UIColor(red: r, green: g, blue: b, alpha: 1)
    })
    #endif
}

/// Tokens visuais do Ōmu, no iPhone e no Mac. Número novo entra aqui, não na
/// view.
enum OmuTema {
    // MARK: - Cores

    static let fundo = corAdaptativa(
        claro: (0.980, 0.976, 0.969),
        escuro: (0.086, 0.080, 0.075)
    )
    static let superficie = corAdaptativa(
        claro: (1.000, 1.000, 1.000),
        escuro: (0.137, 0.129, 0.122)
    )
    static let superficieSuave = corAdaptativa(
        claro: (0.949, 0.945, 0.937),
        escuro: (0.196, 0.184, 0.176)
    )
    /// A aba escolhida, por cima de `superficieSuave`.
    static let escolhida = corAdaptativa(
        claro: (1.000, 1.000, 1.000),
        escuro: (0.318, 0.302, 0.290)
    )
    static let texto = corAdaptativa(
        claro: (0.125, 0.118, 0.114),
        escuro: (0.960, 0.953, 0.945)
    )
    static let textoSecundario = corAdaptativa(
        claro: (0.385, 0.331, 0.306),
        escuro: (0.706, 0.671, 0.647),
        forte: (claro: (0.255, 0.216, 0.200), escuro: (0.878, 0.855, 0.835))
    )
    static let borda = corAdaptativa(
        claro: (0.910, 0.796, 0.761),
        escuro: (0.286, 0.247, 0.227),
        forte: (claro: (0.600, 0.420, 0.360), escuro: (0.620, 0.540, 0.500))
    )

    static let destaque = corAdaptativa(
        claro: (1.000, 0.537, 0.392),
        escuro: (1.000, 0.576, 0.435)
    )
    static let destaqueEscuro = corAdaptativa(
        claro: (0.663, 0.278, 0.161),
        escuro: (1.000, 0.678, 0.549)
    )
    static let destaqueSuave = corAdaptativa(
        claro: (0.992, 0.882, 0.847),
        escuro: (0.247, 0.169, 0.137),
        forte: (claro: (1.000, 0.930, 0.905), escuro: (0.180, 0.120, 0.098))
    )

    /// O coral vivo do ícone. Só para gravar: a bola da abertura, o botão da
    /// barra e o orbe são o mesmo objeto. Branco por cima passa de 4,5:1.
    static let gravar = corAdaptativa(
        claro: (0.855, 0.230, 0.150),
        escuro: (0.855, 0.230, 0.150)
    )

    static let sucesso = corAdaptativa(
        claro: (0.191, 0.449, 0.304),
        escuro: (0.400, 0.749, 0.545)
    )
    static let aviso = corAdaptativa(
        claro: (0.579, 0.344, 0.062),
        escuro: (0.925, 0.667, 0.286)
    )
    /// Erro e apagar. Nunca para gravar.
    static let perigo = corAdaptativa(
        claro: (0.730, 0.176, 0.176),
        escuro: (0.910, 0.462, 0.447)
    )
    static let preenchimentoPrimario = corAdaptativa(
        claro: (0.663, 0.278, 0.161),
        escuro: (1.000, 0.576, 0.435)
    )
    static let textoSobrePrimario = corAdaptativa(
        claro: (1.000, 1.000, 1.000),
        escuro: (0.086, 0.080, 0.075)
    )

    /// Fundo das ações de deslizar, sempre com ícone branco por cima.
    static let deslizar = Color(red: 0.663, green: 0.278, blue: 0.161)
    static let deslizarApagar = Color(red: 0.730, green: 0.176, blue: 0.176)

    /// Uma cor por voz na transcrição, na ordem em que aparecem. Todas
    /// passam de 4,5:1 como texto sobre `fundo` e `superficie`.
    static let vozes: [Color] = [
        corAdaptativa(claro: (0.663, 0.278, 0.161), escuro: (1.000, 0.678, 0.549)),
        corAdaptativa(claro: (0.129, 0.361, 0.643), escuro: (0.545, 0.729, 1.000)),
        corAdaptativa(claro: (0.145, 0.431, 0.294), escuro: (0.478, 0.812, 0.616)),
        corAdaptativa(claro: (0.435, 0.267, 0.643), escuro: (0.776, 0.643, 1.000)),
        corAdaptativa(claro: (0.498, 0.353, 0.000), escuro: (0.945, 0.784, 0.278)),
        corAdaptativa(claro: (0.000, 0.400, 0.450), escuro: (0.435, 0.820, 0.875)),
    ]

    // MARK: - Espaçamento, raios e larguras

    enum Espaco {
        static let minimo: CGFloat = 4
        static let curto: CGFloat = 8
        static let medio: CGFloat = 12
        static let largo: CGFloat = 16
        static let pagina: CGFloat = 20
        static let secao: CGFloat = 24
        static let amplo: CGFloat = 32
    }

    enum Raio {
        static let controle: CGFloat = 12
        /// O mesmo das seções das listas do sistema.
        static let cartao: CGFloat = 24
    }

    enum Largura {
        /// Linha de texto confortável no iPad e em paisagem.
        static let leitura: CGFloat = 680
        static let barra: CGFloat = 560
    }

    /// Com o dedo, 44 pt; com o ponteiro, bem menos.
    #if os(macOS)
    static let alvoDeToque: CGFloat = 32
    #else
    static let alvoDeToque: CGFloat = 44
    #endif

    // MARK: - Letra

    /// No iPhone, os estilos do sistema. No Mac eles são pequenos demais para
    /// ler uma conversa inteira: a escala é própria, e acompanha o tamanho de
    /// texto que a pessoa escolheu.
    enum Tipo {
        #if os(macOS)
        static var titulo: Font { mac(24, .bold) }
        static var secao: Font { mac(17, .semibold) }
        static var destaque: Font { mac(14, .semibold) }
        static var leitura: Font { mac(15) }
        static var apoio: Font { mac(13) }
        static var nota: Font { mac(12) }
        static var selo: Font { mac(11) }
        static var relogio: Font { mac(12, desenho: .rounded) }
        static var relogioMiudo: Font { mac(10.5, desenho: .rounded) }
        static var relogioGrande: Font { mac(17, .bold, desenho: .rounded) }

        private static func mac(
            _ tamanho: CGFloat, _ peso: Font.Weight = .regular, desenho: Font.Design = .default
        ) -> Font {
            let escala = NSFont.preferredFont(forTextStyle: .body).pointSize / 13
            return .system(size: tamanho * escala, weight: peso, design: desenho)
        }
        #else
        static let titulo = Font.title2.bold()
        static let secao = Font.title3.weight(.semibold)
        static let destaque = Font.headline
        static let leitura = Font.body
        static let apoio = Font.subheadline
        static let nota = Font.footnote
        static let selo = Font.caption
        static let relogio = Font.system(.footnote, design: .rounded)
        static let relogioMiudo = Font.system(.caption2, design: .rounded)
        static let relogioGrande = Font.system(.title3, design: .rounded, weight: .bold)
        #endif
    }

    // MARK: - Movimento

    enum Movimento {
        /// Resposta a um toque: seleção, troca de ícone.
        static let rapido = Animation.snappy(duration: 0.22)
        /// Algo que entra, sai ou muda de lugar.
        static let padrao = Animation.spring(response: 0.38, dampingFraction: 0.84)
        /// A bola de voz pousando ou crescendo.
        static let bola = Animation.spring(response: 0.56, dampingFraction: 0.72)
    }
}
