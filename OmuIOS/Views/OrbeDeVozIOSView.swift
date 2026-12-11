import SwiftUI

struct OrbeDeVozIOSView: View {
    let nivel: Float
    let niveis: [Float]
    let gravando: Bool
    let pausado: Bool

    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento

    var body: some View {
        let ativa = gravando && !pausado
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !ativa || reduzirMovimento)) { timeline in
            Canvas { contexto, tamanho in
                let raioBase = min(tamanho.width, tamanho.height) * 0.29
                let centro = CGPoint(x: tamanho.width / 2, y: tamanho.height / 2)
                let intensidade = ativa ? Double(nivel) : 0
                let fase = ativa && !reduzirMovimento
                    ? timeline.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2 * .pi)
                    : 0
                let quantidade = max(96, niveis.count * 2)
                let pontos = (0..<quantidade).map { indice in
                    let angulo = Double(indice) * 2 * .pi / Double(quantidade)
                    let historico = ativa ? amostra(naFracao: Double(indice) / Double(quantidade)) : 0
                    let onda = (1 + sin(angulo * 7 + fase * 3)) / 2
                    let raio = raioBase * (1 + 0.17 * intensidade + historico * (0.12 + 0.35 * onda))
                    return CGPoint(x: centro.x + raio * cos(angulo), y: centro.y + raio * sin(angulo))
                }

                var forma = Path()
                forma.move(to: meio(pontos[quantidade - 1], pontos[0]))
                for indice in pontos.indices {
                    let atual = pontos[indice]
                    let proximo = pontos[(indice + 1) % quantidade]
                    forma.addQuadCurve(to: meio(atual, proximo), control: atual)
                }
                forma.closeSubpath()

                let cor = ativa ? OmuIOSTema.destaque : OmuIOSTema.borda
                contexto.fill(forma, with: .radialGradient(
                    Gradient(colors: [OmuIOSTema.destaqueSuave, cor]),
                    center: centro,
                    startRadius: 0,
                    endRadius: raioBase * 1.45
                ))
                contexto.stroke(forma, with: .color(cor), lineWidth: 1)
            }
        }
        .accessibilityHidden(true)
    }

    private func amostra(naFracao fracao: Double) -> Double {
        guard !niveis.isEmpty else { return 0 }
        let posicao = fracao * Double(niveis.count)
        let indice = Int(posicao)
        let atual = Double(niveis[indice])
        let proximo = Double(niveis[(indice + 1) % niveis.count])
        return atual + (proximo - atual) * (posicao - Double(indice))
    }

    private func meio(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }
}
