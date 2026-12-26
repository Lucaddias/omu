import Foundation
import MediaPlayer

/// O player na tela bloqueada, na Central de Controle, nos botões do fone e nas teclas de mídia do Mac.
@MainActor
public final class ControlesDoSistema {
    nonisolated static let salto: TimeInterval = 10
    static let velocidades: [Float] = [0.75, 1, 1.25, 1.5, 2]

    /// Os comandos são do sistema, um conjunto só para o app inteiro: quem ativa por último fica com eles.
    private static weak var atual: ControlesDoSistema?

    private let reprodutor: ReprodutorDeArquivo
    private var titulo = ""
    private var alvos: [(comando: MPRemoteCommand, alvo: Any)] = []

    public init(reprodutor: ReprodutorDeArquivo) {
        self.reprodutor = reprodutor
    }

    /// Pode ser chamado de novo para trocar o título.
    public func ativar(titulo: String) {
        self.titulo = titulo
        if Self.atual !== self {
            Self.atual?.desativar()
            Self.atual = self
            ligarComandos()
            // Uma ligação ou o fim do áudio mudam o player sem passar pela tela.
            reprodutor.aoMudarTransporte = { [weak self] in self?.atualizar() }
        }
        atualizar()
    }

    /// Chamado quando muda tocar/pausar, velocidade ou posição por salto. O relógio entre uma mudança e outra é
    /// do sistema, que o calcula pela velocidade.
    public func atualizar() {
        guard Self.atual === self else { return }
        let ritmo = Double(reprodutor.velocidade)
        MPNowPlayingInfoCenter.default().nowPlayingInfo = [
            MPMediaItemPropertyTitle: titulo,
            MPMediaItemPropertyArtist: "Ōmu",
            MPMediaItemPropertyPlaybackDuration: reprodutor.duracao,
            MPNowPlayingInfoPropertyMediaType: MPNowPlayingInfoMediaType.audio.rawValue,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: reprodutor.tempo,
            MPNowPlayingInfoPropertyPlaybackRate: reprodutor.tocando ? ritmo : 0.0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: ritmo,
        ]
        #if os(macOS)
        // No Mac o sistema não deduz do ritmo se está tocando.
        MPNowPlayingInfoCenter.default().playbackState = reprodutor.tocando ? .playing : .paused
        #endif
    }

    public func desativar() {
        guard Self.atual === self else { return }
        Self.atual = nil
        reprodutor.aoMudarTransporte = nil
        for (comando, alvo) in alvos {
            comando.removeTarget(alvo)
            comando.isEnabled = false
        }
        alvos = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        #if os(macOS)
        MPNowPlayingInfoCenter.default().playbackState = .stopped
        #endif
    }

    isolated deinit {
        desativar()
    }

    private func ligarComandos() {
        let central = MPRemoteCommandCenter.shared()
        central.skipForwardCommand.preferredIntervals = [NSNumber(value: Self.salto)]
        central.skipBackwardCommand.preferredIntervals = [NSNumber(value: Self.salto)]
        central.changePlaybackRateCommand.supportedPlaybackRates = Self.velocidades.map(NSNumber.init(value:))

        ligar(central.playCommand) { _ in .tocar }
        ligar(central.pauseCommand) { _ in .pausar }
        ligar(central.togglePlayPauseCommand) { _ in .alternar }
        ligar(central.skipForwardCommand) { .saltar(($0 as? MPSkipIntervalCommandEvent)?.interval ?? Self.salto) }
        ligar(central.skipBackwardCommand) { .saltar(-(($0 as? MPSkipIntervalCommandEvent)?.interval ?? Self.salto)) }
        ligar(central.changePlaybackPositionCommand) {
            ($0 as? MPChangePlaybackPositionCommandEvent).map { .irPara($0.positionTime) }
        }
        ligar(central.changePlaybackRateCommand) {
            ($0 as? MPChangePlaybackRateCommandEvent).map { .velocidade($0.playbackRate) }
        }
    }

    enum Pedido: Sendable, Equatable {
        case tocar, pausar, alternar
        case saltar(TimeInterval)
        case irPara(TimeInterval)
        case velocidade(Float)
    }

    private func ligar(
        _ comando: MPRemoteCommand, _ traduzir: @escaping @Sendable (MPRemoteCommandEvent) -> Pedido?
    ) {
        comando.isEnabled = true
        // O sistema não promete a thread em que chama. Traduz ali mesmo e atende na main.
        let alvo = comando.addTarget { @Sendable [weak self] evento in
            guard let pedido = traduzir(evento) else { return .commandFailed }
            Task { @MainActor in await self?.atender(pedido) }
            return .success
        }
        alvos.append((comando, alvo))
    }

    func atender(_ pedido: Pedido) async {
        // O toque chega numa thread e é atendido em outra: no meio do caminho a conversa pode ter saído de cena.
        guard Self.atual === self else { return }
        switch pedido {
        case .tocar: reprodutor.tocar()
        case .pausar: reprodutor.pausar()
        case .alternar: reprodutor.alternar()
        case .saltar(let segundos): await reprodutor.avancar(segundos)
        case .irPara(let segundo): await reprodutor.saltar(paraSegundo: segundo)
        case .velocidade(let valor): reprodutor.definirVelocidade(valor)
        }
        // Um pedido que não mudou nada (tocar o que já toca) ainda precisa de resposta na tela bloqueada.
        atualizar()
    }
}
