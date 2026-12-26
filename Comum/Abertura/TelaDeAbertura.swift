import SwiftUI

enum EstadoDaAbertura: Equatable {
    case abrindo
    case pronta
    case falhou(String)
}

/// A abertura. Começa idêntica à imagem de lançamento, fala enquanto a
/// biblioteca é lida e, quando ela está pronta, cai na barra e vira o botão
/// de gravar. Nada se dissolve: a bola é a mesma do começo ao fim.
struct TelaDeAbertura: View {
    let abertura: EstadoDaAbertura
    /// Centro e diâmetro do botão da barra, em coordenadas da tela.
    let alvo: Alvo?
    let aoComecarAQueda: () -> Void
    let aoPousar: () -> Void
    let aoTerminar: () -> Void
    /// Quem tocou na bola e escondeu a tela da gravação volta por aqui.
    var gravando = false
    let aoTocarNaBola: () -> Void
    let aoTentarDeNovo: () -> Void
    /// Fixa o relógio da animação, para retratos e testes.
    var parada: TimeInterval?

    struct Alvo: Equatable {
        var centro: CGPoint
        var diametro: CGFloat
    }

    static let diametro: CGFloat = 168
    /// Menos que isso a abertura vira um piscar sem sentido.
    private static let tempoMinimo: TimeInterval = 0.85
    private static let paciencia: Duration = .milliseconds(1_800)

    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento
    @State private var relogio = Relogio()
    @State private var caindo = false
    @State private var demorando = false

    private var falhou: Bool {
        if case .falhou = abertura { true } else { false }
    }

    var body: some View {
        GeometryReader { geo in
            let centro = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            ZStack {
                if !caindo { legenda(em: geo.size, centro: centro) }
                bola(partindoDe: centro)
            }
        }
        .ignoresSafeArea()
        .task(id: abertura) { await acompanhar() }
    }

    // MARK: - A bola

    private func bola(partindoDe centro: CGPoint) -> some View {
        let destino = alvo ?? Alvo(centro: centro, diametro: Self.diametro)
        return TimelineView(.animation(paused: parada != nil || reduzirMovimento || falhou)) { linha in
            let instante = parada.map { Instante(tempo: $0, queda: nil) } ?? relogio.avancar(ate: linha.date)
            let quadro = instante.queda.map(Self.roteiro.value(time:)) ?? Quadro()
            let fala = Fala(em: reduzirMovimento || falhou ? 0 : instante.tempo)
            let diametro = Self.diametro + (destino.diametro - Self.diametro) * quadro.tamanho
            ZStack {
                if !reduzirMovimento && !falhou {
                    OndasDeVoz(tempo: instante.tempo, diametro: diametro)
                        .opacity(1 - quadro.troca * 2)
                }
                ZStack {
                    BolaDeVoz(diametro: diametro)
                    // Mesma composição de `BolaDoPapagaio`, a arte do lançamento.
                    PapagaioMarca(abertura: fala.penas, bico: fala.bico, piscada: fala.piscada)
                        .frame(height: diametro * 0.72)
                        .offset(x: diametro * 0.017, y: diametro * 0.010)
                        .scaleEffect(max(0.001, 1 - quadro.troca))
                    Image(systemName: "mic.fill")
                        .font(.system(size: diametro * 0.41, weight: .semibold))
                        .foregroundStyle(.white)
                        .scaleEffect(max(0.001, quadro.troca))
                }
                .scaleEffect(x: 2 - quadro.altura, y: quadro.altura, anchor: .center)
            }
            .position(
                x: centro.x + (destino.centro.x - centro.x) * quadro.queda,
                y: centro.y + (destino.centro.y - centro.y) * quadro.queda
            )
            .onChange(of: (instante.queda ?? 0) >= Self.instanteDoPouso) { aoPousar() }
            .onChange(of: (instante.queda ?? 0) >= Self.roteiro.duration) { aoTerminar() }
        }
        .contentShape(Circle().path(in: CGRect(
            x: centro.x - Self.diametro / 2, y: centro.y - Self.diametro / 2,
            width: Self.diametro, height: Self.diametro
        )))
        .onTapGesture(perform: aoTocarNaBola)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(falhou ? "" : "Abrindo suas conversas".localized)
        .accessibilityHidden(falhou || caindo)
    }

    #if os(macOS)
    private static let ondeEstao: LocalizedStringKey = "Elas continuam guardadas neste Mac."
    #else
    private static let ondeEstao: LocalizedStringKey = "Elas continuam guardadas neste aparelho."
    #endif

    private static let instanteDoPouso: TimeInterval = 0.47

    /// Encolhe o corpo, cai acelerando, amassa ao tocar a barra e se ajeita.
    /// A troca do papagaio pelo microfone acontece no ar.
    private static let roteiro = KeyframeTimeline(initialValue: Quadro()) {
        KeyframeTrack(\.queda) {
            CubicKeyframe(-0.045, duration: 0.17)
            CubicKeyframe(1, duration: 0.31, startVelocity: 0, endVelocity: 5)
            LinearKeyframe(1, duration: 0.32)
        }
        KeyframeTrack(\.tamanho) {
            LinearKeyframe(0, duration: 0.17)
            CubicKeyframe(1, duration: 0.31)
        }
        KeyframeTrack(\.altura) {
            CubicKeyframe(0.95, duration: 0.17)
            CubicKeyframe(1.06, duration: 0.24)
            CubicKeyframe(0.87, duration: 0.10)
            SpringKeyframe(1, duration: 0.29, spring: .init(response: 0.26, dampingRatio: 0.52))
        }
        KeyframeTrack(\.troca) {
            LinearKeyframe(0, duration: 0.15)
            CubicKeyframe(1, duration: 0.25)
        }
    }

    private struct Instante {
        var tempo: TimeInterval
        var queda: TimeInterval?
    }

    /// Relógio que não pula. Se a thread principal engasgar meio segundo, a
    /// animação espera e continua de onde estava, em vez de aparecer no fim.
    @MainActor
    private final class Relogio {
        private static let passoMaximo: TimeInterval = 1 / 30
        private var atual = Instante(tempo: 0, queda: nil)
        private var ultimo: Date?

        var tempo: TimeInterval { atual.tempo }

        func avancar(ate agora: Date) -> Instante {
            let passo = ultimo.map { min(max(0, agora.timeIntervalSince($0)), Self.passoMaximo) } ?? 0
            ultimo = agora
            atual.tempo += passo
            atual.queda = atual.queda.map { $0 + passo }
            return atual
        }

        func soltar() { atual.queda = 0 }
    }

    private struct Quadro {
        /// 0 no centro da tela, 1 na barra.
        var queda: CGFloat = 0
        var tamanho: CGFloat = 0
        /// Esticada (acima de 1) ou amassada (abaixo).
        var altura: CGFloat = 1
        /// 0 papagaio, 1 microfone.
        var troca: CGFloat = 0
    }

    // MARK: - Texto

    @ViewBuilder
    private func legenda(em tamanho: CGSize, centro: CGPoint) -> some View {
        let abaixo = centro.y + Self.diametro / 2 + OmuTema.Espaco.amplo
        if falhou {
            VStack(spacing: OmuTema.Espaco.pagina) {
                VStack(spacing: OmuTema.Espaco.curto) {
                    Text("Não foi possível abrir suas conversas")
                        .font(OmuTema.Tipo.secao)
                        .foregroundStyle(OmuTema.texto)
                        .accessibilityAddTraits(.isHeader)
                    Text(Self.ondeEstao)
                        .font(OmuTema.Tipo.apoio)
                        .foregroundStyle(OmuTema.textoSecundario)
                }
                Button("Tentar de novo", action: aoTentarDeNovo).buttonStyle(.omuPrincipal)
                if gravando { Button("Voltar para a gravação", action: aoTocarNaBola).buttonStyle(.omuSecundario) }
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, OmuTema.Espaco.amplo)
            .frame(width: min(tamanho.width, 460))
            .fixedSize(horizontal: false, vertical: true)
            .modifier(AbaixoDaBola(topo: abaixo, x: centro.x))
            .transition(.move(edge: .bottom).combined(with: .opacity))
        } else if demorando {
            // Fora do alcance das ondas, que senão riscariam o texto. Deitado
            // não cabe tudo: ele para antes da borda.
            let depoisDasOndas = centro.y + Self.diametro / 2 * OndasDeVoz.alcance
            Text("Abrindo suas conversas…")
                .font(OmuTema.Tipo.apoio.weight(.medium))
                .foregroundStyle(OmuTema.textoSecundario)
                .multilineTextAlignment(.center)
                .padding(.horizontal, OmuTema.Espaco.amplo)
                .frame(width: tamanho.width)
                .fixedSize(horizontal: false, vertical: true)
                .modifier(AbaixoDaBola(
                    topo: reduzirMovimento ? abaixo : min(depoisDasOndas, tamanho.height - 60),
                    x: centro.x
                ))
                .transition(.offset(y: 12).combined(with: .opacity))
        }
    }

    // MARK: - Roteiro

    private func acompanhar() async {
        guard parada == nil else { return }
        switch abertura {
        case .abrindo:
            try? await Task.sleep(for: Self.paciencia)
            guard !Task.isCancelled else { return }
            withAnimation(OmuTema.Movimento.padrao) { demorando = true }
        case .falhou:
            break
        case .pronta:
            // Um respiro para a biblioteca se montar atrás do véu antes de a
            // bola se mexer.
            let minimo = max(Self.tempoMinimo, relogio.tempo + 0.2)
            while relogio.tempo < minimo, !reduzirMovimento {
                try? await Task.sleep(for: .milliseconds(30))
                guard !Task.isCancelled else { return }
            }
            cair()
        }
    }

    private func cair() {
        aoComecarAQueda()
        guard !reduzirMovimento, alvo != nil else {
            aoPousar()
            aoTerminar()
            return
        }
        caindo = true
        relogio.soltar()
    }
}

private struct AbaixoDaBola: ViewModifier {
    let topo: CGFloat
    let x: CGFloat
    @State private var altura: CGFloat = 0

    func body(content: Content) -> some View {
        content
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { altura = $0 }
            .position(x: x, y: topo + altura / 2)
    }
}

/// O que o papagaio faz a cada instante. No instante zero está na pose da
/// imagem de lançamento, para a troca não ser percebida.
private struct Fala {
    var penas: Double
    var bico: Double
    var piscada: Double

    init(em tempo: TimeInterval) {
        let ciclo = 2.4
        let fase = max(0, tempo - 0.2).truncatingRemainder(dividingBy: ciclo)
        // Fala na primeira metade do ciclo e respira na outra.
        let falando = tempo > 0.2 && fase < 1.25
        let entrada = falando ? min(1, fase / 0.15) * min(1, (1.25 - fase) / 0.2) : 0
        bico = max(0, sin(2 * .pi * fase * 3.1)) * entrada * 0.9
        penas = 1 + 0.07 * sin(2 * .pi * fase * 1.7) * entrada
        let piscar = (fase - 1.7) / 0.16
        piscada = (0...1).contains(piscar) ? sin(.pi * piscar) : 0
    }
}

/// Ondas que saem da bola, no ritmo da fala.
private struct OndasDeVoz: View {
    /// Até onde uma onda chega antes de sumir, em raios da bola.
    static let alcance: CGFloat = 1.95

    let tempo: TimeInterval
    let diametro: CGFloat

    var body: some View {
        Canvas { contexto, tamanho in
            let centro = CGPoint(x: tamanho.width / 2, y: tamanho.height / 2)
            for indice in 0..<3 {
                let nascimento = 0.25 + Double(indice) * 0.8
                guard tempo > nascimento else { continue }
                let vida = (tempo - nascimento).truncatingRemainder(dividingBy: 2.4) / 2.4
                let raio = diametro / 2 * (1 + (Self.alcance - 1) * (1 - pow(1 - vida, 2)))
                let circulo = Path(ellipseIn: CGRect(
                    x: centro.x - raio, y: centro.y - raio, width: raio * 2, height: raio * 2
                ))
                contexto.stroke(
                    circulo, with: .color(OmuTema.gravar.opacity(0.34 * pow(1 - vida, 1.6))),
                    lineWidth: 2.5 * (1 - vida) + 0.5
                )
            }
        }
        .frame(width: diametro * 2.1, height: diametro * 2.1)
        .allowsHitTesting(false)
    }
}
