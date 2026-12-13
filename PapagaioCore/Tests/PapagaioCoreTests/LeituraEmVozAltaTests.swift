import AVFoundation
import Foundation
import Testing
@testable import PapagaioCore

// Leitura em voz alta sem tocar som: o estado é verificado com um sintetizador
// de teste, e a voz real do sistema só sintetiza em memória (`write`), nunca
// pelo alto-falante. Nenhum teste baixa voz: os que precisam de uma voz pt
// instalada ficam desligados quando ela não existe.

private let vozPortuguesaInstalada = AVSpeechSynthesisVoice.speechVoices()
    .contains { $0.language.lowercased().hasPrefix("pt") }

private let trechosEmPortugues = [
    Trecho(start: 0, end: 3, texto: "Olá, tudo bem? Vamos revisar o projeto hoje.", speaker: Speaker.eu),
    Trecho(start: 3, end: 4, texto: "   ", speaker: Speaker.interlocutor),
    Trecho(start: 4, end: 8, texto: "Combinado, eu levo as anotações da reunião.", speaker: Speaker.interlocutor),
]

/// Guarda as falas e devolve os callbacks como o `AVSpeechSynthesizer`:
/// parar cancela as que ainda estavam na fila.
private final class SintetizadorDeTeste: SintetizadorDeFala {
    weak var delegate: (any AVSpeechSynthesizerDelegate)?
    private(set) var faladas: [AVSpeechUtterance] = []
    private(set) var paradas = 0
    private var fila: [AVSpeechUtterance] = []
    private let sistema = AVSpeechSynthesizer()

    func speak(_ utterance: AVSpeechUtterance) {
        faladas.append(utterance)
        fila.append(utterance)
    }

    func stopSpeaking(at boundary: AVSpeechBoundary) -> Bool {
        paradas += 1
        let canceladas = fila
        fila.removeAll()
        for fala in canceladas { delegate?.speechSynthesizer?(sistema, didCancel: fala) }
        return !canceladas.isEmpty
    }

    func terminarProxima() {
        guard !fila.isEmpty else { return }
        delegate?.speechSynthesizer?(sistema, didFinish: fila.removeFirst())
    }
}

/// Deixa rodar as `Task { @MainActor }` dos callbacks do delegate.
@MainActor
private func escoarCallbacks() async {
    for _ in 0..<20 { await Task.yield() }
}

// MARK: - Voz

@Test("Texto em português num sistema em inglês usa a voz portuguesa da região")
func vozSegueOIdiomaDoTexto() {
    let instaladas = ["en-US", "pt-PT", "pt-BR", "en-GB"]
    #expect(LeituraEmVozAlta.idiomaDaVoz(
        idioma: nil, detectado: "pt", sistema: "en-US", regiao: "BR", instaladas: instaladas) == "pt-BR")
    #expect(LeituraEmVozAlta.idiomaDaVoz(
        idioma: nil, detectado: "pt", sistema: "en-US", regiao: "PT", instaladas: instaladas) == "pt-PT")
    // Sem voz da região, qualquer voz do idioma é melhor que a pronúncia errada.
    #expect(LeituraEmVozAlta.idiomaDaVoz(
        idioma: nil, detectado: "pt", sistema: "en-US", regiao: "US", instaladas: instaladas) == "pt-PT")
}

@Test("Idioma do sistema, pedido explícito e falta de voz continuam respeitados")
func vozSemTroca() {
    let instaladas = ["en-US", "pt-BR"]
    // Mesmo idioma do sistema: mantém a variante do sistema.
    #expect(LeituraEmVozAlta.idiomaDaVoz(
        idioma: nil, detectado: "pt", sistema: "pt-PT", regiao: "PT", instaladas: instaladas) == "pt-PT")
    #expect(LeituraEmVozAlta.idiomaDaVoz(
        idioma: "en-GB", detectado: "pt", sistema: "pt-BR", regiao: "BR", instaladas: instaladas) == "en-GB")
    // Sem detecção ou sem voz instalada no idioma: não baixa nada, usa a do sistema.
    #expect(LeituraEmVozAlta.idiomaDaVoz(
        idioma: nil, detectado: nil, sistema: "en-US", regiao: "BR", instaladas: instaladas) == "en-US")
    #expect(LeituraEmVozAlta.idiomaDaVoz(
        idioma: nil, detectado: "ja", sistema: "en-US", regiao: "BR", instaladas: instaladas) == "en-US")
}

@Test("Trechos vazios não viram falas; os demais saem na ordem com a mesma voz")
func falasDosTrechos() {
    #expect(LeituraEmVozAlta.falas(para: []).isEmpty)
    #expect(LeituraEmVozAlta.falas(para: [Trecho(start: 0, end: 1, texto: " \n ")]).isEmpty)
    let falas = LeituraEmVozAlta.falas(para: trechosEmPortugues, idioma: "pt-BR")
    #expect(falas.map(\.speechString) == [
        "Olá, tudo bem? Vamos revisar o projeto hoje.",
        "Combinado, eu levo as anotações da reunião.",
    ])
    #expect(Set(falas.compactMap { $0.voice?.language }).count <= 1)
}

@Test("Sem idioma pedido, a transcrição em português ganha voz portuguesa",
      .enabled(if: vozPortuguesaInstalada))
func vozPortuguesaPorPadrao() throws {
    let falas = LeituraEmVozAlta.falas(para: trechosEmPortugues)
    let voz = try #require(falas.first?.voice)
    #expect(voz.language.lowercased().hasPrefix("pt"))
}

// MARK: - Estado

@MainActor
@Test("Ler, terminar e parar mantêm `lendo` coerente, sem tocar som")
func estadoDaLeitura() async {
    let sintetizador = SintetizadorDeTeste()
    let leitura = LeituraEmVozAlta(sintetizador: sintetizador)
    #expect(!leitura.lendo)

    leitura.ler([])
    #expect(!leitura.lendo)
    #expect(sintetizador.faladas.isEmpty)

    leitura.ler(trechosEmPortugues, idioma: "pt-BR")
    #expect(leitura.lendo)
    #expect(sintetizador.faladas.count == 2)

    sintetizador.terminarProxima()
    await escoarCallbacks()
    #expect(leitura.lendo, "ainda falta a última fala")
    sintetizador.terminarProxima()
    await escoarCallbacks()
    #expect(!leitura.lendo)

    leitura.ler(trechosEmPortugues, idioma: "pt-BR")
    leitura.parar()
    #expect(!leitura.lendo)
    await escoarCallbacks()
    #expect(!leitura.lendo)
}

@MainActor
@Test("Cancelamento atrasado da leitura anterior não encerra a nova")
func cancelamentoAtrasado() async {
    let sintetizador = SintetizadorDeTeste()
    let leitura = LeituraEmVozAlta(sintetizador: sintetizador)
    leitura.ler(trechosEmPortugues, idioma: "pt-BR")
    // `ler` de novo para e recomeça: os didCancel da primeira chegam depois.
    leitura.ler(trechosEmPortugues, idioma: "pt-BR")
    await escoarCallbacks()
    #expect(leitura.lendo)
    #expect(sintetizador.faladas.count == 4)
    #expect(sintetizador.paradas == 2)
}

// MARK: - Síntese real em memória

/// Sintetiza sem alto-falante e devolve as amostras mono em Float.
private func sintetizarEmMemoria(
    _ fala: AVSpeechUtterance, pararApos: Int? = nil
) async -> (amostras: [Float], taxa: Double) {
    final class Coleta: @unchecked Sendable {
        var amostras: [Float] = []
        var taxa: Double = 0
        var buffers = 0
        var encerrada = false
    }
    let coleta = Coleta()
    let sintetizador = AVSpeechSynthesizer()
    await withCheckedContinuation { (fim: CheckedContinuation<Void, Never>) in
        let terminar = {
            guard !coleta.encerrada else { return }
            coleta.encerrada = true
            fim.resume()
        }
        sintetizador.write(fala) { buffer in
            guard let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 else { return terminar() }
            coleta.taxa = pcm.format.sampleRate
            coleta.buffers += 1
            let n = Int(pcm.frameLength)
            if let canal = pcm.floatChannelData?[0] {
                coleta.amostras += UnsafeBufferPointer(start: canal, count: n)
            } else if let canal = pcm.int16ChannelData?[0] {
                coleta.amostras += UnsafeBufferPointer(start: canal, count: n).map { Float($0) / 32768 }
            }
            if let pararApos, coleta.buffers >= pararApos {
                sintetizador.stopSpeaking(at: .immediate)
                terminar()
            }
        }
    }
    return (coleta.amostras, coleta.taxa)
}

@Test("A voz pt-BR do sistema gera PCM audível em memória, sem reproduzir",
      .enabled(if: vozPortuguesaInstalada), .timeLimit(.minutes(1)))
func sinteseEmMemoria() async throws {
    let fala = try #require(LeituraEmVozAlta.falas(for: trechosEmPortugues).first)
    let (amostras, taxa) = await sintetizarEmMemoria(fala)
    #expect(taxa > 0)
    #expect(Double(amostras.count) / taxa > 1, "uma frase inteira dura mais de 1 s")
    let pico = amostras.map(abs).max() ?? 0
    let rms = (amostras.reduce(0) { $0 + $1 * $1 } / Float(max(amostras.count, 1))).squareRoot()
    #expect(pico > 0.05)
    #expect(rms > 0.005)
}

@Test("Parar a síntese no primeiro buffer interrompe antes do fim",
      .enabled(if: vozPortuguesaInstalada), .timeLimit(.minutes(1)))
func sintesePara() async throws {
    let fala = try #require(LeituraEmVozAlta.falas(for: trechosEmPortugues).first)
    let inteira = await sintetizarEmMemoria(fala).amostras.count
    let interrompida = await sintetizarEmMemoria(fala, pararApos: 1).amostras.count
    #expect(interrompida > 0)
    #expect(interrompida < inteira)
}

/// Ida e volta local: a voz pt-BR fala, o SpeechAnalyzer do sistema reconhece.
/// Liga com OMU_TESTAR_SPEECH=1, como o teste de fixture do Speech.
@Test("TTS do sistema reconhecido pelo STT local em pt_BR, sem baixar modelos",
      .enabled(if: vozPortuguesaInstalada && ProcessInfo.processInfo.environment["OMU_TESTAR_SPEECH"] == "1"),
      .timeLimit(.minutes(1)))
func idaEVoltaTTSParaSTT() async throws {
    let idioma = try #require(await TranscricaoApple.idiomaInstalado(Locale(identifier: "pt_BR")))
    let fala = try #require(LeituraEmVozAlta.falas(for: trechosEmPortugues).first)
    let (amostras, taxa) = await sintetizarEmMemoria(fala)
    let formato = try #require(AVAudioFormat(standardFormatWithSampleRate: taxa, channels: 1))
    let buffer = try #require(AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: AVAudioFrameCount(amostras.count)))
    buffer.frameLength = AVAudioFrameCount(amostras.count)
    amostras.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
    let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".caf")
    defer { try? FileManager.default.removeItem(at: url) }
    do {
        let arquivo = try AVAudioFile(forWriting: url, settings: formato.settings)
        try arquivo.write(from: buffer)
    }

    let trechos = try await FalaDoSistema.transcrever(url, idioma: idioma, speaker: Speaker.eu)
    let texto = trechos.map(\.texto).joined(separator: " ").lowercased()
    #expect(texto.contains("projeto"), "reconhecido: \(texto)")
    #expect(texto.contains("revisar") || texto.contains("hoje"), "reconhecido: \(texto)")
}

private extension LeituraEmVozAlta {
    nonisolated static func falas(for trechos: [Trecho]) -> [AVSpeechUtterance] {
        falas(para: trechos, idioma: "pt-BR")
    }
}
