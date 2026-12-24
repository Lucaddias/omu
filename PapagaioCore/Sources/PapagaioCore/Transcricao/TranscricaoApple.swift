import AVFoundation
import Speech

/// Nunca permite o fallback de áudio para servidores. A disponibilidade depende
/// dos idiomas instalados pelo sistema, sem download de modelos pelo app.
public enum TranscricaoApple {
    public static let identificador = "apple-speech-local"

    /// Pública para a interface oferecer a ação certa: autorizar o reconhecimento ou trocar de idioma.
    public enum Falha: LocalizedError, Equatable, Sendable {
        case permissao, idioma, tempo, audio

        public var errorDescription: String? {
            switch self {
            case .permissao: "Autorize o reconhecimento de fala em Privacidade e Segurança ou selecione o Whisper."
            case .idioma: "O reconhecimento local da Apple não está disponível neste idioma. Confira o Ditado nos Ajustes ou selecione o Whisper."
            case .tempo: "O reconhecimento de fala da Apple demorou demais. Tente novamente."
            case .audio: "Não foi possível preparar o áudio para reconhecimento."
            }
        }
    }

    public static func idiomaInstalado(_ locale: Locale) async -> Locale? {
        await FalaDoSistema.idioma(locale)
    }

    static func autorizar() async throws {
        let autorizado: Bool
        switch SFSpeechRecognizer.authorizationStatus() {
        case .authorized: autorizado = true
        case .notDetermined:
            autorizado = await withCheckedContinuation { resposta in
                SFSpeechRecognizer.requestAuthorization { resposta.resume(returning: $0 == .authorized) }
            }
        default: autorizado = false
        }
        guard autorizado else { throw Falha.permissao }
    }

    static func reconhecedor(_ locale: Locale) throws -> SFSpeechRecognizer {
        guard let reconhecedor = SFSpeechRecognizer(locale: locale),
              reconhecedor.supportsOnDeviceRecognition, reconhecedor.isAvailable
        else { throw Falha.idioma }
        return reconhecedor
    }

    static func pedido(parciais: Bool) -> SFSpeechAudioBufferRecognitionRequest {
        let pedido = SFSpeechAudioBufferRecognitionRequest()
        pedido.requiresOnDeviceRecognition = true
        pedido.shouldReportPartialResults = parciais
        pedido.addsPunctuation = true
        return pedido
    }

    public static func transcrever(
        _ audio: URL, speaker: String? = nil, locale: Locale = .current
    ) async throws -> [Trecho] {
        if let idioma = await FalaDoSistema.idioma(locale) {
            return try await FalaDoSistema.transcrever(audio, idioma: idioma, speaker: speaker)
        }
        try await autorizar()
        var trechos: [Trecho] = []
        // Pedidos abaixo de um minuto, sem reter o áudio inteiro em memória.
        try await DecodificadorDeAudio.processarEmBlocos(
            de: audio, amostrasPorBloco: Int(FormatoAudio.taxaCanonica * 45)
        ) { bloco in
            try Task.checkCancellation()
            if let trecho = try await processar(bloco, speaker: speaker, locale: locale) {
                trechos.append(trecho)
            }
        }
        return trechos
    }

    private static func processar(
        _ bloco: DecodificadorDeAudio.Bloco, speaker: String?, locale: Locale
    ) async throws -> Trecho? {
        let reconhecedor = try reconhecedor(locale)
        let pedido = pedido(parciais: false)
        let tamanho = AVAudioFrameCount(bloco.amostras.count)
        guard let buffer = AVAudioPCMBuffer(pcmFormat: FormatoAudio.canonico, frameCapacity: tamanho),
              let canal = buffer.floatChannelData?[0] else { throw Falha.audio }
        buffer.frameLength = tamanho
        bloco.amostras.withUnsafeBufferPointer { origem in
            if let base = origem.baseAddress { canal.update(from: base, count: origem.count) }
        }
        let (resultados, emissor) = AsyncThrowingStream<Trecho, Error>.makeStream()
        let tarefa = reconhecedor.recognitionTask(with: pedido) { resultado, erro in
            if let resultado, resultado.isFinal {
                let texto = resultado.bestTranscription
                let palavras = texto.segments.map {
                    Palavra(start: bloco.inicio + $0.timestamp, end: bloco.inicio + $0.timestamp + $0.duration,
                            texto: $0.substring, confianca: $0.confidence)
                }
                if let primeira = palavras.first, let ultima = palavras.last {
                    emissor.yield(Trecho(
                        start: primeira.start, end: ultima.end, texto: texto.formattedString,
                        speaker: speaker, palavras: palavras, confianca: Trecho.confiancaMedia(palavras)
                    ))
                }
                emissor.finish()
            } else if let erro {
                let ns = erro as NSError
                // Um canal pode conter janelas inteiras sem fala.
                if ns.domain == "kAFAssistantErrorDomain", ns.code == 1110 { emissor.finish() }
                else { emissor.finish(throwing: erro) }
            }
        }
        let limite = Task {
            try await Task.sleep(for: .seconds(90))
            emissor.finish(throwing: Falha.tempo)
        }
        defer {
            limite.cancel()
            tarefa.cancel()
        }
        pedido.append(buffer)
        pedido.endAudio()
        var iterador = resultados.makeAsyncIterator()
        let trecho = try await iterador.next()
        try Task.checkCancellation()
        return trecho
    }
}

extension TranscricaoApple {
    /// A prévia acompanha apenas o WAV do microfone, inclusive pausas. Evita
    /// abrir uma segunda captura, disputar a rota de áudio ou gravar na pausa.
    package static func acompanhar(
        _ url: URL, locale: Locale,
        aoReceber: @escaping @MainActor @Sendable (String, TimeInterval?) -> Void
    ) async throws {
        try Task.checkCancellation()
        let arquivo = try FileHandle(forReadingFrom: url)
        defer { try? arquivo.close() }
        var inicio: UInt64?
        for _ in 0..<40 {
            inicio = DecodificadorDeAudio.inicioDoMicrofoneEmGravacao(arquivo)
            if inicio != nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard let inicio else { throw Falha.audio }
        try arquivo.seek(toOffset: inicio)

        if let idioma = await FalaDoSistema.idioma(locale) {
            try await FalaDoSistema.acompanhar(arquivo, idioma: idioma, aoReceber: aoReceber)
            return
        }
        #if os(iOS)
        // A gravação já está correndo e o alerta cobriria a tela: sem permissão, só não há prévia. Quem
        // pede é `transcrever`, depois de concluir.
        guard SFSpeechRecognizer.authorizationStatus() == .authorized else { return }
        #else
        try await autorizar()
        #endif
        try Task.checkCancellation()
        let reconhecedor = try reconhecedor(locale)
        // A sessão pode durar horas. Renova o pedido antes de um minuto,
        // ou se o Speech encerrou a hipótese durante uma pausa longa.
        while !Task.isCancelled {
            let pedido = pedido(parciais: true)
            // O Speech reinicia os timestamps a cada pedido. Posiciona o
            // último segmento na linha do tempo do WAV, sem contar as pausas.
            let base = Double(try arquivo.offset() - inicio) / (2 * FormatoAudio.taxaCanonica)
            let (parciais, emissor) = AsyncStream<(String, TimeInterval?)>.makeStream(
                bufferingPolicy: .bufferingNewest(1)
            )
            let tarefa = reconhecedor.recognitionTask(with: pedido) { resultado, erro in
                if let resultado {
                    let transcricao = resultado.bestTranscription
                    let fim = transcricao.segments.last.flatMap { segmento -> TimeInterval? in
                        guard segmento.duration > 0 else { return nil }
                        return base + segmento.timestamp + segmento.duration
                    }
                    emissor.yield((transcricao.formattedString, fim))
                }
                if erro != nil || resultado?.isFinal == true { emissor.finish() }
            }
            let entrega = Task {
                for await (texto, fim) in parciais {
                    guard !Task.isCancelled else { return }
                    await aoReceber(texto, fim)
                }
            }
            defer {
                entrega.cancel()
                emissor.finish()
                pedido.endAudio()
                tarefa.cancel()
            }
            let limite = ContinuousClock.now + .seconds(45)
            repeat {
                try await Task.sleep(for: .milliseconds(100))
                guard tarefa.state != .completed else { break }
                guard let dados = try arquivo.read(upToCount: 16_000) else { continue }
                // Em caso de escrita parcial, deixe o byte pendente para a leitura seguinte.
                if !dados.count.isMultiple(of: 2) { try arquivo.seek(toOffset: arquivo.offset() - 1) }
                guard dados.count >= 2 else { continue }
                let tamanho = AVAudioFrameCount(dados.count / 2)
                guard let buffer = AVAudioPCMBuffer(pcmFormat: FormatoAudio.canonico, frameCapacity: tamanho),
                      let canal = buffer.floatChannelData?[0] else { throw Falha.audio }
                buffer.frameLength = tamanho
                dados.withUnsafeBytes { bytes in
                    for i in 0..<Int(tamanho) {
                        canal[i] = Float(bytes.loadUnaligned(fromByteOffset: i * 2, as: Int16.self)) / 32768
                    }
                }
                pedido.append(buffer)
            } while ContinuousClock.now < limite && tarefa.state != .completed
            if let erro = tarefa.error as NSError?,
               !(erro.domain == "kAFAssistantErrorDomain" && erro.code == 1110) {
                throw erro
            }
        }
    }
}
