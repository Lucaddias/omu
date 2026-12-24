import SwiftUI

/// Cobre a biblioteca enquanto ela se monta. Quando a bola pousa, a onda de
/// voz que sai dela vai abrindo o véu até descobrir a tela toda. A lista em si
/// não se mexe: deslocá-la mudaria a área segura e recolheria o título.
struct VeuDaAbertura: View {
    /// De onde a onda parte, em coordenadas da tela.
    let centro: CGPoint
    let aberto: Bool

    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento

    var body: some View {
        GeometryReader { geo in
            let alcance = hypot(max(centro.x, geo.size.width - centro.x), max(centro.y, geo.size.height - centro.y)) + 80
            let raio = aberto && !reduzirMovimento ? alcance : 0
            ZStack {
                FuroCircular(centro: centro, raio: raio)
                    .fill(OmuIOSTema.fundo, style: FillStyle(eoFill: true))
                    .opacity(aberto && reduzirMovimento ? 0 : 1)
                ForEach(0..<3, id: \.self) { indice in
                    AnelDaOnda(centro: centro, raio: raio, atraso: CGFloat(indice) * 34, alcance: alcance)
                        .stroke(
                            OmuIOSTema.gravar.opacity(0.5 - Double(indice) * 0.15),
                            lineWidth: 3 - CGFloat(indice)
                        )
                }
                .opacity(raio > 0 ? 1 : 0)
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct FuroCircular: Shape {
    let centro: CGPoint
    var raio: CGFloat

    var animatableData: CGFloat {
        get { raio }
        set { raio = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var caminho = Path(rect)
        if raio > 0 {
            caminho.addEllipse(in: CGRect(x: centro.x - raio, y: centro.y - raio, width: raio * 2, height: raio * 2))
        }
        return caminho
    }
}

/// Um anel que persegue a borda da onda e some quando ela chega ao fim.
private struct AnelDaOnda: Shape {
    let centro: CGPoint
    var raio: CGFloat
    let atraso: CGFloat
    let alcance: CGFloat

    var animatableData: CGFloat {
        get { raio }
        set { raio = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let meu = raio - atraso
        guard meu > 0, raio < alcance else { return Path() }
        return Path(ellipseIn: CGRect(x: centro.x - meu, y: centro.y - meu, width: meu * 2, height: meu * 2))
    }
}
