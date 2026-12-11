import AVFoundation
import Foundation
import Testing
import WhisperRuntime
@testable import PapagaioCore

/// Os testes que carregam o peso do Whisper só rodam se ele estiver na máquina.
/// Em CI sem o modelo, eles são pulados em vez de falharem.
private var modeloWhisper: URL? {
    let caminho = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("Documents/InterviewLab/Models")
        .appendingPathComponent(Pesos.whisper.nomeArquivo)
    return FileManager.default.fileExists(atPath: caminho.path) ? caminho : nil
}

private var audioDeTeste: URL? {
    let caminho = URL(fileURLWithPath: NSHomeDirectory())
        .appendingPathComponent("Documents/InterviewLab/Audio")
        .appendingPathComponent("entrevista-2026-07-27T20-12-00Z.wav")
    return FileManager.default.fileExists(atPath: caminho.path) ? caminho : nil
}

// MARK: - Decodificação

@Test("Decodificador entrega 16 kHz mono, reamostrando quando precisa")
func decodificadorReamostra() async throws {
    let pasta = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: pasta) }

    // 2 s de seno a 44,1 kHz.
    let taxa: Double = 44_100
    let formato = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: taxa, channels: 1, interleaved: false
    )!
    let destino = pasta.appendingPathComponent("tom.wav")
    // O `AVAudioFile` de escrita precisa ser liberado antes da leitura: ele só
    // finaliza o arquivo no `deinit`. Ler com ele ainda vivo devolve um arquivo
    // truncado, sem erro nenhum.
    do {
        let arquivo = try AVAudioFile(forWriting: destino, settings: formato.settings)
        let quadros = AVAudioFrameCount(taxa * 2)
        let buffer = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: quadros)!
        buffer.frameLength = quadros
        let canal = buffer.floatChannelData![0]
        let doisPi: Double = 2 * Double.pi
        for quadro in 0..<Int(quadros) {
            let fase: Double = doisPi * 440 * Double(quadro) / taxa
            canal[quadro] = Float(0.25 * sin(fase))
        }
        try arquivo.write(from: buffer)
    }

    let amostras = try await DecodificadorDeAudio.amostras(de: destino)
    // 2 s a 16 kHz ≈ 32.000 amostras.
    #expect(amostras.count > 31_000)
    #expect(amostras.count < 33_000)
    #expect(abs(DecodificadorDeAudio.duracao(de: amostras) - 2) < 0.1)
}

@Test("Decodificador em blocos não junta o áudio completo em memória")
func decodificadorEntregaBlocosOrdenados() async throws {
    let pasta = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: pasta) }

    // PCM cru torna a fronteira exata: quatro blocos de 5.000 amostras.
    let original = (0..<20_000).map { Float($0 % 100) / 100 }
    let destino = pasta.appendingPathComponent("longo.pcm")
    try original.withUnsafeBufferPointer { Data(buffer: $0) }.write(to: destino)

    var blocos: [DecodificadorDeAudio.Bloco] = []
    try await DecodificadorDeAudio.processarEmBlocos(
        de: destino, amostrasPorBloco: 5_000
    ) { bloco in
        blocos.append(bloco)
    }

    #expect(blocos.count == 4)
    #expect(blocos.map { $0.amostras.count } == [5_000, 5_000, 5_000, 5_000])
    #expect(blocos[0].inicio == 0)
    #expect(abs(blocos[1].inicio - 0.3125) < 0.000_001)
    #expect(blocos.flatMap(\.amostras) == original)
}

@Test("Decodificador de arquivo de áudio também respeita o tamanho dos blocos")
func decodificadorDeAudioEntregaBlocosOrdenados() async throws {
    let pasta = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: pasta) }

    let taxa: Double = 44_100
    let formato = AVAudioFormat(
        commonFormat: .pcmFormatFloat32, sampleRate: taxa, channels: 1, interleaved: false
    )!
    let destino = pasta.appendingPathComponent("tom-em-blocos.wav")
    do {
        let arquivo = try AVAudioFile(forWriting: destino, settings: formato.settings)
        let quadros = AVAudioFrameCount(taxa * 2)
        let buffer = AVAudioPCMBuffer(pcmFormat: formato, frameCapacity: quadros)!
        buffer.frameLength = quadros
        let canal = buffer.floatChannelData![0]
        for quadro in 0..<Int(quadros) {
            canal[quadro] = Float(0.25 * sin(2 * Double.pi * 440 * Double(quadro) / taxa))
        }
        try arquivo.write(from: buffer)
    }

    var blocos: [DecodificadorDeAudio.Bloco] = []
    try await DecodificadorDeAudio.processarEmBlocos(
        de: destino, amostrasPorBloco: 5_000
    ) { blocos.append($0) }

    #expect(blocos.count == 7)
    #expect(blocos.dropLast().allSatisfy { $0.amostras.count == 5_000 })
    #expect((blocos.last?.amostras.count ?? 0) > 1_000)
    #expect((blocos.last?.amostras.count ?? 5_000) < 5_000)
    #expect((31_000..<33_000).contains(blocos.reduce(0) { $0 + $1.amostras.count }))
    #expect(blocos.map(\.inicio) == [0, 0.3125, 0.625, 0.9375, 1.25, 1.5625, 1.875])
}

@Test("Tamanho de bloco inválido vira erro em vez de encerrar o processo")
func decodificadorRecusaBlocoVazio() async {
    await #expect(throws: ErroCaptura.self) {
        try await DecodificadorDeAudio.processarEmBlocos(
            de: URL(fileURLWithPath: "/arquivo-que-nao-sera-aberto.pcm"),
            amostrasPorBloco: 0
        ) { _ in }
    }
}

@Test("Arquivo .pcm cru é lido sem conversão")
func decodificadorPCMCru() async throws {
    let pasta = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: pasta) }

    let original: [Float] = (0..<16_000).map { Float($0 % 100) / 100 }
    let destino = pasta.appendingPathComponent("canal.pcm")
    try original.withUnsafeBufferPointer { Data(buffer: $0) }.write(to: destino)

    let lidas = try await DecodificadorDeAudio.amostras(de: destino)
    #expect(lidas.count == original.count)
    #expect(lidas.first == original.first)
    #expect(lidas.last == original.last)
    #expect(abs(DecodificadorDeAudio.duracao(de: lidas) - 1) < 0.001)
}

/// Monta um arquivo WAV RIFF/WAVE manualmente para testar o fast-path com
/// chunks intermediários (como `FLLR` do `AVAudioRecorder`) e formatos exatos.
private func montarWAV(
    audioFormat: UInt16,
    numChannels: UInt16,
    sampleRate: UInt32,
    bitsPerSample: UInt16,
    dadosAudio: Data,
    chunkExtraAntesDoData: (id: String, payload: Data)? = nil,
    declararTamanhoData: UInt32? = nil
) -> Data {
    func le16(_ v: UInt16) -> Data {
        Data([UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF)])
    }
    func le32(_ v: UInt32) -> Data {
        Data([UInt8(v & 0xFF), UInt8((v >> 8) & 0xFF), UInt8((v >> 16) & 0xFF), UInt8((v >> 24) & 0xFF)])
    }

    let blockAlign = numChannels * (bitsPerSample / 8)
    let byteRate = sampleRate * UInt32(blockAlign)

    var corpo = Data("WAVE".utf8)
    // Chunk "fmt "
    corpo.append(Data("fmt ".utf8))
    corpo.append(le32(16))
    corpo.append(le16(audioFormat))
    corpo.append(le16(numChannels))
    corpo.append(le32(sampleRate))
    corpo.append(le32(byteRate))
    corpo.append(le16(blockAlign))
    corpo.append(le16(bitsPerSample))

    // Chunk intermediário opcional (ex.: `FLLR` com tamanho ímpar para testar padding)
    if let extra = chunkExtraAntesDoData {
        corpo.append(Data(extra.id.utf8))
        corpo.append(le32(UInt32(extra.payload.count)))
        corpo.append(extra.payload)
        if extra.payload.count % 2 == 1 {
            corpo.append(0)
        }
    }

    // Chunk "data"
    corpo.append(Data("data".utf8))
    corpo.append(le32(declararTamanhoData ?? UInt32(dadosAudio.count)))
    corpo.append(dadosAudio)
    if dadosAudio.count % 2 == 1 {
        corpo.append(0)
    }

    var arquivo = Data("RIFF".utf8)
    arquivo.append(le32(UInt32(corpo.count)))
    arquivo.append(corpo)
    return arquivo
}

@Test("Fast-path WAV PCM Int16 16 kHz mono com chunk FLLR entrega blocos exatos")
func decodificadorFastPathWAVInt16ComFLLR() async throws {
    let pasta = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: pasta) }

    // 12.345 amostras Int16 incluindo extremos (-32768, 0, 32767) e rampa determinística.
    let amostrasInt16: [Int16] = (0..<12_345).map { i in
        switch i {
        case 0: Int16.min
        case 1: 0
        case 2: Int16.max
        case 3: 16_384
        case 4: -16_384
        default: Int16((i * 137) % 60_000 - 30_000)
        }
    }
    let dadosAudio = amostrasInt16.withUnsafeBufferPointer { Data(buffer: $0) }
    // Chunk `FLLR` com tamanho ímpar (27 bytes) para validar o padding `(size + 1) & ~1`.
    let wav = montarWAV(
        audioFormat: 1,
        numChannels: 1,
        sampleRate: 16_000,
        bitsPerSample: 16,
        dadosAudio: dadosAudio,
        chunkExtraAntesDoData: ("FLLR", Data(repeating: 0xAA, count: 27))
    )
    let destino = pasta.appendingPathComponent("gravacao_int16_fllr.wav")
    try wav.write(to: destino)

    #expect(DecodificadorDeAudio.ehWAVCanonico(destino))

    var blocos: [DecodificadorDeAudio.Bloco] = []
    try await DecodificadorDeAudio.processarEmBlocos(de: destino, amostrasPorBloco: 4_000) { bloco in
        blocos.append(bloco)
    }

    #expect(blocos.count == 4)
    #expect(blocos.map(\.amostras.count) == [4_000, 4_000, 4_000, 345])
    #expect(blocos[0].inicio == 0)
    #expect(abs(blocos[1].inicio - 0.25) < 1e-9)
    #expect(abs(blocos[2].inicio - 0.50) < 1e-9)
    #expect(abs(blocos[3].inicio - 0.75) < 1e-9)

    let lidas = blocos.flatMap(\.amostras)
    let esperadas = amostrasInt16.map { Float($0) / 32_768.0 }
    #expect(lidas.count == esperadas.count)
    for (obtida, esperada) in zip(lidas, esperadas) {
        #expect(abs(obtida - esperada) < 1e-6)
    }
}

@Test("Fast-path WAV PCM Float32 IEEE 16 kHz mono copia amostras sem conversão")
func decodificadorFastPathWAVFloat32() async throws {
    let pasta = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: pasta) }

    let originais: [Float] = (0..<8_500).map { i in
        Float(sin(2 * Double.pi * 330 * Double(i) / 16_000) * 0.5)
    }
    let dadosAudio = originais.withUnsafeBufferPointer { Data(buffer: $0) }
    let wav = montarWAV(
        audioFormat: 3,
        numChannels: 1,
        sampleRate: 16_000,
        bitsPerSample: 32,
        dadosAudio: dadosAudio,
        chunkExtraAntesDoData: ("FLLR", Data(repeating: 0, count: 16))
    )
    let destino = pasta.appendingPathComponent("gravacao_float32.wav")
    try wav.write(to: destino)

    #expect(DecodificadorDeAudio.ehWAVCanonico(destino))

    var blocos: [DecodificadorDeAudio.Bloco] = []
    try await DecodificadorDeAudio.processarEmBlocos(de: destino, amostrasPorBloco: 3_000) { bloco in
        blocos.append(bloco)
    }

    #expect(blocos.map(\.amostras.count) == [3_000, 3_000, 2_500])
    #expect(blocos.flatMap(\.amostras) == originais)
}

@Test("WAV fora do formato canônico (44,1 kHz ou corrompido) cai no fallback AVAssetReader")
func decodificadorFallbackWAVNaoCanonicoECorrompido() async throws {
    let pasta = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: pasta) }

    // 1) WAV 44,1 kHz Int16 mono: NÃO usa fast-path, mas decodifica via fallback.
    let taxa44: Double = 44_100
    let amostras44: [Int16] = (0..<Int(taxa44)).map { i in
        Int16(8_000 * sin(2 * Double.pi * 440 * Double(i) / taxa44))
    }
    let wav44 = montarWAV(
        audioFormat: 1,
        numChannels: 1,
        sampleRate: 44_100,
        bitsPerSample: 16,
        dadosAudio: amostras44.withUnsafeBufferPointer { Data(buffer: $0) }
    )
    let url44 = pasta.appendingPathComponent("nao_canonico_44k.wav")
    try wav44.write(to: url44)

    #expect(!DecodificadorDeAudio.ehWAVCanonico(url44))
    let reamostradas = try await DecodificadorDeAudio.amostras(de: url44)
    #expect((15_500..<16_500).contains(reamostradas.count))

    // 2) WAV truncado (declara `data` maior que o arquivo): rejeitado pelo fast-path.
    let wavTruncado = montarWAV(
        audioFormat: 1,
        numChannels: 1,
        sampleRate: 16_000,
        bitsPerSample: 16,
        dadosAudio: Data(repeating: 0, count: 100),
        declararTamanhoData: 50_000
    )
    let urlTruncado = pasta.appendingPathComponent("truncado.wav")
    try wavTruncado.write(to: urlTruncado)
    #expect(!DecodificadorDeAudio.ehWAVCanonico(urlTruncado))

    // 3) WAV corrompido (bytes aleatórios): rejeitado pelo fast-path e falha no fallback.
    let urlCorrompido = pasta.appendingPathComponent("corrompido.wav")
    try Data("NAO_E_RIFF_NEM_AUDIO".utf8).write(to: urlCorrompido)
    #expect(!DecodificadorDeAudio.ehWAVCanonico(urlCorrompido))
    await #expect(throws: ErroCaptura.self) {
        _ = try await DecodificadorDeAudio.amostras(de: urlCorrompido)
    }
}

private actor EstadoCancelamentoTeste {
    private var primeiraJanelaChegou: CheckedContinuation<Void, Never>?
    private var jaChegou = false
    private(set) var janelasRecebidas: [TimeInterval] = []
    private(set) var idiomasPassados: [String?] = []

    func registrarJanela(inicio: TimeInterval, idioma: String?) {
        janelasRecebidas.append(inicio)
        idiomasPassados.append(idioma)
        jaChegou = true
        if let cont = primeiraJanelaChegou {
            primeiraJanelaChegou = nil
            cont.resume()
        }
    }

    func aguardarPrimeiraJanela() async {
        if jaChegou { return }
        await withCheckedContinuation { cont in
            primeiraJanelaChegou = cont
        }
    }
}

@Test("Cancelamento no pipeline produtor-consumidor não vaza filaDoSilero", .timeLimit(.minutes(1)))
func cancelamentoProdutorConsumidorNaoVazaFilaDoSilero() async throws {
    let fixture = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/fala_ola_mundo.wav")

    // Duplica a fixture em um WAV 16 kHz Int16 mono para garantir várias janelas
    // com `limiteDaJanela: 0.5` e backpressure ativo (`capacidadeDaFila: 1`).
    let amostrasBase = try await DecodificadorDeAudio.amostras(de: fixture)
    var repetidas: [Int16] = []
    repetidas.reserveCapacity(amostrasBase.count * 3)
    for _ in 0..<3 {
        for amostra in amostrasBase {
            let escalada = max(-32_768.0, min(32_767.0, Double(amostra) * 32_768.0))
            repetidas.append(Int16(escalada))
        }
    }

    let pasta = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: pasta) }

    let url = pasta.appendingPathComponent("fala_longa.wav")
    let wav = montarWAV(
        audioFormat: 1,
        numChannels: 1,
        sampleRate: 16_000,
        bitsPerSample: 16,
        dadosAudio: repetidas.withUnsafeBufferPointer { Data(buffer: $0) }
    )
    try wav.write(to: url)

    let estado = EstadoCancelamentoTeste()
    let tarefa = Task<[Trecho], any Error> {
        try await WhisperEngine.transcreverEmFluxo(
            url,
            speaker: Speaker.eu,
            amostrasPorBloco: 4_000,
            limiteDaJanela: 0.5,
            capacidadeDaFila: 1
        ) { janela, idiomaAtual in
            await estado.registrarJanela(inicio: janela.inicio, idioma: idiomaAtual)
            // Segura o consumidor até a tarefa ser cancelada, forçando o produtor
            // a encher a fila e suspender por backpressure.
            try await Task.sleep(for: .seconds(30))
            return ([], "pt")
        }
    }

    await estado.aguardarPrimeiraJanela()
    // Pequena folga para o produtor preencher a fila limitada e suspender.
    try await Task.sleep(for: .milliseconds(50))
    tarefa.cancel()

    await #expect(throws: CancellationError.self) {
        _ = try await tarefa.value
    }

    // Se `sessao.cancelar()` não tiver liberado `filaDoSilero`, a chamada abaixo
    // travaria indefinidamente.
    let janelas = try await DetectorDeAtividadeDeVoz.janelasDeFala(nas: amostrasBase)
    #expect(!janelas.isEmpty)
}

@Test("Pipeline produtor-consumidor preserva ordem cronológica e trava o idioma")
func produtorConsumidorPreservaOrdemEIdioma() async throws {
    let fixture = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/fala_ola_mundo.wav")

    // Amplia para ~8s para ultrapassar `duracaoMinimaParaFixar` (5 s) na primeira janela.
    let base = try await DecodificadorDeAudio.amostras(de: fixture)
    var amostras: [Int16] = []
    amostras.reserveCapacity(base.count * 3)
    for _ in 0..<3 {
        for a in base {
            amostras.append(Int16(max(-32_768.0, min(32_767.0, Double(a) * 32_768.0))))
        }
    }
    let pasta = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: pasta) }

    let url = pasta.appendingPathComponent("fala_ordem_idioma.wav")
    let wav = montarWAV(
        audioFormat: 1,
        numChannels: 1,
        sampleRate: 16_000,
        bitsPerSample: 16,
        dadosAudio: amostras.withUnsafeBufferPointer { Data(buffer: $0) }
    )
    try wav.write(to: url)

    let estado = EstadoCancelamentoTeste()
    let trechos = try await WhisperEngine.transcreverEmFluxo(
        url,
        speaker: Speaker.eu,
        amostrasPorBloco: 16_000 * 3,
        limiteDaJanela: 5.5,
        capacidadeDaFila: 2
    ) { janela, idiomaAtual in
        await estado.registrarJanela(inicio: janela.inicio, idioma: idiomaAtual)
        let palavras = (0..<6).map { i in
            PalavraWhisper(start: Double(i) * 0.2, end: Double(i + 1) * 0.2, texto: "p\(i)")
        }
        let seg = SegmentoWhisper(start: 0, end: 1.2, texto: "p0 p1 p2 p3 p4 p5", palavras: palavras)
        // Primeira janela detecta "pt"; janelas seguintes já devem receber "pt".
        return ([seg], idiomaAtual ?? "pt")
    }

    let inicios = await estado.janelasRecebidas
    let idiomas = await estado.idiomasPassados
    #expect(inicios.count >= 2)
    #expect(zip(inicios, inicios.dropFirst()).allSatisfy { $0 < $1 })
    #expect(idiomas.first == Optional<String>.none)
    #expect(idiomas.dropFirst().allSatisfy { $0 == "pt" })
    #expect(trechos.count == inicios.count)
    #expect(zip(trechos, trechos.dropFirst()).allSatisfy { $0.start < $1.start })
}

// MARK: - Transcrição real

/// Testes com o Whisper real. A execução serial evita a disputa por
/// memória da GPU entre contextos independentes.
@Suite(.serialized)
struct TestesComModeloWhisper {
    @Test("WhisperEngine transcreve áudio real em PT-BR, in-process",
          .enabled(if: modeloWhisper != nil && audioDeTeste != nil),
          .timeLimit(.minutes(5)))
    func transcricaoReal() async throws {
        let engine = WhisperEngine(modelo: try #require(modeloWhisper))
        let trechos = try await engine.transcribe(try #require(audioDeTeste), speaker: Speaker.eu)

        #expect(trechos.count > 10)

        // Todo trecho tem tempo válido e crescente.
        var anterior: TimeInterval = -1
        for trecho in trechos {
            #expect(trecho.end >= trecho.start)
            #expect(trecho.start >= anterior)
            #expect(!trecho.texto.isEmpty)
            #expect(trecho.speaker == Speaker.eu)
            anterior = trecho.start
        }

        // Conteúdo reconhecível: o áudio fala de orçamento e prazo.
        let tudo = trechos.map(\.texto).joined(separator: " ").lowercased()
        #expect(tudo.contains("reunião"))
        #expect(tudo.contains("fornecedor"))
        // Números são o que mais quebra em ASR — este é o teste que importa.
        #expect(tudo.contains("1.730") || tudo.contains("1730"))

        // Palavras com timestamps próprios acompanham cada trecho: todas têm
        // texto, tempos válidos e ficam dentro do intervalo do trecho — a âncora
        // é do Whisper, não uma divisão forçada.
        let totalDePalavras = trechos.reduce(0) { $0 + $1.palavras.count }
        #expect(totalDePalavras > 50, "poucas palavras: \(totalDePalavras)")
        for trecho in trechos {
            #expect(!trecho.palavras.isEmpty, "trecho sem palavras: \(trecho.texto)")
            var anterior: TimeInterval = -1
            for palavra in trecho.palavras {
                #expect(!palavra.texto.isEmpty)
                #expect(palavra.end >= palavra.start)
                #expect(palavra.start >= trecho.start - 0.02)
                #expect(palavra.end <= trecho.end + 0.02)
                #expect(palavra.start >= anterior - 0.02)
                anterior = palavra.start
            }
        }

        await engine.descarregar()
    }

    @Test("Chamadas concorrentes ao mesmo contexto serializam sem corromper",
          .enabled(if: modeloWhisper != nil),
          .timeLimit(.minutes(5)))
    func contextoConcorrente() async throws {
        // `whisper_context` não é thread-safe. O ator tem que serializar.
        let contexto = ContextoWhisper(modelo: try #require(modeloWhisper))
        try await contexto.carregar()

        // 3 s de silêncio: barato, e o que importa aqui é não crashar nem vazar.
        let amostras = [Float](repeating: 0, count: 16_000 * 3)

        let resultados = await withTaskGroup(of: Int.self) { grupo in
            for _ in 0..<4 {
                grupo.addTask {
                    (try? await contexto.transcrever(amostras: amostras))?.count ?? -1
                }
            }
            var contagens: [Int] = []
            for await contagem in grupo { contagens.append(contagem) }
            return contagens
        }

        #expect(resultados.count == 4)
        // Nenhuma chamada pode ter falhado.
        #expect(resultados.allSatisfy { $0 >= 0 })
        #expect(await contexto.carregado)

        await contexto.descarregar()
        #expect(await !contexto.carregado)
    }

    @Test("Áudio vazio é recusado em vez de virar transcrição fantasma",
          .enabled(if: modeloWhisper != nil))
    func audioVazio() async throws {
        let contexto = ContextoWhisper(modelo: try #require(modeloWhisper))
        await #expect(throws: ErroWhisper.self) {
            _ = try await contexto.transcrever(amostras: [])
        }
    }

    @Test("Modelo inexistente falha ao carregar, sem crashar")
    func modeloInexistente() async {
        let contexto = ContextoWhisper(
            modelo: URL(fileURLWithPath: "/nao/existe/modelo.bin")
        )
        await #expect(throws: ErroWhisper.self) {
            try await contexto.carregar()
        }
    }
}

@Test("O idioma é fixado na primeira janela com fala suficiente e não muda mais (T-02)")
func idiomaDaTranscricaoEhFixadoUmaVez() {
    // Janela curta ou quase sem palavras: ainda não decide nada.
    #expect(IdiomaDaTranscricao.fixar(atual: nil, detectado: "es", duracaoDaJanela: 1.2, palavras: 2) == nil)
    #expect(IdiomaDaTranscricao.fixar(atual: nil, detectado: "gl", duracaoDaJanela: 20, palavras: 1) == nil)
    #expect(IdiomaDaTranscricao.fixar(atual: nil, detectado: nil, duracaoDaJanela: 20, palavras: 40) == nil)

    // A primeira janela com fala de verdade fixa o idioma…
    let fixado = IdiomaDaTranscricao.fixar(atual: nil, detectado: "pt", duracaoDaJanela: 20, palavras: 40)
    #expect(fixado == "pt")
    // …e uma janela ruidosa depois não o troca.
    #expect(IdiomaDaTranscricao.fixar(atual: fixado, detectado: "es", duracaoDaJanela: 30, palavras: 60) == "pt")

    // Idioma pedido por quem chama vale desde o começo.
    #expect(IdiomaDaTranscricao.fixar(atual: "en", detectado: "pt", duracaoDaJanela: 30, palavras: 60) == "en")
}
