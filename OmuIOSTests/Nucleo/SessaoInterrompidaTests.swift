import AVFoundation
import Testing
import UIKit
@testable import PapagaioCore

/// Grava um WAV de verdade, com o número da parte em todas as amostras, sem microfone.
@MainActor
private final class GravadorFalso: GravadorDeAudio {
    weak var delegate: (any AVAudioRecorderDelegate)?
    let url: URL
    let parte: Int16
    private(set) var isRecording = false
    private var gravado: TimeInterval = 0
    private var fechado = false

    init(url: URL, parte: Int16) {
        self.url = url
        self.parte = parte
    }

    /// Como no de verdade, só vale gravando.
    var currentTime: TimeInterval { isRecording ? gravado : 0 }
    func record() -> Bool {
        guard !fechado else { return false }
        isRecording = true
        return true
    }
    func pause() { isRecording = false }
    func stop() {
        guard !fechado else { return }
        (isRecording, fechado) = (false, true)
        let formato = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000, channels: 1, interleaved: true)!
        let quadros = AVAudioFrameCount(gravado * 16_000)
        guard let arquivo = try? AVAudioFile(
            forWriting: url, settings: formato.settings, commonFormat: .pcmFormatInt16, interleaved: true
        ), quadros > 0, let buffer = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: quadros) else { return }
        buffer.frameLength = quadros
        for i in 0..<Int(quadros) { buffer.int16ChannelData![0][i] = parte }
        try? arquivo.write(from: buffer)
    }
    func updateMeters() {}
    func averagePower(forChannel channelNumber: Int) -> Float { -20 }
    func peakPower(forChannel channelNumber: Int) -> Float { -10 }

    func passar(_ segundos: TimeInterval) { if isRecording { gravado += segundos } }
    /// O sistema cala o gravador, com ou sem aviso.
    func calar() { isRecording = false }
}

@MainActor
private final class Cenario {
    var gravadores: [GravadorFalso] = []
    var ativacoes = 0
    var microfoneOcupado = false
    var livre: Int64 = 1_000_000_000
    var demoraParaAtivar: Duration = .zero
    var avisos: [CapturaIOS.Interrupcao] = []
    var retomadasSozinhas = 0

    let armazenamento = Armazenamento(raiz: URL.temporaryDirectory.appendingPathComponent(UUID().uuidString))
    private(set) var sessao: SessaoGravacao!

    init() {
        sessao = SessaoGravacao(armazenamento: armazenamento, aparelho: AparelhoDeCaptura(
            pedirPermissao: { true },
            criarGravador: { [unowned self] url in
                let novo = GravadorFalso(url: url, parte: Int16(gravadores.count + 1))
                gravadores.append(novo)
                return novo
            },
            ativarSessao: { [unowned self] in
                try? await Task.sleep(for: demoraParaAtivar)
                if microfoneOcupado { throw CocoaError(.featureUnsupported) }
                ativacoes += 1
            },
            desativarSessao: {},
            espacoLivre: { [unowned self] _ in livre },
            intervaloDaVigia: .milliseconds(30)
        ))
        sessao.aoInterromper = { [unowned self] in avisos.append($0) }
        sessao.aoRetomarSozinha = { [unowned self] in retomadasSozinhas += 1 }
    }

    var pasta: URL { armazenamento.pastaDaGravacao(id: sessao.id) }
    var arquivos: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: pasta.path)) ?? []).sorted()
    }

    func gravando(_ segundos: TimeInterval) async throws {
        try await sessao.iniciar()
        try await passar(segundos)
    }

    /// Grava mais um pouco e espera o relógio da sessão perceber.
    func passar(_ segundos: TimeInterval) async throws {
        let meta = sessao.tempoDecorrido + segundos
        gravadores.last?.passar(segundos)
        try await ate { self.sessao.tempoDecorrido >= meta - 0.001 }
    }

    func ate(_ condicao: @MainActor () -> Bool, linha: SourceLocation = #_sourceLocation) async throws {
        for _ in 0..<300 where !condicao() { try await Task.sleep(for: .milliseconds(10)) }
        try #require(condicao(), sourceLocation: linha)
    }

    func ligacaoComeca() {
        gravadores.last?.calar()
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue,
        ])
    }

    func ligacaoTermina(podeVoltar: Bool) {
        NotificationCenter.default.post(name: AVAudioSession.interruptionNotification, object: nil, userInfo: [
            AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.ended.rawValue,
            AVAudioSessionInterruptionOptionKey:
                podeVoltar ? AVAudioSession.InterruptionOptions.shouldResume.rawValue : 0,
        ])
    }

    /// Que parte está em cada segundo do áudio final.
    func partesPorSegundo() throws -> [Int16] {
        let url = pasta.appendingPathComponent(Armazenamento.Nome.microfone)
        let arquivo = try AVAudioFile(forReading: url, commonFormat: .pcmFormatInt16, interleaved: true)
        let buffer = try #require(AVAudioPCMBuffer(
            pcmFormat: arquivo.processingFormat, frameCapacity: AVAudioFrameCount(arquivo.length)
        ))
        try arquivo.read(into: buffer)
        return stride(from: 8_000, to: Int(buffer.frameLength), by: 16_000).map { buffer.int16ChannelData![0][$0] }
    }
}

/// A sessão e o player ouvem as mesmas notificações do sistema: um teste por vez.
@Suite(.serialized)
enum NucleoDeAudio {}

extension NucleoDeAudio {
@MainActor
@Suite(.serialized, .timeLimit(.minutes(1)))
struct SessaoInterrompidaTests {
    @Test("Uma ligação fecha o arquivo, avisa e a gravação volta sozinha na mesma conversa")
    func ligacaoVoltaSozinha() async throws {
        let c = Cenario()
        try await c.gravando(5)
        c.ligacaoComeca()

        #expect(c.avisos == [.ligacaoOuOutroApp])
        #expect(c.sessao.interrompida)
        #expect(c.sessao.tempoDecorrido == 5)
        // Já está inteiro em disco: nem o app ser encerrado agora perderia o áudio.
        let microfone = c.pasta.appendingPathComponent(Armazenamento.Nome.microfone)
        #expect(SessaoGravacao.duracaoDoMicrofone(em: microfone) == 5)

        // O tempo da ligação não entra na conta.
        try await Task.sleep(for: .milliseconds(200))
        #expect(c.sessao.tempoDecorrido == 5)

        c.ligacaoTermina(podeVoltar: true)
        try await c.ate { c.retomadasSozinhas == 1 }
        #expect(!c.sessao.interrompida)
        #expect(c.sessao.tempoDecorrido == 5)
        try await c.passar(3)
        #expect(c.sessao.tempoDecorrido == 8)

        let resultado = await c.sessao.parar()
        #expect(resultado.duracao == 8)
        #expect(resultado.avisos == [CapturaIOS.Interrupcao.ligacaoOuOutroApp.avisoNoFim])
        #expect(c.arquivos == [Armazenamento.Nome.microfone])
        #expect(try c.partesPorSegundo() == [1, 1, 1, 1, 1, 2, 2, 2])
        #expect(c.avisos.count == 1)
    }

    @Test("Sem a recomendação do sistema, espera a pessoa; com o microfone ocupado, dá para tentar de novo")
    func ligacaoEsperaAPessoa() async throws {
        let c = Cenario()
        try await c.gravando(4)
        c.ligacaoComeca()
        c.ligacaoTermina(podeVoltar: false)
        try await Task.sleep(for: .milliseconds(150))
        #expect(c.gravadores.count == 1 && c.retomadasSozinhas == 0)

        c.microfoneOcupado = true
        #expect(await !c.sessao.retomarDepoisDaInterrupcao())
        #expect(c.sessao.interrompida && c.arquivos == [Armazenamento.Nome.microfone])

        c.microfoneOcupado = false
        #expect(await c.sessao.retomarDepoisDaInterrupcao())
        #expect(!c.sessao.interrompida)
        try await c.passar(2)
        #expect(await c.sessao.parar().duracao == 6)
        #expect(c.retomadasSozinhas == 0)
    }

    @Test("Parar durante a ligação entrega o que existe; várias ligações somam sem buraco nem repetição")
    func pararDuranteALigacao() async throws {
        let c = Cenario()
        try await c.gravando(2)
        for _ in 0..<2 {
            c.ligacaoComeca()
            #expect(await c.sessao.retomarDepoisDaInterrupcao())
            try await c.passar(1)
        }
        c.ligacaoComeca()

        let resultado = await c.sessao.parar()
        #expect(resultado.duracao == 4 && resultado.bytesMixagem > 4 * 32_000)
        #expect(try c.partesPorSegundo() == [1, 1, 2, 3])
        #expect(c.arquivos == [Armazenamento.Nome.microfone])
        #expect(resultado.avisos.count == 1)
        // Depois de concluída, nada mais mexe nela.
        c.ligacaoTermina(podeVoltar: true)
        try await Task.sleep(for: .milliseconds(100))
        #expect(c.gravadores.count == 3)
    }

    @Test("Descartar durante a ligação apaga tudo")
    func descartarDuranteALigacao() async throws {
        let c = Cenario()
        try await c.gravando(2)
        c.ligacaoComeca()
        await c.sessao.descartar()
        #expect(!FileManager.default.fileExists(atPath: c.pasta.path))
    }

    @Test("Pausa simples continua no mesmo arquivo, reativando o áudio")
    func pausaSimples() async throws {
        let c = Cenario()
        try await c.gravando(3)
        await c.sessao.pausar()
        #expect(c.sessao.tempoDecorrido == 3)
        await c.sessao.continuar()
        #expect(c.ativacoes == 2 && c.gravadores.count == 1)
        try await c.passar(2)
        #expect(await c.sessao.parar().duracao == 5)
    }

    @Test("Ligação durante uma pausa da pessoa não avisa nem retoma; continuar emenda numa parte nova")
    func ligacaoDuranteAPausa() async throws {
        let c = Cenario()
        try await c.gravando(3)
        await c.sessao.pausar()
        c.ligacaoComeca()
        c.ligacaoTermina(podeVoltar: true)
        try await Task.sleep(for: .milliseconds(150))
        #expect(c.avisos.isEmpty && c.gravadores.count == 1 && !c.sessao.interrompida)

        await c.sessao.continuar()
        #expect(c.gravadores.count == 2)
        try await c.passar(2)
        #expect(await c.sessao.parar().duracao == 5)
        #expect(try c.partesPorSegundo() == [1, 1, 1, 2, 2])
    }

    @Test("Pausada em segundo plano, a gravação é fechada antes de o app poder ser suspenso")
    func pausaEmSegundoPlano() async throws {
        let c = Cenario()
        try await c.gravando(3)
        await c.sessao.pausar()
        NotificationCenter.default.post(name: UIApplication.didEnterBackgroundNotification, object: nil)
        let microfone = c.pasta.appendingPathComponent(Armazenamento.Nome.microfone)
        #expect(SessaoGravacao.duracaoDoMicrofone(em: microfone) == 3)
        await c.sessao.continuar()
        try await c.passar(1)
        #expect(await c.sessao.parar().duracao == 4)
    }

    @Test("Continuar com o microfone ocupado vira interrupção, avisada depois de quem chamou voltar")
    func continuarComMicrofoneOcupado() async throws {
        let c = Cenario()
        try await c.gravando(3)
        await c.sessao.pausar()
        c.microfoneOcupado = true
        await c.sessao.continuar()
        #expect(c.avisos.isEmpty, "quem chamou marca \"gravando\" ao voltar e apagaria o aviso")
        try await c.ate { c.avisos == [.ligacaoOuOutroApp] }
        #expect(c.sessao.interrompida && c.sessao.tempoDecorrido == 3)

        c.microfoneOcupado = false
        #expect(await c.sessao.retomarDepoisDaInterrupcao())
        #expect(await c.sessao.parar().duracao == 3)
    }

    @Test("Serviço de áudio reiniciado: avisa e reabre na hora")
    func servicoReiniciado() async throws {
        let c = Cenario()
        try await c.gravando(2)
        NotificationCenter.default.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        try await c.ate { c.retomadasSozinhas == 1 }
        #expect(c.avisos == [.servicoDeAudioReiniciado])
        try await c.passar(1)
        #expect(await c.sessao.parar().duracao == 3)
    }

    @Test("Gravador que morre calado é percebido, e não fica \"gravando\" para sempre")
    func gravadorMorreCalado() async throws {
        let c = Cenario()
        try await c.gravando(2)
        c.gravadores[0].calar()
        try await c.ate { c.retomadasSozinhas == 1 }
        #expect(c.avisos == [.microfoneIndisponivel] && c.gravadores.count == 2)
        try await c.passar(1)
        #expect(await c.sessao.parar().duracao == 3)
    }

    @Test("Sem espaço não começa; sem espaço no meio para guardando o que tem, e volta quando couber")
    func discoCheio() async throws {
        let c = Cenario()
        c.livre = 99_000_000
        await #expect { try await c.sessao.iniciar() } throws: {
            if case ErroCaptura.semEspaco = $0 { true } else { false }
        }
        #expect(!FileManager.default.fileExists(atPath: c.pasta.path) && c.ativacoes == 0)

        c.livre = 100_000_000
        try await c.gravando(2)
        c.livre = 19_000_000
        try await c.ate { c.avisos == [.semEspaco] }
        #expect(c.sessao.tempoDecorrido == 2)
        #expect(await !c.sessao.retomarDepoisDaInterrupcao())
        c.livre = 500_000_000
        #expect(await c.sessao.retomarDepoisDaInterrupcao())
        try await c.passar(1)
        let resultado = await c.sessao.parar()
        #expect(resultado.duracao == 3 && resultado.avisos == [CapturaIOS.Interrupcao.semEspaco.avisoNoFim])
    }

    @Test("Retomar sem espaço troca o motivo mostrado")
    func retomarSemEspaco() async throws {
        let c = Cenario()
        try await c.gravando(2)
        c.ligacaoComeca()
        c.livre = 1_000
        #expect(await !c.sessao.retomarDepoisDaInterrupcao())
        try await c.ate { c.avisos == [.ligacaoOuOutroApp, .semEspaco] }
        #expect(await c.sessao.parar().duracao == 2)
    }

    @Test("Outra ligação no meio da retomada a cancela, sem deixar arquivo para trás")
    func ligacaoNoMeioDaRetomada() async throws {
        let c = Cenario()
        try await c.gravando(2)
        c.ligacaoComeca()
        c.demoraParaAtivar = .milliseconds(150)
        c.ligacaoTermina(podeVoltar: true)
        try await Task.sleep(for: .milliseconds(50))
        c.ligacaoComeca()
        try await Task.sleep(for: .milliseconds(300))
        #expect(c.retomadasSozinhas == 0 && c.sessao.interrompida)
        #expect(c.arquivos == [Armazenamento.Nome.microfone])

        c.ligacaoTermina(podeVoltar: true)
        try await c.ate { c.retomadasSozinhas == 1 }
        #expect(await c.sessao.parar().duracao == 2)
    }

    @Test("Concluir no meio da retomada espera por ela e não perde nada")
    func concluirNoMeioDaRetomada() async throws {
        let c = Cenario()
        try await c.gravando(2)
        c.ligacaoComeca()
        c.demoraParaAtivar = .milliseconds(100)
        c.ligacaoTermina(podeVoltar: true)
        try await Task.sleep(for: .milliseconds(30))
        #expect(await c.sessao.parar().duracao == 2)
        #expect(c.arquivos == [Armazenamento.Nome.microfone] && c.retomadasSozinhas == 0)
    }

    @Test("Retomada recusada em segundo plano é refeita quando o app volta")
    func retomadaQuandoOAppVolta() async throws {
        let c = Cenario()
        try await c.gravando(2)
        c.ligacaoComeca()
        c.microfoneOcupado = true
        c.ligacaoTermina(podeVoltar: true)
        try await Task.sleep(for: .milliseconds(100))
        #expect(c.retomadasSozinhas == 0)
        c.microfoneOcupado = false
        NotificationCenter.default.post(name: UIApplication.didBecomeActiveNotification, object: nil)
        try await c.ate { c.retomadasSozinhas == 1 }
        #expect(await c.sessao.parar().duracao == 2)
    }

    @Test("Cada aviso do sistema vira o fato certo")
    func traducaoDosAvisos() {
        func fato(_ info: [String: Any]) -> RegraDaInterrupcao.Fato? {
            .init(interrupcao: Notification(name: AVAudioSession.interruptionNotification, userInfo: info))
        }
        func comecou(_ motivo: AVAudioSession.InterruptionReason?) -> RegraDaInterrupcao.Fato? {
            var info: [String: Any] = [AVAudioSessionInterruptionTypeKey: AVAudioSession.InterruptionType.began.rawValue]
            info[AVAudioSessionInterruptionReasonKey] = motivo?.rawValue
            return fato(info)
        }
        #expect(comecou(nil) == .microfoneTomado(.ligacaoOuOutroApp))
        #expect(comecou(.default) == .microfoneTomado(.ligacaoOuOutroApp))
        #expect(comecou(.builtInMicMuted) == .microfoneTomado(.microfoneIndisponivel))
        #expect(comecou(.routeDisconnected) == .fonePerdido)
        let terminou = AVAudioSession.InterruptionType.ended.rawValue
        #expect(fato([AVAudioSessionInterruptionTypeKey: terminou]) == .microfoneDevolvido(podeVoltar: false))
        #expect(fato([
            AVAudioSessionInterruptionTypeKey: terminou,
            AVAudioSessionInterruptionOptionKey: AVAudioSession.InterruptionOptions.shouldResume.rawValue,
        ]) == .microfoneDevolvido(podeVoltar: true))
        #expect(fato([:]) == nil)
    }
}
}
