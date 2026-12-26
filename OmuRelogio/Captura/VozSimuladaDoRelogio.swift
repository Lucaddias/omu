#if DEBUG
import AVFoundation

@MainActor
final class VozSimuladaDoRelogio {
    private let arquivo: AVAudioFile
    private let buffer: AVAudioPCMBuffer
    private let inicio = ContinuousClock.now

    private(set) var quadros: AVAudioFramePosition = 0
    var duracao: TimeInterval { Double(quadros) / AudioDoRelogio.taxa }

    init(url: URL) throws {
        arquivo = try AVAudioFile(
            forWriting: url, settings: AudioDoRelogio.pcm, commonFormat: .pcmFormatInt16, interleaved: true
        )
        guard let buffer = AVAudioPCMBuffer(pcmFormat: arquivo.processingFormat, frameCapacity: 1_600) else {
            throw CocoaError(.fileWriteUnknown)
        }
        self.buffer = buffer
    }

    func atualizar() throws {
        let decorrido = inicio.duration(to: .now).components
        let segundos = Double(decorrido.seconds) + Double(decorrido.attoseconds) / 1e18
        let alvo = AVAudioFramePosition(segundos * AudioDoRelogio.taxa)
        guard let canal = buffer.int16ChannelData?[0] else { throw CocoaError(.fileWriteUnknown) }
        while quadros < alvo {
            buffer.frameLength = AVAudioFrameCount(min(Int64(buffer.frameCapacity), alvo - quadros))
            for i in 0..<Int(buffer.frameLength) {
                let t = Double(quadros + Int64(i)) / AudioDoRelogio.taxa
                let fase = (t * 4).truncatingRemainder(dividingBy: 1)
                let envelope = sin(.pi * fase)
                let fundamental = 170 + 22 * sin(t * 5)
                let vogal = sin(2 * .pi * fundamental * t) * 0.55
                    + sin(4 * .pi * fundamental * t) * 0.30
                    + sin(8 * .pi * fundamental * t) * 0.15
                canal[i] = Int16(vogal * envelope * 12_000)
            }
            try arquivo.write(from: buffer)
            quadros += Int64(buffer.frameLength)
        }
    }
}
#endif
