import PapagaioCore
import SwiftUI

/// O que flutua acima da barra: o player e, quando a pessoa se afastou do
/// áudio, o caminho de volta.
struct FlutuantesDaConversa: View {
    let modelo: ModeloDoDetalhe

    var body: some View {
        VStack(spacing: OmuIOSTema.Espaco.curto) {
            VoltarAoPonto(modelo: modelo)
            PlayerDaConversa(modelo: modelo)
        }
        .padding(.horizontal, OmuIOSTema.Espaco.medio)
        .padding(.bottom, OmuIOSTema.Espaco.curto)
        .frame(maxWidth: .infinity)
    }
}

private struct VoltarAoPonto: View {
    let modelo: ModeloDoDetalhe

    private var aparece: Bool {
        modelo.secao == .transcricao && modelo.escuta.comecou && !modelo.falaAtivaVisivel
            && !(modelo.escuta.tocando && modelo.acompanhando)
    }

    var body: some View {
        Group {
            if aparece {
                Button("Voltar ao ponto", systemImage: "arrow.uturn.backward") { modelo.voltarAoPonto() }
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(OmuIOSTema.destaqueEscuro)
                    .padding(.horizontal, OmuIOSTema.Espaco.largo)
                    .frame(minHeight: 36)
                    .background(OmuIOSTema.superficie, in: Capsule())
                    .shadow(color: .black.opacity(0.14), radius: 10, y: 3)
                    .frame(minHeight: OmuIOSTema.alvoDeToque)
                    .contentShape(.rect)
                    .buttonStyle(.plain)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(OmuIOSTema.Movimento.padrao, value: aparece)
    }
}

/// Uma linha: tocar, voltar 10 s, a onda como linha do tempo, o tempo e a
/// velocidade.
struct PlayerDaConversa: View {
    let modelo: ModeloDoDetalhe

    var body: some View {
        if modelo.leitura.lendo {
            faixa {
                Image(systemName: "speaker.wave.2.fill").foregroundStyle(OmuIOSTema.destaqueEscuro)
                aviso("Lendo em voz alta")
                Button("Parar") { modelo.leitura.parar() }.buttonStyle(.omuSecundario)
            }
        } else {
            switch modelo.escuta.audio {
            case .pronto:
                ControlesDoPlayer(modelo: modelo)
            case .procurando:
                // Reserva o lugar: o conteúdo não pula quando o áudio abre.
                faixa { Color.clear.frame(height: OmuIOSTema.alvoDeToque) }
                    .opacity(0.6)
                    .accessibilityHidden(true)
            case .baixando:
                faixa {
                    ProgressView().tint(OmuIOSTema.destaqueEscuro)
                    aviso("Baixando o áudio do iCloud…")
                }
                .accessibilityElement(children: .combine)
            case .foraDaqui(podeBaixar: true):
                faixa {
                    aviso("O áudio não está neste aparelho")
                    Button("Baixar") { modelo.baixarAudio() }
                        .buttonStyle(.omuSecundario)
                        .accessibilityLabel("Baixar o áudio do iCloud")
                }
            case .foraDaqui, .comQuemGravou, .semAudio, .ilegivel:
                EmptyView()
            }
        }
    }

    private func aviso(_ texto: String) -> some View {
        Text(texto)
            .font(.subheadline.weight(.medium))
            .foregroundStyle(OmuIOSTema.texto)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func faixa(@ViewBuilder _ conteudo: () -> some View) -> some View {
        HStack(spacing: OmuIOSTema.Espaco.medio, content: conteudo)
            .padding(.leading, OmuIOSTema.Espaco.largo)
            .padding(.trailing, OmuIOSTema.Espaco.curto)
            .padding(.vertical, 6)
            .frame(maxWidth: OmuIOSTema.Largura.barra)
            .fundoDoPlayer()
    }
}

extension View {
    func fundoDoPlayer() -> some View {
        background(OmuIOSTema.superficie, in: .rect(cornerRadius: 28, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(OmuIOSTema.borda.opacity(0.45), lineWidth: 0.5)
            }
            .shadow(color: .black.opacity(0.13), radius: 14, y: 4)
    }
}

private struct ControlesDoPlayer: View {
    let modelo: ModeloDoDetalhe

    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto
    /// O ponto sob o dedo. Enquanto existe, o player cresce e mostra o que é
    /// dito ali.
    @State private var arrasto: TimeInterval?

    private var escuta: EscutaDaConversa { modelo.escuta }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let arrasto { espiada(arrasto) }
            if tamanhoDoTexto.isAccessibilitySize {
                VStack(spacing: 0) {
                    linhaDoTempo
                    HStack(spacing: OmuIOSTema.Espaco.medio) {
                        botaoDeTocar
                        botaoDeVoltar
                        Spacer(minLength: 0)
                        RelogioDoPlayer(escuta: escuta, arrasto: arrasto)
                        SeletorDeVelocidade(escuta: escuta)
                    }
                }
            } else {
                HStack(spacing: OmuIOSTema.Espaco.minimo) {
                    botaoDeTocar
                    botaoDeVoltar
                    linhaDoTempo
                    RelogioDoPlayer(escuta: escuta, arrasto: arrasto)
                    SeletorDeVelocidade(escuta: escuta)
                }
            }
        }
        // Os controles têm lugar fixo: passando disto, o visor ampliado mostra.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(6)
        .frame(maxWidth: OmuIOSTema.Largura.barra)
        .fundoDoPlayer()
        .animation(OmuIOSTema.Movimento.rapido, value: arrasto == nil)
    }

    private var botaoDeTocar: some View {
        Button { modelo.alternarPlayer() } label: {
            Image(systemName: escuta.tocando ? "pause.fill" : "play.fill")
                .font(.system(size: 18, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(OmuIOSTema.textoSobrePrimario)
                .frame(width: OmuIOSTema.alvoDeToque, height: OmuIOSTema.alvoDeToque)
                .background(OmuIOSTema.preenchimentoPrimario, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(escuta.tocando ? "Pausar" : "Tocar")
    }

    private var botaoDeVoltar: some View {
        Button { escuta.andar(-10) } label: {
            Image(systemName: "gobackward.10")
                .font(.system(size: 20, weight: .medium))
                .foregroundStyle(OmuIOSTema.texto)
                .frame(width: OmuIOSTema.alvoDeToque, height: OmuIOSTema.alvoDeToque)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Voltar 10 segundos")
    }

    private var linhaDoTempo: some View {
        LinhaDoTempo(escuta: escuta, notas: modelo.notas.lista, arrasto: $arrasto)
            .frame(minWidth: 60, maxWidth: .infinity)
            .frame(height: OmuIOSTema.alvoDeToque)
    }

    /// Arrastar às cegas por duas horas de reunião não acha nada: aqui aparece
    /// quem fala e o que diz naquele ponto.
    private func espiada(_ instante: TimeInterval) -> some View {
        let fala = escuta.trechoFalado(em: instante)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: OmuIOSTema.Espaco.curto) {
                Text(FormatadorDeTempoIOS.relogio(instante))
                    .font(.system(.title3, design: .rounded, weight: .bold))
                    .monospacedDigit()
                    .foregroundStyle(OmuIOSTema.texto)
                if let voz = fala?.voz {
                    Text(modelo.vozes.nome(de: voz))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(voz.cor)
                }
            }
            if let fala {
                Text(fala.texto)
                    .font(.subheadline)
                    .foregroundStyle(OmuIOSTema.textoSecundario)
                    .lineLimit(2, reservesSpace: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, OmuIOSTema.Espaco.medio)
        .padding(.top, OmuIOSTema.Espaco.curto)
        .transition(.opacity)
        .accessibilityHidden(true)
    }
}

/// O tempo e, embaixo, quanto dura. À parte porque muda a cada segundo.
private struct RelogioDoPlayer: View {
    let escuta: EscutaDaConversa
    let arrasto: TimeInterval?

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            Text(FormatadorDeTempoIOS.relogio(arrasto ?? TimeInterval(escuta.segundo)))
                .font(.system(.footnote, design: .rounded, weight: .semibold))
                .foregroundStyle(OmuIOSTema.texto)
            Text(FormatadorDeTempoIOS.relogio(escuta.duracao))
                .font(.system(.caption2, design: .rounded))
                .foregroundStyle(OmuIOSTema.textoSecundario)
        }
        .monospacedDigit()
        .fixedSize()
        // A linha do tempo já diz os dois.
        .accessibilityHidden(true)
    }
}

private struct SeletorDeVelocidade: View {
    let escuta: EscutaDaConversa

    var body: some View {
        Menu {
            Picker("Velocidade", selection: Binding { escuta.velocidade } set: { escuta.definirVelocidade($0) }) {
                ForEach(EscutaDaConversa.velocidades, id: \.self) { Text(Self.rotulo($0)).tag($0) }
            }
        } label: {
            Text(Self.rotulo(escuta.velocidade))
                .font(.system(.footnote, design: .rounded, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(OmuIOSTema.destaqueEscuro)
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: OmuIOSTema.alvoDeToque, minHeight: OmuIOSTema.alvoDeToque)
                .contentShape(.rect)
        }
        .accessibilityLabel("Velocidade")
        .accessibilityValue(Self.falada(escuta.velocidade))
    }

    static func numero(_ valor: Float) -> String {
        Double(valor).formatted(.number.precision(.fractionLength(0...2)).locale(Locale(identifier: "pt_BR")))
    }

    static func rotulo(_ valor: Float) -> String { "\(numero(valor))×" }
    static func falada(_ valor: Float) -> String { valor == 1 ? "Normal" : "\(numero(valor)) vezes" }
}

/// A onda como linha do tempo. É a única view que lê a posição exata, dez
/// vezes por segundo.
private struct LinhaDoTempo: View {
    let escuta: EscutaDaConversa
    let notas: [NotaDaConversa]
    @Binding var arrasto: TimeInterval?

    @State private var largura: CGFloat = 1
    @State private var ultimoX: CGFloat?

    var body: some View {
        let duracao = max(escuta.duracao, 0.1)
        DesenhoDaOnda(
            picos: escuta.onda,
            progresso: (arrasto ?? escuta.tempo) / duracao,
            marcas: notas.map { .init(posicao: $0.start / duracao, critica: $0.critica) },
            arrastando: arrasto != nil
        )
        .contentShape(.rect)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { largura = max(1, $0) }
        .highPriorityGesture(arrastar(duracao))
        .accessibilityElement()
        .accessibilityLabel("Posição do áudio")
        .accessibilityValue(
            "\(FormatadorDeTempoIOS.falado(TimeInterval(escuta.segundo))) de \(FormatadorDeTempoIOS.falado(duracao))"
        )
        .accessibilityAdjustableAction { direcao in
            switch direcao {
            case .increment: escuta.andar(10)
            case .decrement: escuta.andar(-10)
            @unknown default: break
            }
        }
    }

    /// Como nos players do sistema: quanto mais o dedo se afasta da onda, mais
    /// fino o passo. Em duas horas, um ponto da tela vale quase um minuto.
    private func arrastar(_ duracao: TimeInterval) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { gesto in
                let x = gesto.location.x
                defer { ultimoX = x }
                guard let atual = arrasto, let ultimoX else {
                    arrasto = min(max(0, x / largura), 1) * duracao
                    return
                }
                let afastamento = abs(gesto.location.y - gesto.startLocation.y)
                let passo = afastamento < 50 ? 1 : afastamento < 110 ? 0.4 : 0.12
                arrasto = min(max(0, atual + (x - ultimoX) / largura * passo * duracao), duracao)
            }
            .onEnded { _ in
                if let arrasto { escuta.posicionar(em: arrasto) }
                arrasto = nil
                ultimoX = nil
            }
    }
}

/// As barras, o que já passou e as notas. As barras são desenhadas uma vez: com
/// o áudio correndo, só a máscara anda.
struct DesenhoDaOnda: View {
    struct Marca: Hashable {
        let posicao: Double
        let critica: Bool
    }

    /// `nil` enquanto o áudio é medido: uma linha de pontos no lugar.
    let picos: [Float]?
    let progresso: Double
    let marcas: [Marca]
    var arrastando = false

    private var fracao: CGFloat { min(max(0, progresso), 1) }

    var body: some View {
        GeometryReader { area in
            let largura = area.size.width
            ZStack(alignment: .leading) {
                BarrasDaOnda(picos: picos).fill(OmuIOSTema.textoSecundario.opacity(0.34))
                BarrasDaOnda(picos: picos).fill(OmuIOSTema.destaqueEscuro)
                    .mask(alignment: .leading) { Rectangle().frame(width: largura * fracao) }
                ForEach(marcas, id: \.self) { marca in
                    Circle()
                        .fill(marca.critica ? OmuIOSTema.aviso : OmuIOSTema.destaque)
                        .frame(width: 5, height: 5)
                        .position(x: min(max(2.5, largura * marca.posicao), largura - 2.5), y: 3)
                }
                if arrastando {
                    Capsule()
                        .fill(OmuIOSTema.texto)
                        .frame(width: 2, height: area.size.height - 6)
                        .position(x: largura * fracao, y: area.size.height / 2)
                }
            }
        }
    }
}

struct BarrasDaOnda: Shape {
    let picos: [Float]?

    private static let passo: CGFloat = 4.5
    private static let espessura: CGFloat = 2.5
    /// Em cima e embaixo, o lugar das marcas de nota.
    private static let respiro: CGFloat = 9

    func path(in area: CGRect) -> Path {
        let quantidade = max(1, Int(area.width / Self.passo))
        let altura = area.height - Self.respiro * 2
        var barras = Path()
        for indice in 0..<quantidade {
            let volume = picos.map { Self.volume(em: indice, de: quantidade, picos: $0) } ?? 0
            let alto = max(Self.espessura, altura * CGFloat(volume))
            barras.addRoundedRect(
                in: CGRect(
                    x: CGFloat(indice) * Self.passo, y: (area.height - alto) / 2,
                    width: Self.espessura, height: alto
                ),
                cornerSize: CGSize(width: Self.espessura / 2, height: Self.espessura / 2)
            )
        }
        return barras
    }

    /// O pico mais alto entre os que caem nesta barra.
    static func volume(em indice: Int, de quantidade: Int, picos: [Float]) -> Float {
        guard !picos.isEmpty else { return 0 }
        let de = indice * picos.count / quantidade
        let ate = max(de + 1, (indice + 1) * picos.count / quantidade)
        return picos[min(de, picos.count - 1)..<min(ate, picos.count)].max() ?? 0
    }
}
