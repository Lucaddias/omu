import SwiftUI

/// A bola de voz ouvindo: o contorno cede com a fala e duas ondas se abrem em
/// volta dela. Pausada, encolhe e perde a cor, para ninguém achar que ainda
/// grava. É uma peça só em todos os estados: trocar de view faria a bola se
/// dissolver em outra.
struct OrbeDeVoz: View {
    let medidor: MedidorDeVoz
    let diametro: CGFloat
    let captando: Bool
    var pausado = false

    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento

    var body: some View {
        // Só lê o medidor, que muda vinte vezes por segundo, enquanto capta.
        let ouvindo = captando && !reduzirMovimento
        let energia = ouvindo ? min(1, max(0, (Double(medidor.nivel) - 0.025) / 0.975)) : 0
        let instante = ProcessInfo.processInfo.systemUptime
        ZStack {
            onda(energia, instante * 0.8 + 2, alcance: 0.40, balanco: 0.8)
                .fill(OmuTema.gravar.opacity(0.10))
            onda(energia, instante * 0.9 + 1, alcance: 0.20, balanco: 0.9)
                .fill(OmuTema.gravar.opacity(0.20))
            onda(energia, instante, alcance: 0.04, balanco: 1)
                .fill(BolaDeVoz.preenchimento)
        }
        .frame(width: diametro, height: diametro)
        // Pequeno, o contorno pode andar no passo da voz: interpolar pediria 120 desenhos por segundo.
        .animation(diametro < 64 ? nil : .linear(duration: 0.055), value: energia)
        .saturation(pausado ? 0.18 : 1)
        .opacity(pausado ? 0.55 : 1)
        .scaleEffect(pausado && !reduzirMovimento ? 0.8 : 1)
        .animation(pausado ? OmuTema.Movimento.bola : OmuTema.Movimento.rapido, value: pausado)
        .accessibilityHidden(true)
        .allowsHitTesting(false)
    }

    private func onda(_ energia: Double, _ instante: Double, alcance: Double, balanco: Double) -> ContornoDaVoz {
        ContornoDaVoz(
            dilatacao: energia * alcance,
            fluxo: energia * sin(instante * 3.4) * 0.09 * balanco,
            refluxo: energia * cos(instante * 2.1) * 0.055 * balanco
        )
    }
}

struct ContornoDaVoz: Shape {
    var dilatacao: Double
    var fluxo: Double
    var refluxo: Double

    var animatableData: AnimatablePair<Double, AnimatablePair<Double, Double>> {
        get { .init(dilatacao, .init(fluxo, refluxo)) }
        set {
            dilatacao = newValue.first
            fluxo = newValue.second.first
            refluxo = newValue.second.second
        }
    }

    // As duas ondas são largas e assimétricas. Seus pontos de apoio só são calculados uma vez.
    private static let direcoes = (0..<32).map { indice in
        let angulo = Double(indice) * 2 * .pi / 32
        return (x: cos(angulo), y: sin(angulo), onda: cos(3 * angulo), eco: sin(2 * angulo + 0.8))
    }

    func path(in area: CGRect) -> Path {
        if dilatacao == 0, fluxo == 0, refluxo == 0 { return Circle().path(in: area) }

        let centro = CGPoint(x: area.midX, y: area.midY)
        let raioBase = min(area.width, area.height) / 2
        let pontos = Self.direcoes.map { ponto in
            let raio = raioBase * (1 + dilatacao + fluxo * ponto.onda + refluxo * ponto.eco)
            return CGPoint(x: centro.x + raio * ponto.x, y: centro.y + raio * ponto.y)
        }

        var caminho = Path()
        caminho.move(to: meio(pontos[pontos.count - 1], pontos[0]))
        for indice in pontos.indices {
            let atual = pontos[indice]
            let proximo = pontos[(indice + 1) % pontos.count]
            caminho.addQuadCurve(to: meio(atual, proximo), control: atual)
        }
        caminho.closeSubpath()
        return caminho
    }

    private func meio(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }
}
