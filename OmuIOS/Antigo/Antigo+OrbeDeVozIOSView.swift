import SwiftUI

extension Antigo {
struct OrbeDeVozIOSView: View {
    let nivel: Float
    let niveis: [Float]
    let gravando: Bool
    let pausado: Bool

    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento
    @Environment(\.colorScheme) private var esquemaDeCores

    private let quantidadePontos = 96

    var body: some View {
        let ativa = gravando && !pausado
        let nivelLimitado = min(1.0, max(0.0, Double(nivel)))
        let energia = ativa ? pow(nivelLimitado, 0.82) : 0

        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: reduzirMovimento)) { timeline in
            Canvas { contexto, tamanho in
                let lado = min(tamanho.width, tamanho.height)
                guard lado > 8 else { return }

                let centro = CGPoint(x: tamanho.width / 2, y: tamanho.height / 2)
                let metade = lado / 2
                let escala = lado / 272.0
                let raioBase = lado * 0.295
                let limiteRaio = max(raioBase + 4, metade - 4 * escala)

                let t = reduzirMovimento ? 0.0 : timeline.date.timeIntervalSinceReferenceDate
                let tHalo = t - 0.36

                // 1. Halo translúcido externo fluido, levemente defasado no tempo
                let caminhoHalo = caminhoOrganico(
                    centro: centro,
                    limiteRaio: limiteRaio
                ) { angulo in
                    let respiracao = deslocamentoRespiracao(
                        angulo: angulo,
                        tempo: tHalo,
                        ativa: ativa,
                        escala: escala
                    ) * 1.15
                    let modulacao = ativa ? modulacaoDeVoz(angulo: angulo, tempo: tHalo, energia: energia) : 0
                    let ondaHalo = 0.50 * sin(5 * angulo + tHalo * 1.45)
                        + 0.32 * sin(8 * angulo - tHalo * 2.05 + 0.9)
                        + 0.18 * sin(13 * angulo + tHalo * 2.6 + 1.8)
                    let picoHalo = pow(max(0.0, ondaHalo), 2.0)
                    return raioBase * 1.16
                        + respiracao
                        + (11.0 * energia + 18.0 * modulacao * picoHalo) * escala
                }

                let corHalo: Color = pausado
                    ? OmuIOSTema.aviso.opacity(0.12)
                    : OmuIOSTema.destaque.opacity(0.14 + 0.16 * energia)

                contexto.drawLayer { camada in
                    camada.addFilter(.blur(radius: 6 * escala))
                    camada.fill(caminhoHalo, with: .color(corHalo))
                }

                // 2. Anel secundário de spikes radiais expressivos (k = 5, 8, 13, 19)
                let caminhoSpikes = caminhoOrganico(
                    centro: centro,
                    limiteRaio: limiteRaio
                ) { angulo in
                    let respiracao = deslocamentoRespiracao(
                        angulo: angulo,
                        tempo: t,
                        ativa: ativa,
                        escala: escala
                    )
                    let modulacao = ativa ? modulacaoDeVoz(angulo: angulo, tempo: t, energia: energia) : 0
                    let onda = 0.34 * sin(5 * angulo + t * 2.1)
                        + 0.30 * sin(8 * angulo - t * 2.9 + 1.1)
                        + 0.22 * sin(13 * angulo + t * 3.7 + 2.4)
                        + 0.14 * sin(19 * angulo - t * 4.5 + 0.7)
                    let pico = pow(max(0.0, onda), 2.0)
                    let projecaoSpike = (5.0 * energia + 37.0 * modulacao * pico) * escala
                    return raioBase * 1.02 + respiracao + projecaoSpike
                }

                let corSpikes: Color = if pausado {
                    OmuIOSTema.aviso.opacity(0.18)
                } else if gravando {
                    OmuIOSTema.perigo.opacity(0.22 + 0.28 * energia)
                } else {
                    OmuIOSTema.destaque.opacity(0.14)
                }

                contexto.fill(caminhoSpikes, with: .color(corSpikes))
                contexto.stroke(
                    caminhoSpikes,
                    with: .color(corSpikes.opacity(gravando && !pausado ? 0.55 : 0.35)),
                    lineWidth: 0.75
                )

                // 3. Corpo principal preenchido com RadialGradient quente
                let raioCorpoAtivo: (Double) -> Double = { angulo in
                    let respiracao = deslocamentoRespiracao(
                        angulo: angulo,
                        tempo: t + 0.18,
                        ativa: ativa,
                        escala: escala
                    ) * 0.85
                    let modulacao = ativa ? modulacaoDeVoz(angulo: angulo, tempo: t + 0.12, energia: energia) : 0
                    let ondaCorpo = 0.44 * sin(5 * angulo - t * 1.8 + 0.5)
                        + 0.34 * sin(8 * angulo + t * 2.5 + 1.7)
                        + 0.22 * sin(13 * angulo - t * 3.2 + 0.3)
                    let picoCorpo = pow(max(0.0, ondaCorpo), 2.0)
                    return raioBase + respiracao + (7.5 * energia + 20.0 * modulacao * picoCorpo) * escala
                }

                let caminhoCorpo = caminhoOrganico(
                    centro: centro,
                    limiteRaio: limiteRaio,
                    raioParaAngulo: raioCorpoAtivo
                )

                let focoGradiente = CGPoint(
                    x: centro.x - raioBase * 0.22,
                    y: centro.y - raioBase * 0.24
                )

                if pausado {
                    contexto.fill(
                        caminhoCorpo,
                        with: .radialGradient(
                            Gradient(colors: [
                                OmuIOSTema.aviso.opacity(0.75),
                                OmuIOSTema.destaqueEscuro.opacity(0.72)
                            ]),
                            center: focoGradiente,
                            startRadius: raioBase * 0.08,
                            endRadius: raioBase * 1.42
                        )
                    )
                } else {
                    contexto.fill(
                        caminhoCorpo,
                        with: .radialGradient(
                            Gradient(colors: [
                                OmuIOSTema.destaque,
                                OmuIOSTema.destaqueEscuro
                            ]),
                            center: focoGradiente,
                            startRadius: raioBase * 0.06,
                            endRadius: raioBase * 1.38
                        )
                    )

                    if energia > 0.01 {
                        contexto.fill(
                            caminhoCorpo,
                            with: .radialGradient(
                                Gradient(colors: [
                                    OmuIOSTema.destaque.opacity(0.28 * energia),
                                    OmuIOSTema.perigo.opacity(0.76 * energia)
                                ]),
                                center: focoGradiente,
                                startRadius: raioBase * 0.08,
                                endRadius: raioBase * 1.35
                            )
                        )
                    }
                }

                // 4. Rim highlight interno muito discreto
                let recuoRim = 2.0 * escala
                let caminhoRim = caminhoOrganico(
                    centro: centro,
                    limiteRaio: limiteRaio - recuoRim
                ) { angulo in
                    max(4, raioCorpoAtivo(angulo) - recuoRim)
                }

                let opacidadeRimTopo = esquemaDeCores == .dark ? 0.22 : 0.38
                contexto.stroke(
                    caminhoRim,
                    with: .linearGradient(
                        Gradient(colors: [
                            Color.white.opacity(opacidadeRimTopo),
                            Color.white.opacity(0.04)
                        ]),
                        startPoint: CGPoint(x: centro.x - raioBase, y: centro.y - raioBase),
                        endPoint: CGPoint(x: centro.x + raioBase, y: centro.y + raioBase)
                    ),
                    lineWidth: 1.2
                )
            }
        }
        .accessibilityHidden(true)
    }

    private func deslocamentoRespiracao(
        angulo: Double,
        tempo: Double,
        ativa: Bool,
        escala: Double
    ) -> Double {
        guard !reduzirMovimento else { return 0 }
        if ativa {
            let modulacaoLenta = sin(tempo * 1.45 + 0.55 * sin(3 * angulo + tempo * 0.65))
            return 2.5 * escala * modulacaoLenta
        }
        if pausado {
            return 0.7 * escala * sin(tempo * 0.7)
        }
        return 1.4 * escala * sin(tempo * 1.05 + 0.4 * sin(3 * angulo + tempo * 0.45))
    }

    private func modulacaoDeVoz(angulo: Double, tempo: Double, energia: Double) -> Double {
        let fracaoPrincipal = 0.5 * (1.0 - cos(angulo - tempo * 0.4))
        let fracaoSecundaria = 0.5 * (1.0 - sin(angulo * 2.0 + tempo * 0.65))
        let amostraLocal = 0.65 * amostraRecente(em: fracaoPrincipal) + 0.35 * amostraRecente(em: fracaoSecundaria)
        return min(1.0, 0.52 * energia + 0.48 * amostraLocal)
    }

    private func amostraRecente(em fracao: Double) -> Double {
        guard !niveis.isEmpty else { return 0 }
        let total = niveis.count
        let janela = min(total, 28)
        let inicio = total - janela
        let posicao = Double(inicio) + min(1.0, max(0.0, fracao)) * Double(max(0, janela - 1))
        let indiceBase = Int(posicao)
        let indiceProximo = min(total - 1, indiceBase + 1)
        let peso = posicao - Double(indiceBase)
        let a = Double(niveis[indiceBase])
        let b = Double(niveis[indiceProximo])
        return min(1.0, max(0.0, a + (b - a) * peso))
    }

    private func caminhoOrganico(
        centro: CGPoint,
        limiteRaio: Double,
        raioParaAngulo: (Double) -> Double
    ) -> Path {
        let passo = (2.0 * .pi) / Double(quantidadePontos)
        var pontos: [CGPoint] = []
        pontos.reserveCapacity(quantidadePontos)

        for indice in 0..<quantidadePontos {
            let angulo = Double(indice) * passo
            let raio = min(limiteRaio, max(2.0, raioParaAngulo(angulo)))
            pontos.append(CGPoint(
                x: centro.x + raio * cos(angulo),
                y: centro.y + raio * sin(angulo)
            ))
        }

        var caminho = Path()
        guard let primeiro = pontos.first, let ultimo = pontos.last else { return caminho }
        caminho.move(to: meio(ultimo, primeiro))
        for indice in 0..<quantidadePontos {
            let atual = pontos[indice]
            let proximo = pontos[(indice + 1) % quantidadePontos]
            caminho.addQuadCurve(to: meio(atual, proximo), control: atual)
        }
        caminho.closeSubpath()
        return caminho
    }

    private func meio(_ a: CGPoint, _ b: CGPoint) -> CGPoint {
        CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }
}
}
