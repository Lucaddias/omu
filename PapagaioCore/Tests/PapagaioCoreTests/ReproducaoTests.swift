import AVFoundation
import Foundation
import Testing
@testable import PapagaioCore

// O clique e a fluidez do acompanhamento precisam ser verificados no app.

// MARK: - Navegação (sem áudio)

private let trechosDeExemplo: [Trecho] = [
    Trecho(start: 0, end: 5, texto: "primeiro", speaker: Speaker.eu),
    Trecho(start: 5, end: 10, texto: "segundo", speaker: Speaker.interlocutor),
    // Buraco de 2 s: silêncio entre trechos.
    Trecho(start: 12, end: 20, texto: "terceiro", speaker: Speaker.eu),
]

@Test("Lista vazia e tempo antes do primeiro trecho não destacam nada")
func navegacaoSemDestaque() {
    #expect(NavegacaoPorTrecho.indiceAtivo(em: 3, trechos: []) == nil)

    let comSilencioInicial = [Trecho(start: 4.2, end: 9, texto: "fala")]
    #expect(NavegacaoPorTrecho.indiceAtivo(em: 0, trechos: comSilencioInicial) == nil)
    #expect(NavegacaoPorTrecho.indiceAtivo(em: 4.19, trechos: comSilencioInicial) == nil)
    #expect(NavegacaoPorTrecho.indiceAtivo(em: 4.2, trechos: comSilencioInicial) == 0)
}

@Test("O destaque acompanha o tempo, inclusive na borda de cada trecho")
func navegacaoAcompanha() {
    #expect(NavegacaoPorTrecho.indiceAtivo(em: 0, trechos: trechosDeExemplo) == 0)
    #expect(NavegacaoPorTrecho.indiceAtivo(em: 4.99, trechos: trechosDeExemplo) == 0)
    #expect(NavegacaoPorTrecho.indiceAtivo(em: 5, trechos: trechosDeExemplo) == 1)
    #expect(NavegacaoPorTrecho.indiceAtivo(em: 12.5, trechos: trechosDeExemplo) == 2)
    #expect(NavegacaoPorTrecho.trechoAtivo(em: 12.5, trechos: trechosDeExemplo)?.texto == "terceiro")
}

@Test("Silêncio entre trechos mantém o destaque no que acabou de tocar")
func navegacaoNoSilencio() {
    // 10 s → 12 s é buraco. Sumir com o destaque aqui pareceria defeito.
    #expect(NavegacaoPorTrecho.indiceAtivo(em: 11, trechos: trechosDeExemplo) == 1)
    // Depois do fim do último, o destaque fica no último.
    #expect(NavegacaoPorTrecho.indiceAtivo(em: 99, trechos: trechosDeExemplo) == 2)
}

// MARK: - Navegação por palavra

private let palavrasDeExemplo: [Palavra] = [
    Palavra(start: 0.0, end: 0.3, texto: "olá"),
    Palavra(start: 0.4, end: 0.7, texto: "mundo"),
    // Pausa de 1,3 s: silêncio entre palavras do mesmo trecho.
    Palavra(start: 2.0, end: 2.4, texto: "tudo"),
    Palavra(start: 2.5, end: 2.9, texto: "bem"),
]

@Test("A palavra ativa segue o tempo dentro do trecho, na borda de cada uma")
func palavraAcompanha() {
    #expect(NavegacaoPorPalavra.indiceAtivo(em: 0, palavras: palavrasDeExemplo) == 0)
    #expect(NavegacaoPorPalavra.indiceAtivo(em: 0.39, palavras: palavrasDeExemplo) == 0)
    #expect(NavegacaoPorPalavra.indiceAtivo(em: 0.4, palavras: palavrasDeExemplo) == 1)
    #expect(NavegacaoPorPalavra.indiceAtivo(em: 1.9, palavras: palavrasDeExemplo) == 1)
    #expect(NavegacaoPorPalavra.indiceAtivo(em: 2.0, palavras: palavrasDeExemplo) == 2)
}

@Test("Sem palavras ou antes da primeira não há destaque")
func palavraSemDestaque() {
    #expect(NavegacaoPorPalavra.indiceAtivo(em: -1, palavras: palavrasDeExemplo) == nil)
    #expect(NavegacaoPorPalavra.indiceAtivo(em: 0, palavras: []) == nil)
}

// MARK: - Player com áudio real

/// Gera um `.m4a` no mesmo formato de arquivamento da captura (AAC 16 kHz mono).
private func gerarM4A(segundos: Double, em pasta: URL) throws -> URL {
    let destino = pasta.appendingPathComponent("gravacao.m4a")
    let formato = FormatoAudio.canonico
    let taxa = FormatoAudio.taxaCanonica

    // O `AVAudioFile` de escrita só finaliza o arquivo no `deinit` — ler com ele vivo devolve arquivo
    // truncado, sem erro.
    do {
        let arquivo = try AVAudioFile(forWriting: destino, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: FormatoAudio.taxaCanonica,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 48_000,
        ])
        let porBloco = AVAudioFrameCount(taxa)  // 1 s por bloco
        var escritos = 0.0
        while escritos < segundos {
            let buffer = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: porBloco)!
            buffer.frameLength = porBloco
            let canal = buffer.floatChannelData![0]
            let hertz = 220.0 + 40.0 * escritos
            for quadro in 0..<Int(porBloco) {
                let fase = 2 * Double.pi * hertz * Double(quadro) / taxa
                canal[quadro] = Float(0.2 * sin(fase))
            }
            try arquivo.write(from: buffer)
            escritos += 1
        }
    }
    return destino
}

/// Um tom no formato em que o app grava: WAV de 16 bits, 16 kHz, mono.
private func gerarWAV(segundos: Double, em pasta: URL) throws -> URL {
    let destino = pasta.appendingPathComponent("microfone.wav")
    let taxa = FormatoAudio.taxaCanonica
    let quadros = AVAudioFrameCount(segundos * taxa)
    let arquivo = try AVAudioFile(forWriting: destino, settings: [
        AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: taxa, AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
    ])
    let buffer = AVAudioPCMBuffer(pcmFormat: arquivo.processingFormat, frameCapacity: quadros)!
    buffer.frameLength = quadros
    for quadro in 0..<Int(quadros) {
        buffer.floatChannelData![0][quadro] = Float(0.2 * sin(2 * Double.pi * 220 * Double(quadro) / taxa))
    }
    try arquivo.write(from: buffer)
    return destino
}

/// Quantas vezes o SwiftUI redesenharia quem lê um valor.
@MainActor
private final class ContadorDeAvisos {
    private(set) var avisos = 0
    private let ler: @MainActor () -> Void

    init(_ ler: @escaping @MainActor () -> Void) {
        self.ler = ler
        observar()
    }

    private func observar() {
        withObservationTracking(ler) { [weak self] in
            MainActor.assumeIsolated { self?.avisos += 1 }
            Task { @MainActor in self?.observar() }
        }
    }
}

@MainActor
@Suite(.serialized)
struct TestesDoPlayer {
    @Test("Salto pousa no início do trecho, inclusive no último", .timeLimit(.minutes(1)))
    func saltoPousaNoTrecho() async throws {
        let pasta = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }

        let audio = try gerarM4A(segundos: 20, em: pasta)
        let player = ReprodutorDeArquivo(audio: audio, trechos: trechosDeExemplo)
        await player.preparar()
        #expect(abs(player.duracao - 20) < 0.5, "duração lida: \(player.duracao)")

        // Os três cliques do teste do passo — o terceiro é o último trecho.
        for indice in [0, 1, 2] {
            let trecho = trechosDeExemplo[indice]
            await player.saltar(para: trecho)
            #expect(abs(player.tempo - trecho.start) < 0.15,
                    "trecho \(indice): pediu \(trecho.start) s, pousou em \(player.tempo) s")
            #expect(player.indiceAtivo == indice)
        }

        await player.tocar(aPartirDe: trechosDeExemplo[1])
        #expect(player.tocando)
        #expect(abs(player.tempo - trechosDeExemplo[1].start) < 0.15)
        player.pausar()
    }

    @Test("Tocar publica o tempo pelo observador periódico", .timeLimit(.minutes(1)))
    func observadorPublicaTempo() async throws {
        let pasta = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }

        let audio = try gerarM4A(segundos: 20, em: pasta)
        let player = ReprodutorDeArquivo(audio: audio, trechos: trechosDeExemplo)
        await player.preparar()

        await player.saltar(paraSegundo: 4.6)
        #expect(player.indiceAtivo == 0)

        player.tocar()
        #expect(player.tocando)

        // Esperar um período fixo de 900 ms tornava o teste dependente do agendamento da máquina, não do
        // observador. O critério real é a posição atravessar a fronteira do segundo trecho.
        for _ in 0..<30 where player.tempo <= 5.0 {
            try await Task.sleep(for: .milliseconds(100))
        }

        // Cruzou a fronteira do trecho seguinte dentro de 3 s.
        #expect(player.tempo > 5.0, "tempo depois de até 3 s tocando: \(player.tempo)")
        #expect(player.indiceAtivo == 1)

        player.pausar()
        #expect(!player.tocando)
        let parado = player.tempo
        try await Task.sleep(for: .milliseconds(300))
        // Uma última chamada do observador ainda chega com o tempo em que o player parou — medido em ~31
        // ms além do `pausar()`.
        #expect(player.tempo - parado < 0.1,
                "andou \(player.tempo - parado) s depois do pausar")
    }

    @Test("encerrar() não deixa observador vivo", .timeLimit(.minutes(1)))
    func encerrarRemoveObservador() async throws {
        let pasta = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }

        let audio = try gerarM4A(segundos: 5, em: pasta)
        let player = ReprodutorDeArquivo(audio: audio, trechos: trechosDeExemplo)
        await player.preparar()

        player.tocar()
        #expect(player.observando)
        try await Task.sleep(for: .milliseconds(300))
        player.encerrar()

        #expect(!player.observando)
        #expect(!player.tocando)

        // Depois de encerrado, nada mais publica tempo.
        let ultimo = player.tempo
        try await Task.sleep(for: .milliseconds(400))
        #expect(player.tempo == ultimo, "o observador continuou publicando depois do encerrar()")

        // Encerrar duas vezes não pode explodir — `onDisappear` pode repetir.
        player.encerrar()
    }

    @Test("O observador só vive enquanto toca, e o fim do áudio volta ao começo", .timeLimit(.minutes(1)))
    func observadorSoTocando() async throws {
        let pasta = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }

        // Um tique bem mais curto que a folga com que o áudio é agendado: o player não pode se dar por parado
        // antes de o som começar.
        let player = ReprodutorDeArquivo(audio: try gerarM4A(segundos: 3, em: pasta), trechos: [], intervalo: 0.005)
        var transportes = 0
        player.aoMudarTransporte = { transportes += 1 }
        player.volume = 0
        await player.preparar()
        #expect(!player.observando, "parado não acorda a main")

        player.tocar()
        try await Task.sleep(for: .milliseconds(200))
        #expect(player.observando && player.tocando && player.tempo > 0)
        player.pausar()
        #expect(!player.observando && !player.tocando)
        #expect(transportes == 2)
        player.pausar()
        #expect(transportes == 2, "pausar o que já está parado não é mudança")

        await player.saltar(paraSegundo: player.duracao - 0.3)
        player.tocar()
        for _ in 0..<40 where player.tocando { try await Task.sleep(for: .milliseconds(100)) }
        #expect(!player.tocando && !player.observando)
        #expect(player.tempo == 0)
        #expect(transportes == 5)

        // E toca de novo do começo.
        player.tocar()
        #expect(player.tocando)
        player.encerrar()
    }

    @Test("Quem observa o player só é avisado do que mudou", .timeLimit(.minutes(1)))
    func semAvisoRepetido() async throws {
        let pasta = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }
        // Fala longa e sem palavras: o destaque é o mesmo do começo ao fim.
        let player = ReprodutorDeArquivo(
            audio: try gerarM4A(segundos: 5, em: pasta), trechos: [Trecho(start: 0, end: 5, texto: "a")], intervalo: 0.02
        )
        player.volume = 0
        await player.preparar()

        let tempo = ContadorDeAvisos { _ = player.tempo }
        let palavra = ContadorDeAvisos { _ = player.indiceDePalavraAtiva }
        let tocando = ContadorDeAvisos { _ = player.tocando }

        await player.saltar(paraSegundo: 0)
        player.pausar()
        try await Task.sleep(for: .milliseconds(50))
        #expect(tempo.avisos == 0 && tocando.avisos == 0)

        player.tocar()
        try await Task.sleep(for: .milliseconds(400))
        #expect(tempo.avisos > 3)
        #expect(palavra.avisos == 0)
        #expect(tocando.avisos == 1)
        player.encerrar()
    }

    @Test("Com dois canais, a conversa só acaba quando os dois acabam", .timeLimit(.minutes(1)))
    func canaisDeTamanhosDiferentes() async throws {
        let pasta = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let outra = pasta.appendingPathComponent("sistema")
        try FileManager.default.createDirectory(at: outra, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }
        let player = ReprodutorDeArquivo(
            audio: try gerarM4A(segundos: 1, em: pasta), trechos: [], secundario: try gerarM4A(segundos: 3, em: outra)
        )
        player.volume = 0
        await player.preparar()
        #expect(player.duracao > 2.5)
        player.tocar()
        try await Task.sleep(for: .milliseconds(1_700))
        #expect(player.tocando && player.tempo > 1.2, "parou em \(player.tempo)")

        // Pausar depois que o canal mais curto acabou não leva o cursor de volta, e retomar segue dali.
        let ponto = player.tempo
        player.pausar()
        #expect(!player.tocando && player.tempo >= ponto && player.tempo < ponto + 0.4)
        player.tocar()
        try await Task.sleep(for: .milliseconds(500))
        #expect(player.tocando && player.tempo > ponto + 0.2, "retomou em \(player.tempo)")

        // Voltar a um ponto em que os dois ainda falam segue tocando dali.
        await player.saltar(paraSegundo: 0.2)
        try await Task.sleep(for: .milliseconds(400))
        #expect(player.tocando && player.tempo > 0.4 && player.tempo < 1, "voltou para \(player.tempo)")
        player.encerrar()
    }

    /// Posto no próprio fim enquanto toca, o `AVAudioPlayer` para se o arquivo é M4A e recomeça do zero se é
    /// WAV, que é como o app grava.
    @Test("Avançar além do fim enquanto toca acaba a conversa, em vez de recomeçar", .timeLimit(.minutes(1)),
          arguments: [[4.0], [4.0, 3.0], [3.0, 4.0]])
    func saltoAlemDoFimTocando(canais: [Double]) async throws {
        let pasta = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let outra = pasta.appendingPathComponent("sistema")
        try FileManager.default.createDirectory(at: outra, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }
        let player = ReprodutorDeArquivo(
            audio: try gerarWAV(segundos: canais[0], em: pasta), trechos: [],
            secundario: canais.count > 1 ? try gerarWAV(segundos: canais[1], em: outra) : nil
        )
        player.volume = 0
        await player.preparar()
        player.tocar()
        try await Task.sleep(for: .milliseconds(200))

        // Um ponto em que só o canal mais comprido ainda fala: o outro não volta por cima dele.
        let ponto = player.duracao - 0.7
        await player.saltar(paraSegundo: ponto)
        try await Task.sleep(for: .milliseconds(250))
        #expect(player.tocando && player.tempo > ponto, "foi parar em \(player.tempo)")
        for _ in 0..<12 where player.tocando { try await Task.sleep(for: .milliseconds(100)) }
        #expect(!player.tocando && player.tempo == 0, "seguiu tocando em \(player.tempo)")

        player.tocar()
        try await Task.sleep(for: .milliseconds(200))
        await player.avancar(60)
        for _ in 0..<6 where player.tocando { try await Task.sleep(for: .milliseconds(100)) }
        #expect(!player.tocando && player.tempo == 0, "recomeçou e está em \(player.tempo)")

        // Parado, o cursor vai mesmo até o fim.
        await player.avancar(60)
        #expect(player.tempo == player.duracao)
        player.encerrar()
    }

    @Test("indiceDePalavraAtiva acompanha o trecho ativo e os seeks", .timeLimit(.minutes(1)))
    func palavraAtivaNoPlayer() async throws {
        let pasta = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: pasta) }

        let audio = try gerarM4A(segundos: 20, em: pasta)
        let trechos = [
            Trecho(start: 0, end: 10, texto: "a", palavras: [
                Palavra(start: 0, end: 4, texto: "marco"),
                Palavra(start: 4, end: 8, texto: "final"),
                Palavra(start: 8, end: 10, texto: "bom"),
            ]),
            Trecho(start: 10, end: 20, texto: "b", palavras: [
                Palavra(start: 10, end: 15, texto: "depois"),
                Palavra(start: 15, end: 20, texto: "tudo"),
            ]),
        ]
        let player = ReprodutorDeArquivo(audio: audio, trechos: trechos)
        await player.preparar()

        // Seek vai e volta no mesmo trecho: a binária re-sincroniza o cursor.
        await player.saltar(paraSegundo: 4.5)
        #expect(player.indiceDePalavraAtiva == 1)
        await player.saltar(paraSegundo: 1)
        #expect(player.indiceDePalavraAtiva == 0)
        await player.saltar(paraSegundo: 9)
        #expect(player.indiceDePalavraAtiva == 2)

        // Cruza a fronteira do trecho: o cursor muda de lista.
        await player.saltar(paraSegundo: 16)
        #expect(player.indiceDePalavraAtiva == 1)

        // Trocar a transcrição (chegou depois de a tela abrir) zera o cursor; o próximo seek recalcula na
        // lista nova.
        player.trechos = [
            Trecho(start: 0, end: 20, texto: "novo", palavras: [
                Palavra(start: 0, end: 20, texto: "reescrito"),
            ]),
        ]
        #expect(player.indiceDePalavraAtiva == nil)
        await player.saltar(paraSegundo: 5)
        #expect(player.indiceDePalavraAtiva == 0)

        // Trecho sem palavras (legado): fica `nil`, sem crashar.
        player.trechos = [Trecho(start: 0, end: 20, texto: "legado")]
        #expect(player.indiceDePalavraAtiva == nil)
        player.encerrar()
    }
}
