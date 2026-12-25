import AVFoundation
import MediaPlayer
import Speech
import Testing
@testable import PapagaioCore

/// Silêncio: os testes não podem tocar nada no alto-falante de quem está trabalhando.
private func silencio(_ segundos: Double) throws -> URL {
    let url = URL.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).wav")
    let arquivo = try AVAudioFile(forWriting: url, settings: FormatoAudio.microfoneWAV)
    let quadros = AVAudioFrameCount(segundos * FormatoAudio.taxaCanonica)
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: arquivo.processingFormat, frameCapacity: quadros))
    buffer.frameLength = quadros
    try arquivo.write(from: buffer)
    return url
}

@MainActor
private func player(_ segundos: Double = 60) async throws -> ReprodutorDeArquivo {
    let player = ReprodutorDeArquivo(audio: try silencio(segundos), trechos: [])
    player.volume = 0
    await player.preparar()
    return player
}

private func avisar(_ nome: Notification.Name, _ info: [String: Any]) {
    NotificationCenter.default.post(name: nome, object: nil, userInfo: info)
}

extension NucleoDeAudio {
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct PlayerNoSistemaTests {
    @Test("Ligação ou fone desconectado pausam onde estava; o resto não", arguments: [
        (AVAudioSession.interruptionNotification, AVAudioSessionInterruptionTypeKey,
         AVAudioSession.InterruptionType.began.rawValue, true),
        (AVAudioSession.interruptionNotification, AVAudioSessionInterruptionTypeKey,
         AVAudioSession.InterruptionType.ended.rawValue, false),
        (AVAudioSession.routeChangeNotification, AVAudioSessionRouteChangeReasonKey,
         AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue, true),
        (AVAudioSession.routeChangeNotification, AVAudioSessionRouteChangeReasonKey,
         AVAudioSession.RouteChangeReason.newDeviceAvailable.rawValue, false),
    ])
    func sistemaTomaOAudio(nome: Notification.Name, chave: String, valor: UInt, pausa: Bool) async throws {
        let player = try await player()
        await player.saltar(paraSegundo: 20)
        player.tocar()
        try #require(player.tocando)
        try await Task.sleep(for: .milliseconds(200))
        avisar(nome, [chave: valor])
        #expect(player.tocando != pausa && player.observando != pausa)
        #expect(player.tempo > 20)
        player.encerrar()

        // Depois de sair da tela, o player não responde mais ao sistema.
        avisar(nome, [chave: valor])
        #expect(!player.tocando)
    }

    @Test("No fim volta ao começo e não fica tocando")
    func fimDoAudio() async throws {
        let player = try await player(2)
        await player.saltar(paraSegundo: 1.7)
        player.tocar()
        for _ in 0..<40 where player.tocando { try await Task.sleep(for: .milliseconds(50)) }
        #expect(!player.tocando && !player.observando && player.tempo == 0)
    }

    @Test("Com uma gravação aberta o player não toca: ele calaria o microfone")
    func gravacaoAbertaVemPrimeiro() async throws {
        final class Mudo: GravadorDeAudio {
            weak var delegate: (any AVAudioRecorderDelegate)?
            var isRecording = false
            var currentTime: TimeInterval { 0 }
            func record() -> Bool { isRecording = true; return true }
            func pause() { isRecording = false }
            func stop() { isRecording = false }
            func updateMeters() {}
            func averagePower(forChannel channelNumber: Int) -> Float { -60 }
            func peakPower(forChannel channelNumber: Int) -> Float { -60 }
        }
        let sessao = SessaoGravacao(
            armazenamento: Armazenamento(raiz: URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)),
            aparelho: AparelhoDeCaptura(
                pedirPermissao: { true }, criarGravador: { _ in Mudo() }, ativarSessao: {}, desativarSessao: {},
                espacoLivre: { _ in nil }, intervaloDaVigia: .seconds(60)
            )
        )
        let player = try await player()
        try await sessao.iniciar()
        #expect(SessaoGravacao.aberta === sessao)
        player.tocar()
        #expect(!player.tocando)
        await sessao.pausar()
        player.tocar()
        #expect(!player.tocando)

        await sessao.descartar()
        player.tocar()
        #expect(player.tocando)
        player.encerrar()
    }

    @Test("A tela bloqueada mostra e comanda o player")
    func controlesDaTelaBloqueada() async throws {
        func info(_ chave: String) -> Any? { MPNowPlayingInfoCenter.default().nowPlayingInfo?[chave] }
        func numero(_ chave: String) -> Double? { info(chave) as? Double }
        let central = MPRemoteCommandCenter.shared()
        let player = try await player()
        let controles = ControlesDoSistema(reprodutor: player)

        controles.ativar(titulo: "Reunião")
        #expect(info(MPMediaItemPropertyTitle) as? String == "Reunião")
        #expect(numero(MPMediaItemPropertyPlaybackDuration) == 60)
        #expect(numero(MPNowPlayingInfoPropertyPlaybackRate) == 0)
        #expect(central.playCommand.isEnabled && central.changePlaybackPositionCommand.isEnabled)
        #expect(central.skipForwardCommand.preferredIntervals == [10])

        await controles.atender(.irPara(30))
        await controles.atender(.tocar)
        #expect(player.tocando && numero(MPNowPlayingInfoPropertyPlaybackRate) == 1)
        await controles.atender(.velocidade(1.5))
        #expect(player.velocidade == 1.5 && numero(MPNowPlayingInfoPropertyPlaybackRate) == 1.5)
        await controles.atender(.saltar(-10))
        #expect((20...21).contains(try #require(numero(MPNowPlayingInfoPropertyElapsedPlaybackTime))))
        // Quem pausa é a ligação, sem a tela participar.
        avisar(AVAudioSession.interruptionNotification, [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue,
        ])
        #expect(numero(MPNowPlayingInfoPropertyPlaybackRate) == 0)
        await controles.atender(.alternar)
        #expect(player.tocando)
        controles.ativar(titulo: "Reunião de segunda")
        #expect(info(MPMediaItemPropertyTitle) as? String == "Reunião de segunda")

        // Outra conversa assume os comandos; a primeira não os derruba ao sair.
        let outro = try await self.outroPlayer()
        let segundos = ControlesDoSistema(reprodutor: outro)
        segundos.ativar(titulo: "Outra")
        controles.desativar()
        #expect(info(MPMediaItemPropertyTitle) as? String == "Outra" && central.playCommand.isEnabled)
        player.pausar()
        #expect(info(MPMediaItemPropertyTitle) as? String == "Outra")
        segundos.desativar()
        #expect(MPNowPlayingInfoCenter.default().nowPlayingInfo == nil && !central.playCommand.isEnabled)
        player.encerrar()
        outro.encerrar()
    }

    private func outroPlayer() async throws -> ReprodutorDeArquivo { try await player(5) }
}
}

@Test("No iPhone as mensagens falam do aparelho, não do Mac")
func mensagensSemMac() {
    let casos: [ResultadoPreflight] = [
        .ramInsuficiente(instalada: 1, minima: 2), .ramInsuficiente(instalada: 1, minima: Preflight.ramMinima),
        .discoInsuficiente(livre: 1, minimo: 2), .termicoCritico, .pesosFaltando([]), .pronto,
    ]
    let nuvem = ResultadoPreflight.mensagemDeRAM(
        instalada: Preflight.ramMinimaNaNuvem, minima: Preflight.ramMinima, nuvemDisponivel: true
    )
    for mensagem in casos.map(\.mensagem) + [nuvem] { #expect(!mensagem.contains("Mac"), "\(mensagem)") }
}

@Test("A prévia ao vivo não pede permissão de fala: sem ela, só não acontece", .timeLimit(.minutes(1)))
func previaNaoPedePermissao() async throws {
    // O simulador não tem o reconhecimento novo nem permissão: é o caminho que abria o alerta.
    let antes = SFSpeechRecognizer.authorizationStatus()
    guard antes != .authorized else { return }
    try await TranscricaoApple.acompanhar(try silencio(1), locale: Locale(identifier: "pt_BR")) { _, _ in
        Issue.record("não havia o que transcrever")
    }
    #expect(SFSpeechRecognizer.authorizationStatus() == antes)
}
