import SwiftUI

/// O papagaio do ícone, em vetor e em peças que se mexem sozinhas. Com
/// `abertura = 1`, `bico = 0` e `piscada = 0`, é o desenho do ícone.
struct PapagaioMarca: View, Animatable {
    /// Cores das peças. `olho` é a mancha do rosto e também as penas claras,
    /// que no ícone têm o mesmo tom.
    struct Cores: Hashable, Sendable {
        var corpo: Color
        var olho: Color
        var pupila: Color
        var bico: Color

        /// Papagaio claro, para usar dentro da bola coral.
        static let sobreCoral = Cores(
            corpo: Color(red: 1.000, green: 0.957, blue: 0.937),
            olho: Color(red: 0.980, green: 0.660, blue: 0.580),
            pupila: Color(red: 0.160, green: 0.080, blue: 0.070),
            bico: Color(red: 0.160, green: 0.080, blue: 0.070)
        )

        /// Coral, como no ícone, sobre o fundo do app. No escuro o bico
        /// clareia: preto sobre quase preto sumiria.
        static let original = Cores(
            corpo: Color(red: 0.992, green: 0.345, blue: 0.243),
            olho: Color(red: 0.996, green: 0.906, blue: 0.886),
            pupila: Color(red: 0.100, green: 0.100, blue: 0.100),
            bico: Color(CorPorEsquema(
                claro: .init(red: 0.100, green: 0.100, blue: 0.100),
                escuro: .init(red: 0.480, green: 0.420, blue: 0.390)
            ))
        )
    }

    /// 0 recolhe as penas junto ao corpo, 1 é a pose do ícone. Uma mola pode
    /// passar de 1, e aí elas abrem um pouco além.
    var abertura: Double = 1
    /// 0 fechado, 1 aberto, falando.
    var bico: Double = 0
    /// 0 olho aberto, 1 fechado.
    var piscada: Double = 0
    var cores: Cores = .sobreCoral

    /// Largura sobre altura do papagaio na pose do ícone.
    static let proporcao: CGFloat = 552.0 / 691.0

    nonisolated var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { AnimatablePair(abertura, AnimatablePair(bico, piscada)) }
        set {
            abertura = newValue.first
            bico = newValue.second.first
            piscada = newValue.second.second
        }
    }

    var body: some View {
        // A ordem é a do ícone: as claras cortam o corpo e a pena média, e a
        // cauda passa por cima das duas.
        ZStack {
            parteDoBico(.mandibula, giro: 21, ancora: UnitPoint(x: 0.8107, y: 0.2019))
            parteDoBico(.maxila, giro: -8, ancora: UnitPoint(x: 0.9266, y: 0.0919))
            pena(.media)
            PecaDoPapagaio.corpo.fill(cores.corpo)
            pena(.claraCurta)
            pena(.clara)
            pena(.cauda)
            pena(.asa)
            PecaDoPapagaio.mancha.fill(cores.olho)
            PupilaDoPapagaio(piscada: piscada).fill(cores.pupila)
        }
        // Uma camada só: num fade, as raízes escondidas das penas não aparecem.
        .compositingGroup()
        .aspectRatio(Self.proporcao, contentMode: .fit)
        .accessibilityHidden(true)
    }

    private func pena(_ pena: PenaDoPapagaio) -> some View {
        let recolhida = 1 - abertura
        return pena.peca
            .fill(pena.clara ? cores.olho : cores.corpo)
            .scaleEffect(max(0, 1 - pena.encolhe * recolhida), anchor: pena.ancora)
            .rotationEffect(pena.giro * recolhida, anchor: pena.ancora)
    }

    private func parteDoBico(_ peca: PecaDoPapagaio, giro: Double, ancora: UnitPoint) -> some View {
        peca
            .fill(cores.bico)
            .rotationEffect(.degrees(giro * max(0, bico)), anchor: ancora)
    }
}

/// A bola coral da abertura com o papagaio dentro. É a mesma arte da imagem de
/// lançamento (`BolaDeAbertura`), e `ImagemDeLancamentoTests` cobra isso.
struct BolaDoPapagaio: View {
    var diametro: CGFloat
    var abertura: Double = 1
    var bico: Double = 0
    var piscada: Double = 0

    var body: some View {
        BolaDeVoz(diametro: diametro)
            .overlay {
                PapagaioMarca(abertura: abertura, bico: bico, piscada: piscada)
                    .frame(height: diametro * 0.72)
                    .offset(x: diametro * 0.017, y: diametro * 0.010)
            }
            .accessibilityHidden(true)
    }
}

// MARK: - Peças

/// Uma peça do papagaio: contorno fechado de curvas de Bézier no quadro
/// unitário do papagaio, de (0, 0) no alto à esquerda a (1, 1) embaixo à
/// direita. Todas usam o mesmo quadro: basta empilhá-las no mesmo tamanho.
struct PecaDoPapagaio: Shape {
    /// Dois pontos de controle e o fim; começa onde a anterior terminou.
    fileprivate struct Curva: Sendable {
        let c1, c2, fim: UnitPoint

        init(_ c1x: CGFloat, _ c1y: CGFloat, _ c2x: CGFloat, _ c2y: CGFloat, _ x: CGFloat, _ y: CGFloat) {
            c1 = UnitPoint(x: c1x, y: c1y)
            c2 = UnitPoint(x: c2x, y: c2y)
            fim = UnitPoint(x: x, y: y)
        }
    }

    fileprivate let curvas: [Curva]

    func path(in quadro: CGRect) -> Path {
        Path { caminho in
            guard let ultima = curvas.last else { return }
            caminho.move(to: quadro.ponto(ultima.fim))
            for curva in curvas {
                caminho.addCurve(
                    to: quadro.ponto(curva.fim),
                    control1: quadro.ponto(curva.c1),
                    control2: quadro.ponto(curva.c2)
                )
            }
            caminho.closeSubpath()
        }
    }
}

extension PecaDoPapagaio {
    /// Topete, coroa, peito e ventre. As costas seguem por baixo da asa e a
    /// borda do rosto, por baixo da mancha.
    static let corpo = PecaDoPapagaio(curvas: [
        Curva(0.5945, -0.0103, 0.8848, -0.0488, 0.9350, 0.0783),
        Curva(0.8461, 0.0632, 0.7579, 0.1432, 0.7500, 0.2155),
        Curva(0.9465, 0.3080, 0.6907, 0.6262, 0.4483, 0.6693),
        Curva(0.4325, 0.6721, 0.4202, 0.6588, 0.4121, 0.6476),
        Curva(0.3703, 0.5897, 0.3969, 0.5292, 0.3940, 0.4624),
        Curva(0.3843, 0.2391, 0.5041, 0.1504, 0.5297, 0.1226),
        Curva(0.5141, 0.1223, 0.4984, 0.1221, 0.4828, 0.1219),
    ])

    /// Mancha clara em volta do olho; a borda direita é a curva em S do bico.
    static let mancha = PecaDoPapagaio(curvas: [
        Curva(0.8110, -0.0030, 0.6918, 0.0679, 0.6820, 0.1274),
        Curva(0.6713, 0.1925, 0.7465, 0.2177, 0.7588, 0.2188),
        Curva(0.7669, 0.2195, 0.8277, 0.2172, 0.8650, 0.1464),
        Curva(0.8749, 0.1277, 0.8929, 0.0866, 0.9353, 0.0779),
    ])

    /// Parte de cima do bico, com o gancho.
    static let maxila = PecaDoPapagaio(curvas: [
        Curva(1.0202, 0.1249, 1.0254, 0.2344, 0.9279, 0.2832),
        Curva(0.9307, 0.2303, 0.9135, 0.2070, 0.8966, 0.2215),
        Curva(0.8759, 0.2098, 0.8433, 0.2019, 0.8034, 0.1932),
        Curva(0.8252, 0.1614, 0.8687, 0.0760, 0.9348, 0.0780),
    ])

    /// Parte de baixo. Fechada, a borda de cima fica escondida na maxila.
    static let mandibula = PecaDoPapagaio(curvas: [
        Curva(0.9012, 0.2176, 0.8988, 0.2196, 0.8966, 0.2215),
        Curva(0.8685, 0.2454, 0.8234, 0.2569, 0.7761, 0.2460),
        Curva(0.7364, 0.2352, 0.7310, 0.1845, 0.7962, 0.1823),
        Curva(0.8397, 0.1874, 0.8777, 0.2004, 0.9034, 0.2157),
    ])
}

/// Uma pena: o contorno, de onde ela nasce e como se recolhe. A raiz fica por
/// baixo do corpo, então ela gira sem abrir buraco.
struct PenaDoPapagaio: Sendable {
    let peca: PecaDoPapagaio
    let ancora: UnitPoint
    /// Quanto gira e quanto encolhe, em torno da âncora, até ficar recolhida.
    let giro: Angle
    let encolhe: Double
    var clara = false

    /// A de cima, que nasce no ombro.
    static let asa = PenaDoPapagaio(
        peca: PecaDoPapagaio(curvas: [
            .init(0.2639, 0.2879, 0.1415, 0.4579, 0.1139, 0.5054),
            .init(0.1748, 0.5017, 0.3646, 0.4641, 0.5526, 0.3217),
            .init(0.6162, 0.2734, 0.5767, 0.1947, 0.4945, 0.2191),
        ]),
        ancora: UnitPoint(x: 0.5208, y: 0.2771),
        giro: .degrees(-23),
        encolhe: 0
    )

    /// A do meio, de ponta reta.
    static let media = PenaDoPapagaio(
        peca: PecaDoPapagaio(curvas: [
            .init(0.3951, 0.4687, 0.2093, 0.5549, 0.0710, 0.5763),
            .init(0.0440, 0.6204, 0.0032, 0.7099, 0.0071, 0.7232),
            .init(0.0881, 0.7103, 0.2007, 0.6337, 0.2605, 0.5812),
            .init(0.3352, 0.5156, 0.4284, 0.4951, 0.5245, 0.4508),
            .init(0.5598, 0.4345, 0.5221, 0.3742, 0.4923, 0.3964),
        ]),
        ancora: UnitPoint(x: 0.5063, y: 0.4219),
        giro: .degrees(-14),
        encolhe: 0.26
    )

    /// A cauda, longa, entre as duas claras.
    static let cauda = PenaDoPapagaio(
        peca: PecaDoPapagaio(curvas: [
            .init(0.3621, 0.5696, 0.1733, 0.6929, 0.1435, 0.7156),
            .init(0.0982, 0.7503, 0.0121, 0.8642, 0.0025, 0.8973),
            .init(-0.0011, 0.9099, 0.0022, 0.9126, 0.0181, 0.9097),
            .init(0.0641, 0.9012, 0.2687, 0.8064, 0.5666, 0.4555),
            .init(0.6275, 0.3838, 0.5690, 0.2389, 0.5205, 0.3164),
        ]),
        ancora: UnitPoint(x: 0.5534, y: 0.3813),
        giro: .degrees(-6),
        encolhe: 0.03
    )

    /// A clara curta, entre a do meio e a cauda.
    static let claraCurta = PenaDoPapagaio(
        peca: PecaDoPapagaio(curvas: [
            .init(0.3431, 0.5388, 0.2271, 0.5700, 0.1078, 0.7605),
            .init(0.2147, 0.7258, 0.4321, 0.5492, 0.5136, 0.4045),
            .init(0.5335, 0.3690, 0.4142, 0.2956, 0.3995, 0.3459),
        ]),
        ancora: UnitPoint(x: 0.4846, y: 0.3755),
        giro: .degrees(-9),
        encolhe: 0.20,
        clara: true
    )

    /// A clara longa, embaixo de todas.
    static let clara = PenaDoPapagaio(
        peca: PecaDoPapagaio(curvas: [
            .init(0.4384, 0.8497, 0.0959, 1.0078, 0.0466, 0.9991),
            .init(0.1009, 0.8621, 0.4231, 0.6166, 0.4542, 0.5091),
            .init(0.4743, 0.4392, 0.5597, 0.3786, 0.5417, 0.4488),
        ]),
        ancora: UnitPoint(x: 0.5245, y: 0.4624),
        giro: .degrees(-1.5),
        encolhe: 0.24,
        clara: true
    )
}

/// A pupila. Ao piscar, a pálpebra de baixo sobe, como nas aves, e o olho
/// fechado vira um arco.
struct PupilaDoPapagaio: Shape {
    var piscada: Double = 0

    var animatableData: Double {
        get { piscada }
        set { piscada = newValue }
    }

    func path(in quadro: CGRect) -> Path {
        let fechado = min(1, max(0, piscada))
        let centro = quadro.ponto(UnitPoint(x: 0.8259, y: 0.1041))
        let raio = quadro.width * 0.0341
        let lado = raio * (1 + 0.22 * fechado)
        let canto = centro.y + raio * 0.30 * fechado
        let alto = centro.y - raio * (1 - 0.38 * fechado)
        let baixo = centro.y + raio * (1 - 1.22 * fechado)
        // Alça que faz de quatro cúbicas um círculo.
        let alca = 0.5523

        return Path { caminho in
            caminho.move(to: CGPoint(x: centro.x - lado, y: canto))
            for (extremo, sentido) in [(alto, 1.0), (baixo, -1.0)] {
                let subida = canto + (extremo - canto) * alca
                caminho.addCurve(
                    to: CGPoint(x: centro.x, y: extremo),
                    control1: CGPoint(x: centro.x - lado * sentido, y: subida),
                    control2: CGPoint(x: centro.x - lado * alca * sentido, y: extremo)
                )
                caminho.addCurve(
                    to: CGPoint(x: centro.x + lado * sentido, y: canto),
                    control1: CGPoint(x: centro.x + lado * alca * sentido, y: extremo),
                    control2: CGPoint(x: centro.x + lado * sentido, y: subida)
                )
            }
            caminho.closeSubpath()
        }
    }
}

// MARK: - Apoio

private extension CGRect {
    func ponto(_ p: UnitPoint) -> CGPoint {
        CGPoint(x: minX + p.x * width, y: minY + p.y * height)
    }
}

/// Cor que acompanha o modo claro e escuro.
private struct CorPorEsquema: ShapeStyle, Hashable {
    let claro: Color.Resolved
    let escuro: Color.Resolved

    func resolve(in ambiente: EnvironmentValues) -> Color.Resolved {
        ambiente.colorScheme == .dark ? escuro : claro
    }
}

// MARK: - Prévias

private struct MostruarioDoPapagaio: View {
    private let poses: [(abertura: Double, bico: Double, piscada: Double)] = [
        (0, 0, 1), (0.35, 0, 0), (0.7, 0.4, 0.5), (1, 0, 0), (1, 1, 1), (1.15, 0.6, 0),
    ]

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], spacing: 24) {
                ForEach(poses.indices, id: \.self) { i in
                    PapagaioMarca(
                        abertura: poses[i].abertura, bico: poses[i].bico,
                        piscada: poses[i].piscada, cores: .original
                    )
                }
                ForEach(poses.indices, id: \.self) { i in
                    BolaDoPapagaio(
                        diametro: 96, abertura: poses[i].abertura,
                        bico: poses[i].bico, piscada: poses[i].piscada
                    )
                }
            }
            HStack(spacing: 20) {
                ForEach([168, 60, 28] as [CGFloat], id: \.self) { BolaDoPapagaio(diametro: $0) }
            }
        }
        .padding(20)
        .background(OmuIOSTema.fundo)
    }
}

#Preview("Claro") { MostruarioDoPapagaio() }
#Preview("Escuro") { MostruarioDoPapagaio().preferredColorScheme(.dark) }

#Preview("Em movimento") {
    @Previewable @State var aberto = false
    BolaDoPapagaio(diametro: 168, abertura: aberto ? 1 : 0, bico: aberto ? 0 : 1, piscada: aberto ? 0 : 1)
        .onTapGesture { withAnimation(.spring(duration: 0.6, bounce: 0.45)) { aberto.toggle() } }
}
