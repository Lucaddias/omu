import AVFoundation

/// Formatos de trabalho do Papagaio. Dois, com propósitos diferentes — ver skill `papagaio-audio-capture`.
public enum FormatoAudio {
    /// O que o `whisper.cpp` consome e o que circula entre captura e mixagem: PCM Float32, mono, 16 kHz, não
    /// intercalado.
    public static let taxaCanonica: Double = 16_000

    public static var canonico: AVAudioFormat {
        // Falha só se os parâmetros forem inválidos — não são, são constantes.
        AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: taxaCanonica,
            channels: 1,
            interleaved: false
        )!
    }

    /// O microfone usa WAV PCM mono a 16 kHz para evitar perdas do AAC nessa taxa. O AAC do sistema usa a
    /// taxa alta do tap.
    public static var microfoneWAV: [String: Any] {
        [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: taxaCanonica,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsFloatKey: false,
        ]
    }
}
