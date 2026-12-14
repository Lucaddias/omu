import AVFoundation

/// Formatos de trabalho do Papagaio. Dois, com propósitos diferentes — ver
/// skill `papagaio-audio-capture`.
public enum FormatoAudio {
    /// O que o `whisper.cpp` consome e o que circula entre captura e mixagem:
    /// PCM Float32, mono, 16 kHz, não intercalado.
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

    /// Formato do microfone gravado pelo `AVAudioRecorder` — PCM de 16 bits
    /// a 16 kHz mono (o mesmo do Eko). WAV é o que preserva o áudio sem as
    /// perdas da codificação AAC mono de 16 kHz, e é a reprodução que deixava
    /// o Papagaio "abafado". Só o canal do sistema (que sai do tap em taxa
    /// nativa) é AAC — e em altas taxas, não rebaixado para 16 kHz.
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
