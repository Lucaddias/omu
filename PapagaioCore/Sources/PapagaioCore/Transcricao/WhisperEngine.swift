import Foundation
import WhisperRuntime

/// Fila FIFO limitada entre o produtor (decodificação + VAD) e o consumidor
/// (inferência Whisper na GPU). O limite de capacidade impõe backpressure para
/// sobrepor CPU/I/O e GPU sem acumular janelas de áudio sem limite em RAM.
private actor CanalDeJanelas {
    private let capacidade: Int
    private var buffer: [DetectorDeAtividadeDeVoz.JanelaEmFluxo] = []
    private var finalizado = false
    private var erroDoProdutor: (any Error)?
    private var cancelado = false
    private var canceladoPorErroDoConsumidor = false
    private var produtorEsperando: CheckedContinuation<Void, any Error>?
    private var consumidorEsperando: CheckedContinuation<DetectorDeAtividadeDeVoz.JanelaEmFluxo?, any Error>?

    init(capacidade: Int) {
        self.capacidade = max(1, capacidade)
        self.buffer.reserveCapacity(self.capacidade)
    }

    var foiCanceladoPorErroDoConsumidor: Bool { canceladoPorErroDoConsumidor }

    func enviar(_ janela: DetectorDeAtividadeDeVoz.JanelaEmFluxo) async throws {
        try await withTaskCancellationHandler {
            try await enviarInterno(janela)
        } onCancel: {
            Task { await self.cancelar() }
        }
    }

    private func enviarInterno(_ janela: DetectorDeAtividadeDeVoz.JanelaEmFluxo) async throws {
        while true {
            if cancelado { throw CancellationError() }
            try Task.checkCancellation()

            if let consumidor = consumidorEsperando {
                consumidorEsperando = nil
                consumidor.resume(returning: janela)
                return
            }
            if buffer.count < capacidade {
                buffer.append(janela)
                return
            }

            try await withCheckedThrowingContinuation { (continuacao: CheckedContinuation<Void, any Error>) in
                produtorEsperando = continuacao
            }
        }
    }

    func receber() async throws -> DetectorDeAtividadeDeVoz.JanelaEmFluxo? {
        try await withTaskCancellationHandler {
            try await receberInterno()
        } onCancel: {
            Task { await self.cancelar() }
        }
    }

    private func receberInterno() async throws -> DetectorDeAtividadeDeVoz.JanelaEmFluxo? {
        if let erro = erroDoProdutor {
            throw erro
        }
        if cancelado {
            throw CancellationError()
        }
        try Task.checkCancellation()

        if !buffer.isEmpty {
            let janela = buffer.removeFirst()
            if let produtor = produtorEsperando {
                produtorEsperando = nil
                produtor.resume()
            }
            return janela
        }
        if finalizado {
            return nil
        }

        return try await withCheckedThrowingContinuation { (continuacao: CheckedContinuation<DetectorDeAtividadeDeVoz.JanelaEmFluxo?, any Error>) in
            consumidorEsperando = continuacao
        }
    }

    func finalizar(erro: (any Error)? = nil) {
        if let erro, erroDoProdutor == nil {
            erroDoProdutor = erro
        }
        finalizado = true
        if let consumidor = consumidorEsperando {
            consumidorEsperando = nil
            if let erro = erroDoProdutor {
                consumidor.resume(throwing: erro)
            } else if cancelado {
                consumidor.resume(throwing: CancellationError())
            } else {
                consumidor.resume(returning: nil)
            }
        }
    }

    func cancelar(porErroDoConsumidor: Bool = false) {
        cancelado = true
        if porErroDoConsumidor {
            canceladoPorErroDoConsumidor = true
        }
        if let produtor = produtorEsperando {
            produtorEsperando = nil
            produtor.resume(throwing: CancellationError())
        }
        if let consumidor = consumidorEsperando {
            consumidorEsperando = nil
            if let erro = erroDoProdutor {
                consumidor.resume(throwing: erro)
            } else {
                consumidor.resume(throwing: CancellationError())
            }
        }
    }
}

private actor AcumuladorDeTrechos {
    private var trechos: [Trecho] = []

    func incluir(
        _ segmentos: [SegmentoWhisper],
        na janela: DetectorDeAtividadeDeVoz.JanelaEmFluxo,
        speaker: String?
    ) {
        trechos.append(contentsOf: segmentos.map { segmento in
            let palavras = segmento.palavras.map {
                Palavra(
                    start: $0.start + janela.inicio,
                    end: $0.end + janela.inicio,
                    texto: $0.texto,
                    confianca: $0.confianca,
                    noSpeechProb: $0.noSpeechProb,
                    falanteAcustico: nil
                )
            }
            return Trecho(
                start: segmento.start + janela.inicio,
                end: segmento.end + janela.inicio,
                texto: segmento.texto,
                speaker: speaker,
                palavras: palavras,
                confianca: Trecho.confiancaMedia(palavras) ?? segmento.confianca,
                noSpeechProb: segmento.noSpeechProb
            )
        })
    }

    func todos() -> [Trecho] { trechos }

    /// O idioma das próximas janelas deste arquivo (`nil` = detectar).
    private(set) var idioma: String?

    func definirIdioma(_ novo: String?) { idioma = novo }

    func observar(detectado: String?, duracaoDaJanela: TimeInterval, palavras: Int) {
        idioma = IdiomaDaTranscricao.fixar(
            atual: idioma, detectado: detectado,
            duracaoDaJanela: duracaoDaJanela, palavras: palavras
        )
    }
}

/// O áudio é fatiado em janelas e, com detecção automática, o Whisper
/// redetectava o idioma em **cada uma**: uma janela curta ou ruidosa saía em
/// espanhol ou galego no meio de uma reunião em português. O idioma é
/// detectado uma vez — na primeira janela com fala suficiente — e vale para
/// o resto do arquivo.
enum IdiomaDaTranscricao {
    static let duracaoMinimaParaFixar: TimeInterval = 5
    static let palavrasMinimasParaFixar = 5

    static func fixar(
        atual: String?,
        detectado: String?,
        duracaoDaJanela: TimeInterval,
        palavras: Int
    ) -> String? {
        if let atual, !atual.isEmpty { return atual }
        guard let detectado, !detectado.isEmpty,
              duracaoDaJanela >= duracaoMinimaParaFixar,
              palavras >= palavrasMinimasParaFixar
        else { return nil }
        return detectado
    }
}

/// Motor opcional de transcrição local com modelos Whisper.
///
/// Chama o `whisper.cpp` **in-process**, pela biblioteca linkada no Passo 3.
/// Nenhum `Process()`, nenhum binário do Homebrew — é o que permite manter
/// estes pesos e a Mac App Store ao mesmo tempo (D-0.6).
public struct WhisperEngine: TranscriptionEngine {
    /// Um só lugar para o identificador: ele vai para `Arquivo.engineTranscricao`
    /// e para o registro no `CicloDeVidaDeModelos`, e os três divergirem seria
    /// um bug silencioso nos metadados.
    public static var identificador: String { identificador(de: Pesos.whisper.nomeArquivo) }

    fileprivate static func identificador(de arquivo: String) -> String {
        guard arquivo.hasPrefix("ggml-"), arquivo.hasSuffix(".bin") else {
            return "whisper-large-v3-turbo-q5_0"
        }
        return "whisper-" + arquivo.dropFirst(5).dropLast(4)
    }

    public var identifier: String { contexto.identificador }

    private let contexto: ContextoWhisper

    /// - Parameter modelo: caminho do arquivo GGML selecionado.
    public init(modelo: URL) {
        self.contexto = ContextoWhisper(modelo: modelo)
    }

    /// Reaproveita o contexto residente entre transcrições e evita recarregar
    /// o arquivo a cada chamada.
    public init(contexto: ContextoWhisper) {
        self.contexto = contexto
    }

    public func transcribe(_ url: URL) async throws -> [Trecho] {
        try await transcribe(url, speaker: nil)
    }

    /// Transcreve atribuindo o falante pelo **canal de origem**.
    ///
    /// Não há modelo de diarização: microfone é `"eu"`, tap do sistema é
    /// `"interlocutor"`, e arquivo importado é `nil` — ver skill
    /// `papagaio-speaker-attribution`.
    ///
    /// Decodifica, detecta fala e chama o Whisper em fluxo: o arquivo inteiro
    /// nunca vira um único vetor em RAM e silêncio longo não chega ao decoder.
    public func transcribe(
        _ url: URL,
        speaker: String?,
        idioma: String? = nil,
        initialPrompt: String? = nil
    ) async throws -> [Trecho] {
        let contexto = self.contexto
        return try await Self.transcreverEmFluxo(
            url,
            speaker: speaker,
            idioma: idioma
        ) { janela, idiomaAtual in
            try await contexto.transcreverInformandoIdioma(
                amostras: janela.amostras,
                idioma: idiomaAtual,
                initialPrompt: initialPrompt
            )
        }
    }

    /// Executa decodificação + VAD em paralelo com a inferência do Whisper,
    /// conectados por uma fila limitada (`capacidadeDaFila` janelas) que impõe
    /// backpressure e preserva ordem cronológica e travamento de idioma.
    static func transcreverEmFluxo(
        _ url: URL,
        speaker: String?,
        idioma: String? = nil,
        amostrasPorBloco: Int = Int(FormatoAudio.taxaCanonica * 60),
        limiteDaJanela: TimeInterval = 60,
        capacidadeDaFila: Int = 2,
        transcreverJanela: @escaping @Sendable (
            DetectorDeAtividadeDeVoz.JanelaEmFluxo,
            String?
        ) async throws -> (segmentos: [SegmentoWhisper], idioma: String?)
    ) async throws -> [Trecho] {
        try Task.checkCancellation()
        let acumulador = AcumuladorDeTrechos()
        await acumulador.definirIdioma(idioma)
        let canal = CanalDeJanelas(capacidade: capacidadeDaFila)

        try await withThrowingTaskGroup(of: Void.self) { grupo in
            // Produtor: decodifica blocos e roda o Silero VAD, enviando janelas
            // de fala para a fila limitada. `SessaoEmFluxo` vive inteiramente
            // nesta task e sempre chama `cancelar()` em erro/cancelamento para
            // nunca vazar `filaDoSilero`.
            grupo.addTask {
                let sessao = DetectorDeAtividadeDeVoz.SessaoEmFluxo(
                    limiteDaJanela: limiteDaJanela
                )
                do {
                    try Task.checkCancellation()
                    await sessao.iniciar()
                    try await DecodificadorDeAudio.processarEmBlocos(
                        de: url,
                        amostrasPorBloco: amostrasPorBloco
                    ) { bloco in
                        try Task.checkCancellation()
                        let janelas = try await sessao.receber(bloco)
                        for janela in janelas where !janela.amostras.isEmpty {
                            try await canal.enviar(janela)
                        }
                    }
                    try Task.checkCancellation()
                    let finais = await sessao.finalizar()
                    for janela in finais where !janela.amostras.isEmpty {
                        try await canal.enviar(janela)
                    }
                    await canal.finalizar()
                } catch {
                    await sessao.cancelar()
                    if await canal.foiCanceladoPorErroDoConsumidor {
                        return
                    }
                    await canal.finalizar(erro: error)
                    throw error
                }
            }

            // Consumidor: consome janelas em ordem cronológica estrita e roda
            // a inferência GPU, preservando o travamento de idioma na primeira
            // janela com fala suficiente.
            grupo.addTask {
                do {
                    while let janela = try await canal.receber() {
                        try Task.checkCancellation()
                        let (segmentosBrutos, idiomaUsado) = try await transcreverJanela(
                            janela,
                            await acumulador.idioma
                        )
                        await acumulador.observar(
                            detectado: idiomaUsado,
                            duracaoDaJanela: Double(janela.amostras.count) / FormatoAudio.taxaCanonica,
                            palavras: segmentosBrutos.reduce(0) { $0 + $1.palavras.count }
                        )
                        let segmentos = Self.limparSegmentos(segmentosBrutos)
                        // O Whisper devolve t0/t1 relativos ao início da janela.
                        await acumulador.incluir(segmentos, na: janela, speaker: speaker)
                    }
                } catch {
                    await canal.cancelar(porErroDoConsumidor: !(error is CancellationError))
                    throw error
                }
            }

            do {
                try await grupo.waitForAll()
            } catch {
                grupo.cancelAll()
                await canal.cancelar()
                throw error
            }
        }

        // Em uma reunião de dois canais, um deles pode estar em silêncio.
        // Devolver vazio preserva o outro canal e evita um resumo inventado.
        return await acumulador.todos()
    }

    /// Remove palavras que são puramente emoji (alucinação do Whisper em
    /// silêncio/ruído) e descarta segmentos que ficaram vazios depois da limpeza.
    private static func limparSegmentos(_ segmentosBrutos: [SegmentoWhisper]) -> [SegmentoWhisper] {
        segmentosBrutos.compactMap { seg -> SegmentoWhisper? in
            let palavrasFiltradas = seg.palavras.filter { !$0.texto.ehSomenteEmoji }
            guard !palavrasFiltradas.isEmpty else { return nil }
            let textoLimpo = seg.texto.removendoEmojis()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !textoLimpo.isEmpty else { return nil }
            return SegmentoWhisper(
                start: seg.start,
                end: seg.end,
                texto: textoLimpo,
                palavras: palavrasFiltradas,
                confianca: seg.confianca,
                noSpeechProb: seg.noSpeechProb
            )
        }
    }

    /// Carrega o modelo antecipadamente, para a primeira transcrição não pagar
    /// os segundos de carga.
    public func preaquecer() async throws {
        try await contexto.carregar()
    }

    public func descarregar() async {
        await contexto.descarregar()
    }
}

extension ContextoWhisper: CicloDeVidaDeModelos.Residente {
    public nonisolated var identificador: String {
        WhisperEngine.identificador(de: caminhoDoModelo.lastPathComponent)
    }
}
