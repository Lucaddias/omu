import AVFoundation
import Foundation
import Testing
@testable import PapagaioCore

/// WAV como o do gravador, com a amplitude que o teste pedir em cada instante.
private func gravar(
    segundos: Double, taxa: Double = 16_000, em url: URL, formato: AudioFormatID = kAudioFormatLinearPCM,
    amplitude: (Double) -> Float
) throws {
    let ajustes: [String: Any] = formato == kAudioFormatLinearPCM
        ? FormatoAudio.microfoneWAV
        : [AVFormatIDKey: formato, AVSampleRateKey: taxa, AVNumberOfChannelsKey: 1]
    let arquivo = try AVAudioFile(forWriting: url, settings: ajustes)
    let buffer = try #require(AVAudioPCMBuffer(
        pcmFormat: arquivo.processingFormat, frameCapacity: AVAudioFrameCount(segundos * taxa)
    ))
    buffer.frameLength = buffer.frameCapacity
    let canal = try #require(buffer.floatChannelData?[0])
    for i in 0..<Int(buffer.frameLength) {
        let t = Double(i) / taxa
        canal[i] = amplitude(t) * Float(sin(2 * .pi * 220 * t))
    }
    try arquivo.write(from: buffer)
}

private func picos(
    segundos: Double, quantidade: Int = 120, amplitude: (Double) -> Float
) async throws -> [Float] {
    let url = URL.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).wav")
    defer { try? FileManager.default.removeItem(at: url) }
    try gravar(segundos: segundos, em: url, amplitude: amplitude)
    return try await OndaDoAudio.picos(de: url, quantidade: quantidade)
}

@Test("A fala ocupa a altura, o silêncio fica no chão, e um estalo não achata o resto")
func ondaComFalaSilencioEEstalo() async throws {
    // Um segundo de fala baixa, um de quase silêncio, e um estalo de 5 ms no volume máximo.
    let onda = try await picos(segundos: 60) { t in
        if (30.2...30.205).contains(t) { return 1 }
        return t.truncatingRemainder(dividingBy: 2) < 1 ? 0.06 : 0.0008
    }
    #expect(onda.count == 120 && onda.allSatisfy { (0...1).contains($0) })
    let fala = stride(from: 0, to: 120, by: 4).map { onda[$0] }
    let silencio = stride(from: 2, to: 120, by: 4).map { onda[$0] }
    #expect(try #require(fala.min()) > 0.8, "fala: \(fala)")
    #expect(silencio.filter { $0 > 0.15 }.count <= 1, "silêncio: \(silencio)")
}

@Test("Fala mais baixa aparece menor, sem sumir")
func ondaGuardaAProporcao() async throws {
    let onda = try await picos(segundos: 30, quantidade: 30) { $0 < 15 ? 0.3 : 0.1 }
    #expect(onda[5] > 0.9)
    #expect((0.3...0.75).contains(onda[25]), "\(onda[25])")
}

@Test("Gravação sem som nenhum não vira onda")
func ondaDeSilencio() async throws {
    #expect(try await picos(segundos: 5) { _ in 0 }.allSatisfy { $0 == 0 })
    let chiado = try await picos(segundos: 5) { _ in 0.0004 }
    #expect(chiado.allSatisfy { $0 < 0.3 }, "\(chiado.max() ?? 0)")
}

@Test("Devolve sempre a quantidade pedida, mesmo em áudio curtíssimo", arguments: [0, 1, 7, 120, 500])
func ondaComQuantidadePedida(quantidade: Int) async throws {
    let onda = try await picos(segundos: 0.05, quantidade: quantidade) { _ in 0.2 }
    #expect(onda.count == quantidade)
    #expect(onda.allSatisfy { $0 > 0.5 })
}

@Test("Lê também o áudio comprimido que vem do iCloud e de importações")
func ondaDeM4A() async throws {
    let url = URL.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).m4a")
    defer { try? FileManager.default.removeItem(at: url) }
    try gravar(segundos: 4, taxa: 44_100, em: url, formato: kAudioFormatMPEG4AAC) { $0 < 2 ? 0.3 : 0 }
    let onda = try await OndaDoAudio.picos(de: url, quantidade: 40)
    #expect(onda.count == 40 && onda[10] > 0.8 && onda[35] < 0.15)
}

@Test("Áudio ausente é erro, e quem sai da tela não espera a leitura terminar")
func ondaFalhaECancela() async throws {
    await #expect(throws: (any Error).self) {
        _ = try await OndaDoAudio.picos(de: URL.temporaryDirectory.appendingPathComponent("ausente.wav"))
    }
    let url = URL.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).wav")
    defer { try? FileManager.default.removeItem(at: url) }
    try gravar(segundos: 30, em: url) { _ in 0.2 }
    let tarefa = Task {
        withUnsafeCurrentTask { $0?.cancel() }
        return try await OndaDoAudio.picos(de: url)
    }
    await #expect(throws: CancellationError.self) { try await tarefa.value }
}
