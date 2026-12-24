import SwiftUI

/// Medidas da barra conforme o espaço. O botão ocupa a altura toda (parte
/// plana mais bump), como se fosse ele que empurrasse a barra para cima.
struct MedidasDaBarra: Equatable {
    /// Parte plana, onde ficam as abas.
    var altura: CGFloat
    /// Quanto a curva sobe acima da parte plana.
    var bump: CGFloat
    /// Respiro entre a bola e o topo da curva.
    var folga: CGFloat = 2
    /// Em janela larga a barra é uma ilha centrada, não uma faixa.
    var flutuante = false

    var bola: CGFloat { altura + bump - folga * 2 }
    var alturaTotal: CGFloat { altura + bump }
    var larguraDoBump: CGFloat { bola + folga * 2 + 28 }

    static let padrao = MedidasDaBarra(altura: 76, bump: 30)
    static let baixa = MedidasDaBarra(altura: 50, bump: 16)
    static let ilha = MedidasDaBarra(altura: 72, bump: 28, flutuante: true)

    static func para(_ tamanho: CGSize) -> MedidasDaBarra {
        if tamanho.height < 500 {
            var medidas = baixa
            medidas.flutuante = tamanho.width >= 700
            return medidas
        }
        return tamanho.width >= 700 ? ilha : padrao
    }
}

/// Retângulo cuja borda superior sobe numa curva suave no centro.
struct FormaDaBarraComBump: Shape {
    var bump: CGFloat
    var larguraDoBump: CGFloat
    /// Cantos arredondados quando a barra é uma ilha.
    var raio: CGFloat = 0

    func path(in rect: CGRect) -> Path {
        var caminho = contornoSuperior(em: rect)
        let r = min(raio, (rect.height - bump) / 2)
        caminho.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - r))
        if r > 0 {
            caminho.addArc(
                center: CGPoint(x: rect.maxX - r, y: rect.maxY - r), radius: r,
                startAngle: .degrees(0), endAngle: .degrees(90), clockwise: false
            )
        }
        caminho.addLine(to: CGPoint(x: rect.minX + r, y: rect.maxY))
        if r > 0 {
            caminho.addArc(
                center: CGPoint(x: rect.minX + r, y: rect.maxY - r), radius: r,
                startAngle: .degrees(90), endAngle: .degrees(180), clockwise: false
            )
        }
        caminho.closeSubpath()
        return caminho
    }

    /// Só a linha de cima: contornar a forma toda deixava um fio aparecendo
    /// nas laterais da tela.
    func contornoSuperior(em rect: CGRect) -> Path {
        let topo = rect.minY + bump
        let meio = rect.midX
        let meia = larguraDoBump / 2
        let ombro = meia * 0.55
        let r = min(raio, (rect.height - bump) / 2)

        var caminho = Path()
        caminho.move(to: CGPoint(x: rect.minX, y: topo + r))
        if r > 0 {
            caminho.addArc(
                center: CGPoint(x: rect.minX + r, y: topo + r), radius: r,
                startAngle: .degrees(180), endAngle: .degrees(270), clockwise: false
            )
        }
        caminho.addLine(to: CGPoint(x: meio - meia - ombro, y: topo))
        caminho.addCurve(
            to: CGPoint(x: meio, y: rect.minY),
            control1: CGPoint(x: meio - meia, y: topo),
            control2: CGPoint(x: meio - meia * 0.75, y: rect.minY)
        )
        caminho.addCurve(
            to: CGPoint(x: meio + meia + ombro, y: topo),
            control1: CGPoint(x: meio + meia * 0.75, y: rect.minY),
            control2: CGPoint(x: meio + meia, y: topo)
        )
        caminho.addLine(to: CGPoint(x: rect.maxX - r, y: topo))
        if r > 0 {
            caminho.addArc(
                center: CGPoint(x: rect.maxX - r, y: topo + r), radius: r,
                startAngle: .degrees(270), endAngle: .degrees(360), clockwise: false
            )
        }
        return caminho
    }
}
