import Foundation
import Speech
import Testing
@testable import PapagaioCore

@Test("O Speech exige reconhecimento local em arquivos e na prévia", arguments: [false, true])
func reconhecimentoSomenteLocal(parciais: Bool) {
    let pedido = TranscricaoApple.pedido(parciais: parciais)
    #expect(pedido.requiresOnDeviceRecognition)
    #expect(pedido.shouldReportPartialResults == parciais)
}

@Test("A prévia ignora o tamanho provisório do WAV e respeita chunks de preenchimento")
func cabecalhoDaPreviaDoMicrofone() throws {
    let url = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
    defer { try? FileManager.default.removeItem(at: url) }
    var dados = Data("RIFF".utf8)
    dados.append(contentsOf: [0, 0, 0, 0])
    dados.append(Data("WAVEfmt ".utf8))
    dados.append(contentsOf: [16, 0, 0, 0, 1, 0, 1, 0, 128, 62, 0, 0, 0, 125, 0, 0, 2, 0, 16, 0])
    dados.append(Data("FLLR".utf8))
    dados.append(contentsOf: [3, 0, 0, 0, 0, 0, 0, 0])
    dados.append(Data("data".utf8))
    dados.append(contentsOf: [0, 0, 0, 0, 1, 0])
    try dados.write(to: url)
    let arquivo = try FileHandle(forReadingFrom: url)
    defer { try? arquivo.close() }
    #expect(DecodificadorDeAudio.inicioDoMicrofoneEmGravacao(arquivo) == 56)
    #expect(!DecodificadorDeAudio.ehWAVCanonico(url))
}

@Test("SpeechAnalyzer local entrega palavras temporizadas sem instalar modelos",
      .enabled(if: ProcessInfo.processInfo.environment["OMU_TESTAR_SPEECH"] == "1"),
      .timeLimit(.minutes(1)))
func reconhecerFixtureComSpeechAnalyzer() async throws {
    let locale = Locale(identifier: "pt_BR")
    let idioma = try #require(await TranscricaoApple.idiomaInstalado(locale))
    let url = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
        .appendingPathComponent("Fixtures/fala_ola_mundo.wav")
    let trechos = try await FalaDoSistema.transcrever(url, idioma: idioma, speaker: "eu")
    #expect(!trechos.isEmpty)
    #expect(trechos.allSatisfy { $0.speaker == "eu" && $0.end >= $0.start })
    let palavras = trechos.flatMap(\.palavras)
    #expect(!palavras.isEmpty)
    #expect(palavras.allSatisfy { $0.start >= 0 && $0.end >= $0.start && !$0.texto.isEmpty })
}
