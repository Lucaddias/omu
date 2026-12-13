import Accelerate
import AVFoundation
import Foundation

/// Lê qualquer arquivo de áudio e devolve amostras no formato que o Whisper
/// consome: PCM Float32 **mono 16 kHz**.
///
/// A decodificação foi portada do `AudioSampleLoader` do Eko: usa
/// `AVAssetReader` em vez de `AVAudioFile` + `AVAudioConverter`. O
/// `AVAudioFile`/`ExtAudioFile` falha ao decodificar certos contêineres
/// AAC/.m4a "fora do padrão" (mesmo quando o `AVPlayer` toca o arquivo sem
/// problema); o `AVAssetReader` usa o MESMO pipeline de decodificação do
/// `AVPlayer`, pedindo direto PCM Float32 16 kHz mono como `outputSettings`
/// — ele mesmo resolve o resample/downmix internamente.
///
/// O Whisper não reamostra por conta própria — mandar 48 kHz produz uma
/// transcrição de lixo, não um erro. Por isso a conversão é obrigatória aqui.
public enum DecodificadorDeAudio {
    /// Arquivos `.pcm` legados do Papagaio são Float32 mono 16 kHz crus. Ler
    /// é só reinterpretar os bytes.
    public static let extensaoCrua = "pcm"

    /// Um trecho já normalizado para PCM Float32 mono a 16 kHz.
    ///
    /// A leitura em blocos é o caminho usado pela transcrição. Manter uma
    /// reunião inteira em `[Float]` fazia uma hora de áudio ocupar centenas de
    /// MiB antes mesmo de o Whisper começar a trabalhar.
    public struct Bloco: Sendable {
        public let inicio: TimeInterval
        public let amostras: [Float]

        public init(inicio: TimeInterval, amostras: [Float]) {
            self.inicio = inicio
            self.amostras = amostras
        }
    }

    public static func amostras(de url: URL) async throws -> [Float] {
        if url.pathExtension.lowercased() == extensaoCrua {
            return try amostrasCruas(de: url)
        }
        return try await amostrasDecodificadas(de: url)
    }

    /// Decodifica e entrega PCM canônico em blocos, sem acumular o arquivo
    /// inteiro. O callback é serial: quem consome um bloco pode concluir VAD e
    /// Whisper antes de o próximo ocupar memória.
    public static func processarEmBlocos(
        de url: URL,
        amostrasPorBloco: Int = Int(FormatoAudio.taxaCanonica * 60),
        acao: (Bloco) async throws -> Void
    ) async throws {
        guard amostrasPorBloco > 0 else {
            throw ErroCaptura.arquivoInvalido("o bloco de decodificação precisa ter amostras")
        }
        if url.pathExtension.lowercased() == extensaoCrua {
            try await processarPCMCru(
                de: url, amostrasPorBloco: amostrasPorBloco, acao: acao
            )
            return
        }
        if try await tentarProcessarWAVCanonico(
            de: url, amostrasPorBloco: amostrasPorBloco, acao: acao
        ) {
            return
        }
        try await processarAudioDecodificado(
            de: url, amostrasPorBloco: amostrasPorBloco, acao: acao
        )
    }

    private static func amostrasCruas(de url: URL) throws -> [Float] {
        let dados = try Data(contentsOf: url, options: .mappedIfSafe)
        guard !dados.isEmpty else { return [] }
        return dados.withUnsafeBytes { bruto in
            Array(bruto.bindMemory(to: Float.self))
        }
    }

    private static func amostrasDecodificadas(de url: URL) async throws -> [Float] {
        var resultado: [Float] = []
        let usouAtalho = try await tentarProcessarWAVCanonico(
            de: url, amostrasPorBloco: 16_000 * 60
        ) { bloco in
            resultado.append(contentsOf: bloco.amostras)
        }
        if !usouAtalho {
            try await processarAudioDecodificado(de: url, amostrasPorBloco: 16_000 * 60) { bloco in
                resultado.append(contentsOf: bloco.amostras)
            }
        }
        guard !resultado.isEmpty else {
            throw ErroCaptura.arquivoInvalido("\(url.lastPathComponent) está vazio")
        }
        return resultado
    }

    // MARK: - Caminho rápido WAV PCM canônico (16 kHz mono)

    private enum FormatoWAVCanonico {
        case pcmInt16
        case pcmFloat32

        var bytesPorAmostra: Int {
            switch self {
            case .pcmInt16: 2
            case .pcmFloat32: 4
            }
        }
    }

    private struct CabecalhoWAVCanonico {
        let formato: FormatoWAVCanonico
        let inicioDosDados: UInt64
        let tamanhoDosDados: UInt64
    }

    /// Indica se o arquivo é elegível para o caminho rápido WAV PCM 16 kHz mono.
    static func ehWAVCanonico(_ url: URL) -> Bool {
        guard url.pathExtension.lowercased() == "wav",
              let arquivo = try? FileHandle(forReadingFrom: url)
        else { return false }
        defer { try? arquivo.close() }
        return analisarCabecalhoWAVCanonico(arquivo) != nil
    }

    /// Lê diretamente um WAV RIFF/WAVE PCM 16 kHz mono (Int16 ou Float32 IEEE),
    /// sem passar por `AVURLAsset`/`AVAssetReader`. Qualquer arquivo fora desse
    /// formato ou com cabeçalho incoerente devolve `false` para cair no fallback.
    private static func tentarProcessarWAVCanonico(
        de url: URL,
        amostrasPorBloco: Int,
        acao: (Bloco) async throws -> Void
    ) async throws -> Bool {
        guard url.pathExtension.lowercased() == "wav",
              let arquivo = try? FileHandle(forReadingFrom: url)
        else { return false }
        defer { try? arquivo.close() }

        guard let cabecalho = analisarCabecalhoWAVCanonico(arquivo) else { return false }

        let bytesPorAmostra = cabecalho.formato.bytesPorAmostra
        let (bytesPorBloco, overflow) = amostrasPorBloco.multipliedReportingOverflow(by: bytesPorAmostra)
        guard !overflow, bytesPorBloco > 0 else { return false }

        try arquivo.seek(toOffset: cabecalho.inicioDosDados)
        var bytesRestantes = cabecalho.tamanhoDosDados
        var amostrasEntregues = 0

        while bytesRestantes > 0 {
            let bytesParaLer = Int(min(bytesRestantes, UInt64(bytesPorBloco)))
            let dados = try lerExato(arquivo, quantidade: bytesParaLer, nome: url.lastPathComponent)
            let quantidade = bytesParaLer / bytesPorAmostra

            let amostras: [Float]
            switch cabecalho.formato {
            case .pcmInt16:
                amostras = converterInt16ParaFloat(dados, quantidade: quantidade)
            case .pcmFloat32:
                amostras = converterFloat32(dados, quantidade: quantidade)
            }

            let inicio = TimeInterval(amostrasEntregues) / FormatoAudio.taxaCanonica
            try await acao(Bloco(inicio: inicio, amostras: amostras))
            amostrasEntregues += quantidade
            bytesRestantes -= UInt64(bytesParaLer)
        }
        return true
    }

    /// O gravador grava o tamanho definitivo do chunk data somente ao encerrar.
    /// No arquivo em andamento só precisamos do deslocamento, nunca do tamanho.
    static func inicioDoMicrofoneEmGravacao(_ arquivo: FileHandle) -> UInt64? {
        guard let cabecalho = analisarCabecalhoWAVCanonico(arquivo, gravando: true),
              case .pcmInt16 = cabecalho.formato else { return nil }
        return cabecalho.inicioDosDados
    }

    private static func analisarCabecalhoWAVCanonico(
        _ arquivo: FileHandle, gravando: Bool = false
    ) -> CabecalhoWAVCanonico? {
        guard let tamanhoArquivo = try? arquivo.seekToEnd(), tamanhoArquivo >= 12 else { return nil }
        guard (try? arquivo.seek(toOffset: 0)) != nil,
              let inicio = try? arquivo.read(upToCount: 12),
              inicio.count == 12
        else { return nil }

        let i0 = inicio.startIndex
        guard inicio[i0..<(i0 + 4)].elementsEqual("RIFF".utf8),
              inicio[(i0 + 8)..<(i0 + 12)].elementsEqual("WAVE".utf8)
        else { return nil }

        var formato: FormatoWAVCanonico?
        var inicioDosDados: UInt64?
        var tamanhoDosDados: UInt64?

        // Percorre chunks respeitando alinhamento par `(tamanho + 1) & ~1`
        // (ex.: `AVAudioRecorder` insere `FLLR` antes do `data`).
        var posicao: UInt64 = 12
        while posicao + 8 <= tamanhoArquivo {
            guard (try? arquivo.seek(toOffset: posicao)) != nil,
                  let cabecalho = try? arquivo.read(upToCount: 8),
                  cabecalho.count == 8
            else { return nil }

            let base = cabecalho.startIndex
            let id = cabecalho[base..<(base + 4)]
            let tamanhoChunk = lerUInt32LE(cabecalho, offset: 4)
            let inicioConteudo = posicao + 8

            if id.elementsEqual("fmt ".utf8) {
                guard tamanhoChunk >= 16,
                      inicioConteudo + UInt64(tamanhoChunk) <= tamanhoArquivo,
                      let fmt = try? arquivo.read(upToCount: 16),
                      fmt.count == 16
                else { return nil }

                let audioFormat = lerUInt16LE(fmt, offset: 0)
                let numChannels = lerUInt16LE(fmt, offset: 2)
                let sampleRate = lerUInt32LE(fmt, offset: 4)
                let blockAlign = lerUInt16LE(fmt, offset: 12)
                let bitsPerSample = lerUInt16LE(fmt, offset: 14)

                guard numChannels == 1, sampleRate == UInt32(FormatoAudio.taxaCanonica) else {
                    return nil
                }
                if audioFormat == 1, bitsPerSample == 16, blockAlign == 2 {
                    formato = .pcmInt16
                } else if audioFormat == 3, bitsPerSample == 32, blockAlign == 4 {
                    formato = .pcmFloat32
                } else {
                    return nil
                }
            } else if id.elementsEqual("data".utf8) {
                if gravando, let formato {
                    return CabecalhoWAVCanonico(
                        formato: formato, inicioDosDados: inicioConteudo, tamanhoDosDados: 0
                    )
                }
                guard tamanhoChunk > 0,
                      inicioConteudo + UInt64(tamanhoChunk) <= tamanhoArquivo
                else { return nil }
                inicioDosDados = inicioConteudo
                tamanhoDosDados = UInt64(tamanhoChunk)
            }

            if formato != nil && inicioDosDados != nil {
                break
            }

            let tamanhoPadded = (UInt64(tamanhoChunk) + 1) & ~UInt64(1)
            let (proxima, overflow) = inicioConteudo.addingReportingOverflow(tamanhoPadded)
            if overflow || proxima > tamanhoArquivo {
                break
            }
            posicao = proxima
        }

        guard let formato, let inicioDosDados, let tamanhoDosDados else { return nil }
        guard tamanhoDosDados > 0,
              tamanhoDosDados.isMultiple(of: UInt64(formato.bytesPorAmostra))
        else { return nil }

        return CabecalhoWAVCanonico(
            formato: formato,
            inicioDosDados: inicioDosDados,
            tamanhoDosDados: tamanhoDosDados
        )
    }

    private static func lerExato(_ arquivo: FileHandle, quantidade: Int, nome: String) throws -> Data {
        guard let primeiro = try arquivo.read(upToCount: quantidade), !primeiro.isEmpty else {
            throw ErroCaptura.arquivoInvalido("\(nome) terminou antes do fim dos dados WAV")
        }
        if primeiro.count == quantidade {
            return primeiro
        }
        var acumulado = Data()
        acumulado.reserveCapacity(quantidade)
        acumulado.append(primeiro)
        while acumulado.count < quantidade {
            guard let proximo = try arquivo.read(upToCount: quantidade - acumulado.count),
                  !proximo.isEmpty
            else {
                throw ErroCaptura.arquivoInvalido("\(nome) terminou antes do fim dos dados WAV")
            }
            acumulado.append(proximo)
        }
        return acumulado
    }

    private static func converterInt16ParaFloat(_ dados: Data, quantidade: Int) -> [Float] {
        guard quantidade > 0 else { return [] }
        var amostras = [Float](repeating: 0, count: quantidade)
        var escala: Float = 1.0 / 32768.0
        amostras.withUnsafeMutableBufferPointer { destino in
            guard let destinoBase = destino.baseAddress else { return }
            dados.withUnsafeBytes { bruto in
                guard let origemBase = bruto.baseAddress else { return }
                if Int(bitPattern: origemBase).isMultiple(of: MemoryLayout<Int16>.alignment) {
                    let int16Ptr = origemBase.assumingMemoryBound(to: Int16.self)
                    vDSP_vflt16(int16Ptr, 1, destinoBase, 1, vDSP_Length(quantidade))
                } else {
                    var alinhado = [Int16](repeating: 0, count: quantidade)
                    _ = alinhado.withUnsafeMutableBytes {
                        memcpy($0.baseAddress!, origemBase, quantidade * MemoryLayout<Int16>.size)
                    }
                    vDSP_vflt16(alinhado, 1, destinoBase, 1, vDSP_Length(quantidade))
                }
            }
            vDSP_vsmul(destinoBase, 1, &escala, destinoBase, 1, vDSP_Length(quantidade))
        }
        return amostras
    }

    private static func converterFloat32(_ dados: Data, quantidade: Int) -> [Float] {
        guard quantidade > 0 else { return [] }
        var amostras = [Float](repeating: 0, count: quantidade)
        amostras.withUnsafeMutableBytes { destino in
            _ = dados.copyBytes(to: destino, count: quantidade * MemoryLayout<Float>.size)
        }
        return amostras
    }

    private static func lerUInt16LE(_ dados: Data, offset: Int) -> UInt16 {
        let i = dados.startIndex + offset
        return UInt16(dados[i]) | (UInt16(dados[i + 1]) << 8)
    }

    private static func lerUInt32LE(_ dados: Data, offset: Int) -> UInt32 {
        let i = dados.startIndex + offset
        return UInt32(dados[i])
            | (UInt32(dados[i + 1]) << 8)
            | (UInt32(dados[i + 2]) << 16)
            | (UInt32(dados[i + 3]) << 24)
    }

    private static func processarPCMCru(
        de url: URL,
        amostrasPorBloco: Int,
        acao: (Bloco) async throws -> Void
    ) async throws {
        let arquivo = try FileHandle(forReadingFrom: url)
        defer { try? arquivo.close() }

        var amostrasEntregues = 0
        let bytesPorBloco = amostrasPorBloco * MemoryLayout<Float>.size
        while let dados = try arquivo.read(upToCount: bytesPorBloco), !dados.isEmpty {
            guard dados.count.isMultiple(of: MemoryLayout<Float>.size) else {
                throw ErroCaptura.arquivoInvalido("\(url.lastPathComponent) tem PCM truncado")
            }
            let amostras = dados.withUnsafeBytes { bruto in
                Array(bruto.bindMemory(to: Float.self))
            }
            let inicio = TimeInterval(amostrasEntregues) / FormatoAudio.taxaCanonica
            try await acao(Bloco(inicio: inicio, amostras: amostras))
            amostrasEntregues += amostras.count
        }
    }

    private static func processarAudioDecodificado(
        de url: URL,
        amostrasPorBloco: Int,
        acao: (Bloco) async throws -> Void
    ) async throws {
        let asset = AVURLAsset(url: url)

        let trilhas: [AVAssetTrack]
        do {
            trilhas = try await asset.loadTracks(withMediaType: .audio)
        } catch {
            throw ErroCaptura.arquivoInvalido("loadTracks falhou: \(error.localizedDescription)")
        }
        guard let trilha = trilhas.first else {
            throw ErroCaptura.arquivoInvalido("\(url.lastPathComponent) não tem trilha de áudio")
        }

        let saidaTrilha = AVAssetReaderTrackOutput(
            track: trilha,
            outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: FormatoAudio.taxaCanonica,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 32,
                AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsNonInterleaved: true,
                AVLinearPCMIsBigEndianKey: false,
            ]
        )
        saidaTrilha.alwaysCopiesSampleData = false

        let leitor: AVAssetReader
        do {
            leitor = try AVAssetReader(asset: asset)
        } catch {
            throw ErroCaptura.arquivoInvalido("AVAssetReader não inicializou: \(error.localizedDescription)")
        }
        guard leitor.canAdd(saidaTrilha) else {
            throw ErroCaptura.arquivoInvalido("AVAssetReader recusou a trilha de áudio")
        }
        leitor.add(saidaTrilha)

        guard leitor.startReading() else {
            throw ErroCaptura.arquivoInvalido(
                leitor.error?.localizedDescription ?? "startReading falhou sem detalhe"
            )
        }

        var pendentes: [Float] = []
        pendentes.reserveCapacity(amostrasPorBloco)
        var amostrasEntregues = 0
        while let buffer = saidaTrilha.copyNextSampleBuffer() {
            defer { CMSampleBufferInvalidate(buffer) }
            guard let bloco = CMSampleBufferGetDataBuffer(buffer) else { continue }
            let bytes = CMBlockBufferGetDataLength(bloco)
            guard bytes > 0 else { continue }

            let quantidade = bytes / MemoryLayout<Float>.size
            var pedaco = [Float](repeating: 0, count: quantidade)
            let status = pedaco.withUnsafeMutableBytes { bruto -> OSStatus in
                CMBlockBufferCopyDataBytes(
                    bloco, atOffset: 0, dataLength: bytes, destination: bruto.baseAddress!
                )
            }
            guard status == noErr else {
                throw ErroCaptura.arquivoInvalido("CMBlockBufferCopyDataBytes: OSStatus \(status)")
            }
            var inicioDoPedaco = 0
            while inicioDoPedaco < pedaco.count {
                let vagas = amostrasPorBloco - pendentes.count
                let quantidadeParaCopiar = min(vagas, pedaco.count - inicioDoPedaco)
                pendentes.append(contentsOf: pedaco[inicioDoPedaco..<(inicioDoPedaco + quantidadeParaCopiar)])
                inicioDoPedaco += quantidadeParaCopiar

                guard pendentes.count == amostrasPorBloco else { continue }
                let inicio = TimeInterval(amostrasEntregues) / FormatoAudio.taxaCanonica
                try await acao(Bloco(inicio: inicio, amostras: pendentes))
                amostrasEntregues += pendentes.count
                pendentes.removeAll(keepingCapacity: true)
            }
        }

        if leitor.status == .failed {
            throw ErroCaptura.arquivoInvalido(
                leitor.error?.localizedDescription ?? "AVAssetReader terminou com falha"
            )
        }

        if !pendentes.isEmpty {
            let inicio = TimeInterval(amostrasEntregues) / FormatoAudio.taxaCanonica
            try await acao(Bloco(inicio: inicio, amostras: pendentes))
        }
    }

    /// Duração em segundos de um vetor de amostras no formato canônico.
    public static func duracao(de amostras: [Float]) -> TimeInterval {
        TimeInterval(amostras.count) / FormatoAudio.taxaCanonica
    }
}
