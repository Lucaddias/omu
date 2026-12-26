import PapagaioCore
import SwiftUI

/// O que flutua acima da barra: o player e, quando a pessoa se afastou do
/// áudio, o caminho de volta.
struct FlutuantesDaConversa: View {
    let modelo: ModeloDoDetalhe

    var body: some View {
        VStack(spacing: OmuTema.Espaco.curto) {
            VoltarAoPonto(modelo: modelo)
            PlayerDaConversa(modelo: modelo)
        }
        .padding(.horizontal, OmuTema.Espaco.medio)
        .padding(.bottom, OmuTema.Espaco.curto)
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
                    .font(OmuTema.Tipo.nota.weight(.semibold))
                    .foregroundStyle(OmuTema.destaqueEscuro)
                    .padding(.horizontal, OmuTema.Espaco.largo)
                    .frame(minHeight: 36)
                    .background(OmuTema.superficie, in: Capsule())
                    .shadow(color: .black.opacity(0.14), radius: 10, y: 3)
                    .frame(minHeight: OmuTema.alvoDeToque)
                    .contentShape(.rect)
                    .buttonStyle(.plain)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(OmuTema.Movimento.padrao, value: aparece)
    }
}

/// Uma linha: tocar, voltar 10 s, a onda como linha do tempo, o tempo e a
/// velocidade.
struct PlayerDaConversa: View {
    let modelo: ModeloDoDetalhe

    var body: some View {
        if modelo.leitura.lendo {
            faixa {
                Image(systemName: "speaker.wave.2.fill").foregroundStyle(OmuTema.destaqueEscuro)
                aviso("Lendo em voz alta".localized)
                Button("Parar") { modelo.leitura.parar() }.buttonStyle(.omuSecundario)
            }
        } else {
            switch modelo.escuta.audio {
            case .pronto:
                ControlesDoPlayer(modelo: modelo)
            case .procurando:
                // Reserva o lugar: o conteúdo não pula quando o áudio abre.
                faixa { Color.clear.frame(height: OmuTema.alvoDeToque) }
                    .opacity(0.6)
                    .accessibilityHidden(true)
            case .baixando:
                faixa {
                    ProgressView().tint(OmuTema.destaqueEscuro)
                    aviso("Baixando o áudio do iCloud…".localized)
                }
                .accessibilityElement(children: .combine)
            case .foraDaqui(podeBaixar: true):
                faixa {
                    aviso("O áudio não está %@".localized(Plataforma.aqui))
                    Button("Baixar") { modelo.baixarAudio() }
                        .buttonStyle(.omuSecundario)
                        .accessibilityLabel("Baixar o áudio do iCloud")
                }
            #if os(macOS)
            case .foraDaqui(podeBaixar: false), .ilegivel:
                faixa {
                    Image(systemName: "speaker.slash").foregroundStyle(OmuTema.textoSecundario)
                    aviso(modelo.loja.porqueSemAudio(modelo.id)).padding(.vertical, 5)
                }
                .accessibilityElement(children: .combine)
            #endif
            case .foraDaqui, .comQuemGravou, .semAudio, .ilegivel:
                EmptyView()
            }
        }
    }

    private func aviso(_ texto: String) -> some View {
        Text(texto)
            .font(OmuTema.Tipo.apoio.weight(.medium))
            .foregroundStyle(OmuTema.texto)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func faixa(@ViewBuilder _ conteudo: () -> some View) -> some View {
        HStack(spacing: OmuTema.Espaco.medio, content: conteudo)
            .padding(.leading, OmuTema.Espaco.largo)
            .padding(.trailing, OmuTema.Espaco.curto)
            .padding(.vertical, 6)
            .frame(maxWidth: OmuTema.Largura.barra)
            .fundoDoPlayer()
    }
}

extension View {
    func fundoDoPlayer() -> some View {
        background(OmuTema.superficie, in: .rect(cornerRadius: 28, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(OmuTema.borda.opacity(0.45), lineWidth: 0.5)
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
                    HStack(spacing: OmuTema.Espaco.medio) {
                        botaoDeTocar
                        botaoDeVoltar
                        Spacer(minLength: 0)
                        RelogioDoPlayer(escuta: escuta, arrasto: arrasto)
                        SeletorDeVelocidade(escuta: escuta)
                    }
                }
            } else {
                HStack(spacing: OmuTema.Espaco.minimo) {
                    botaoDeTocar
                    botaoDeVoltar
                    #if os(macOS)
                    botaoDeAvancar
                    #endif
                    linhaDoTempo
                    RelogioDoPlayer(escuta: escuta, arrasto: arrasto)
                    SeletorDeVelocidade(escuta: escuta)
                    #if os(macOS)
                    VolumeDoPlayer(escuta: escuta)
                    #endif
                }
            }
        }
        // Os controles têm lugar fixo: passando disto, o visor ampliado mostra.
        .dynamicTypeSize(...DynamicTypeSize.accessibility2)
        .padding(6)
        .frame(maxWidth: OmuTema.Largura.barra)
        .fundoDoPlayer()
        .animation(OmuTema.Movimento.rapido, value: arrasto == nil)
    }

    private var botaoDeTocar: some View {
        Button { modelo.alternarPlayer() } label: {
            Image(systemName: escuta.tocando ? "pause.fill" : "play.fill")
                .font(.system(size: 18, weight: .bold))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(OmuTema.textoSobrePrimario)
                .frame(width: OmuTema.alvoDeToque, height: OmuTema.alvoDeToque)
                .background(OmuTema.preenchimentoPrimario, in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(escuta.tocando ? "Pausar".localized : "Tocar".localized)
    }

    private var botaoDeVoltar: some View {
        saltar(-10, simbolo: "gobackward.10", rotulo: "Voltar 10 segundos".localized)
    }

    #if os(macOS)
    private var botaoDeAvancar: some View {
        saltar(10, simbolo: "goforward.10", rotulo: "Avançar 10 segundos".localized)
    }
    #endif

    private func saltar(_ segundos: TimeInterval, simbolo: String, rotulo: String) -> some View {
        Button { escuta.andar(segundos) } label: {
            Image(systemName: simbolo)
                .font(.system(size: Plataforma.comTeclado ? 17 : 20, weight: .medium))
                .foregroundStyle(OmuTema.texto)
                .frame(width: OmuTema.alvoDeToque, height: OmuTema.alvoDeToque)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        #if os(macOS)
        .help(rotulo)
        #endif
        .accessibilityLabel(rotulo)
    }

    private var linhaDoTempo: some View {
        LinhaDoTempo(escuta: escuta, notas: modelo.notas.lista, arrasto: $arrasto)
            .frame(minWidth: 60, maxWidth: .infinity)
            .frame(height: OmuTema.alvoDeToque)
    }

    /// Arrastar às cegas por duas horas de reunião não acha nada: aqui aparece
    /// quem fala e o que diz naquele ponto.
    private func espiada(_ instante: TimeInterval) -> some View {
        let fala = escuta.trechoFalado(em: instante)
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: OmuTema.Espaco.curto) {
                Text(FormatadorDeTempo.relogio(instante))
                    .font(OmuTema.Tipo.relogioGrande)
                    .monospacedDigit()
                    .foregroundStyle(OmuTema.texto)
                if let voz = fala?.voz {
                    Text(modelo.vozes.nome(de: voz))
                        .font(OmuTema.Tipo.apoio.weight(.semibold))
                        .foregroundStyle(voz.cor)
                }
            }
            if let fala {
                Text(fala.texto)
                    .font(OmuTema.Tipo.apoio)
                    .foregroundStyle(OmuTema.textoSecundario)
                    .lineLimit(2, reservesSpace: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, OmuTema.Espaco.medio)
        .padding(.top, OmuTema.Espaco.curto)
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
            Text(FormatadorDeTempo.relogio(arrasto ?? TimeInterval(escuta.segundo)))
                .font(OmuTema.Tipo.relogio.weight(.semibold))
                .foregroundStyle(OmuTema.texto)
            Text(FormatadorDeTempo.relogio(escuta.duracao))
                .font(OmuTema.Tipo.relogioMiudo)
                .foregroundStyle(OmuTema.textoSecundario)
        }
        .monospacedDigit()
        .fixedSize()
        // A linha do tempo já diz os dois.
        .accessibilityHidden(true)
    }
}

struct SeletorDeVelocidade: View {
    let escuta: EscutaDaConversa

    var body: some View {
        Menu {
            Picker("Velocidade", selection: Binding { escuta.velocidade } set: { escuta.definirVelocidade($0) }) {
                ForEach(EscutaDaConversa.velocidades, id: \.self) { Text(Self.rotulo($0)).tag($0) }
            }
        } label: {
            Text(Self.rotulo(escuta.velocidade))
                .font(OmuTema.Tipo.relogio.weight(.bold))
                .monospacedDigit()
                .foregroundStyle(OmuTema.destaqueEscuro)
                .lineLimit(1)
                .fixedSize()
                .frame(minWidth: OmuTema.alvoDeToque, minHeight: OmuTema.alvoDeToque)
                .contentShape(.rect)
        }
        #if os(macOS)
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        #endif
        .accessibilityLabel("Velocidade")
        .accessibilityValue(Self.falada(escuta.velocidade))
    }

    static func numero(_ valor: Float) -> String {
        Double(valor).formatted(.number.precision(.fractionLength(0...2)).locale(FormatadorDeTempo.locale))
    }

    static func rotulo(_ valor: Float) -> String { "\(numero(valor))×" }
    static func falada(_ valor: Float) -> String { valor == 1 ? "Normal".localized : "%@ vezes".localized(numero(valor)) }
}

#if os(macOS)
/// O alto-falante cala com um clique, e a régua só aparece com o ponteiro por perto.
private struct VolumeDoPlayer: View {
    let escuta: EscutaDaConversa
    @State private var comPonteiro = false
    /// Para o segundo clique devolver o som onde ele estava.
    @State private var antesDeCalar: Float = 1

    private var simbolo: String {
        switch escuta.volume {
        case 0: "speaker.slash.fill"
        case ..<0.5: "speaker.wave.1.fill"
        default: "speaker.wave.2.fill"
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            Button(action: alternar) {
                Image(systemName: simbolo)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(OmuTema.textoSecundario)
                    .frame(width: OmuTema.alvoDeToque, height: OmuTema.alvoDeToque)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .help("Volume: %@".localized(porcentagem))
            .accessibilityLabel("Volume".localized)
            .accessibilityValue(porcentagem)
            .accessibilityAdjustableAction { escuta.definirVolume(escuta.volume + ($0 == .increment ? 0.1 : -0.1)) }
            if comPonteiro {
                Slider(value: Binding { escuta.volume } set: { escuta.definirVolume($0) }, in: 0...1)
                    .controlSize(.mini)
                    .frame(width: 72)
                    .padding(.trailing, OmuTema.Espaco.curto)
                    .transition(.opacity)
                    .accessibilityHidden(true)
            }
        }
        .contentShape(.rect)
        .onHover { dentro in withAnimation(OmuTema.Movimento.rapido) { comPonteiro = dentro } }
        .rodaDoMouse { passos in escuta.definirVolume(escuta.volume + Float(passos) * 0.03) }
    }

    private var porcentagem: String {
        Double(escuta.volume).formatted(.percent.precision(.fractionLength(0)).locale(FormatadorDeTempo.locale))
    }

    private func alternar() {
        if escuta.volume > 0 {
            antesDeCalar = escuta.volume
            escuta.definirVolume(0)
        } else {
            escuta.definirVolume(antesDeCalar)
        }
    }
}
#endif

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
            "%@ de %@".localized(FormatadorDeTempo.falado(TimeInterval(escuta.segundo)), FormatadorDeTempo.falado(duracao))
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
                BarrasDaOnda(picos: picos).fill(OmuTema.textoSecundario.opacity(0.34))
                BarrasDaOnda(picos: picos).fill(OmuTema.destaqueEscuro)
                    .mask(alignment: .leading) { Rectangle().frame(width: largura * fracao) }
                ForEach(marcas, id: \.self) { marca in
                    Circle()
                        .fill(marca.critica ? OmuTema.aviso : OmuTema.destaque)
                        .frame(width: 5, height: 5)
                        .position(x: min(max(2.5, largura * marca.posicao), largura - 2.5), y: 3)
                }
                if arrastando {
                    Capsule()
                        .fill(OmuTema.texto)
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
