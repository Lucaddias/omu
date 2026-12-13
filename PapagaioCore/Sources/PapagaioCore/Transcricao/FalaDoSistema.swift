import AVFoundation
import CoreMedia
import Speech

/// O SpeechAnalyzer usa modelos já presentes no sistema. Não solicita instalação.
enum FalaDoSistema {
    static func idioma(_ locale: Locale) async -> Locale? {
        guard SpeechTranscriber.isAvailable,
              let equivalente = await SpeechTranscriber.supportedLocale(equivalentTo: locale),
              await SpeechTranscriber.installedLocales.contains(equivalente)
        else { return nil }
        return equivalente
    }

    static func transcrever(_ url: URL, idioma: Locale, speaker: String?) async throws -> [Trecho] {
        var trechos: [Trecho] = []
        try await DecodificadorDeAudio.processarEmBlocos(de: url) { bloco in
            try Task.checkCancellation()
            guard !bloco.amostras.isEmpty else { return }
            let modulo = SpeechTranscriber(
                locale: idioma, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.audioTimeRange]
            )
            let analisador = SpeechAnalyzer(modules: [modulo])
            let tamanho = AVAudioFrameCount(bloco.amostras.count)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: tamanho),
                  let canal = buffer.int16ChannelData?[0] else { throw TranscricaoApple.Falha.audio }
            buffer.frameLength = tamanho
            for (i, valor) in bloco.amostras.enumerated() {
                canal[i] = valor.isFinite ? Int16(max(-32768, min(32767, valor * 32768))) : 0
            }
            let entrada = AsyncStream<AnalyzerInput>.makeStream()
            entrada.continuation.yield(AnalyzerInput(buffer: buffer))
            entrada.continuation.finish()
            let leitura = Task {
                var resultado: [Trecho] = []
                for try await frase in modulo.results where frase.isFinal {
                    let texto = String(frase.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !texto.isEmpty else { continue }
                    let palavras = frase.text.runs.compactMap { trecho -> Palavra? in
                        guard let tempo = trecho.audioTimeRange else { return nil }
                        let palavra = String(frase.text[trecho.range].characters)
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !palavra.isEmpty else { return nil }
                        return Palavra(start: bloco.inicio + tempo.start.seconds,
                                       end: bloco.inicio + tempo.end.seconds, texto: palavra)
                    }
                    resultado.append(Trecho(start: bloco.inicio + frase.range.start.seconds,
                                            end: bloco.inicio + frase.range.end.seconds,
                                            texto: texto, speaker: speaker, palavras: palavras))
                }
                return resultado
            }
            do {
                try await analisador.start(inputSequence: entrada.stream)
                try await analisador.finalizeAndFinishThroughEndOfInput()
                trechos += try await leitura.value
                try Task.checkCancellation()
            } catch {
                leitura.cancel()
                await analisador.cancelAndFinishNow()
                throw error
            }
        }
        return trechos
    }

    static var formato: AVAudioFormat {
        AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: FormatoAudio.taxaCanonica,
                      channels: 1, interleaved: false)!
    }
}

extension FalaDoSistema {
    static func acompanhar(
        _ arquivo: FileHandle, idioma: Locale,
        aoReceber: @escaping @MainActor @Sendable (String, TimeInterval?) -> Void
    ) async throws {
        let modulo = SpeechTranscriber(locale: idioma, preset: .timeIndexedProgressiveTranscription)
        let analisador = SpeechAnalyzer(modules: [modulo])
        let entrada = AsyncStream<AnalyzerInput>.makeStream(bufferingPolicy: .bufferingOldest(40))
        do {
            try await analisador.start(inputSequence: entrada.stream)
            try await withThrowingTaskGroup(of: Void.self) { grupo in
                grupo.addTask {
                    var confirmado = ""
                    for try await frase in modulo.results {
                        try Task.checkCancellation()
                        let texto = String(frase.text.characters)
                        let parcial = String((confirmado + texto).suffix(240))
                        // O fim do intervalo volátil pode incluir silêncio. Só a
                        // frase final fornece uma marca estável para diagnóstico.
                        let fim = frase.isFinal ? frase.text.runs.last?.audioTimeRange?.end.seconds : nil
                        await aoReceber(parcial, fim)
                        if frase.isFinal { confirmado = parcial }
                    }
                }
                grupo.addTask {
                    defer { entrada.continuation.finish() }
                    while !Task.isCancelled {
                        try await Task.sleep(for: .milliseconds(80))
                        guard let dados = try arquivo.read(upToCount: 16_000) else { continue }
                        if !dados.count.isMultiple(of: 2) {
                            try arquivo.seek(toOffset: arquivo.offset() - 1)
                        }
                        guard dados.count >= 2 else { continue }
                        let tamanho = AVAudioFrameCount(dados.count / 2)
                        guard let buffer = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: tamanho),
                              let canal = buffer.int16ChannelData?[0] else { throw TranscricaoApple.Falha.audio }
                        buffer.frameLength = tamanho
                        dados.copyBytes(to: UnsafeMutableRawBufferPointer(start: canal, count: Int(tamanho) * 2))
                        switch entrada.continuation.yield(AnalyzerInput(buffer: buffer)) {
                        case .enqueued: continue
                        case .terminated: return
                        case .dropped: throw TranscricaoApple.Falha.tempo
                        @unknown default: throw TranscricaoApple.Falha.audio
                        }
                    }
                }
                defer { grupo.cancelAll() }
                _ = try await grupo.next()
            }
        } catch {
            entrada.continuation.finish()
            await analisador.cancelAndFinishNow()
            throw error
        }
        await analisador.cancelAndFinishNow()
    }
}
