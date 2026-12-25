import AVFoundation
import Foundation

/// Do `AVAudioRecorder`, só o que a sessão usa.
@MainActor
protocol GravadorDeAudio: AnyObject {
    var delegate: (any AVAudioRecorderDelegate)? { get set }
    var isRecording: Bool { get }
    var currentTime: TimeInterval { get }
    func record() -> Bool
    func pause()
    func stop()
    func updateMeters()
    func averagePower(forChannel channelNumber: Int) -> Float
    func peakPower(forChannel channelNumber: Int) -> Float
}

extension AVAudioRecorder: GravadorDeAudio {}

/// O microfone, a sessão de áudio e o disco vistos pela `SessaoGravacao`. Os testes trocam por um aparelho de
/// mentira, sem permissão nem hardware.
@MainActor
struct AparelhoDeCaptura {
    var pedirPermissao: () async -> Bool
    /// Pronto para gravar na URL, que é criada ou sobrescrita.
    var criarGravador: (URL) async throws -> any GravadorDeAudio
    #if os(iOS)
    var ativarSessao: () async throws -> Void
    var desativarSessao: () async -> Void
    /// Bytes que cabem no disco; `nil` quando o sistema não diz.
    var espacoLivre: (URL) async -> Int64?
    /// De quanto em quanto tempo conferir o disco durante a gravação.
    var intervaloDaVigia: Duration
    #endif

    #if os(macOS)
    static var real: AparelhoDeCaptura {
        AparelhoDeCaptura(
            pedirPermissao: AudioBiblioteca.pedirPermissaoDeMicrofone,
            criarGravador: {
                let gravador = try AVAudioRecorder(url: $0, settings: FormatoAudio.microfoneWAV)
                gravador.isMeteringEnabled = true
                gravador.prepareToRecord()
                return gravador
            }
        )
    }
    #else
    static var real: AparelhoDeCaptura {
        AparelhoDeCaptura(
            pedirPermissao: AudioBiblioteca.pedirPermissaoDeMicrofone,
            criarGravador: { try await prepararGravador($0) },
            ativarSessao: { try await ativarSessaoDeAudio() },
            desativarSessao: { await desativarSessaoDeAudio() },
            espacoLivre: { await Armazenamento.espacoLivre(em: $0) },
            intervaloDaVigia: .seconds(10)
        )
    }

    // Fora da main: acordar o hardware leva centenas de milissegundos (mais ainda com fone Bluetooth) e
    // travaria a tela bem no toque do botão de gravar.

    private nonisolated static func prepararGravador(_ url: URL) async throws -> sending AVAudioRecorder {
        let gravador = try AVAudioRecorder(url: url, settings: FormatoAudio.microfoneWAV)
        gravador.isMeteringEnabled = true
        gravador.prepareToRecord()
        return gravador
    }

    private nonisolated static func ativarSessaoDeAudio() async throws {
        let sessao = AVAudioSession.sharedInstance()
        try sessao.setCategory(
            .playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP]
        )
        // Uma ligação que só toca e é recusada nem chega a cortar a gravação.
        try? sessao.setPrefersNoInterruptionsFromSystemAlerts(true)
        try sessao.setActive(true)
    }

    private nonisolated static func desativarSessaoDeAudio() async {
        let sessao = AVAudioSession.sharedInstance()
        try? sessao.setPrefersNoInterruptionsFromSystemAlerts(false)
        try? sessao.setActive(false, options: .notifyOthersOnDeactivation)
    }
    #endif
}

extension Armazenamento {
    /// Quanto o sistema consegue liberar para algo que a pessoa pediu, contando o que ele pode apagar sozinho.
    static func espacoLivre(em url: URL) async -> Int64? {
        // A pasta pode ainda não existir: vale o volume de quem já existe acima dela.
        var existente = url
        while !FileManager.default.fileExists(atPath: existente.path), existente.pathComponents.count > 1 {
            existente.deleteLastPathComponent()
        }
        let valores = try? existente.resourceValues(forKeys: [
            .volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey,
        ])
        // Alguns volumes respondem zero ao primeiro mesmo com espaço de sobra.
        return [valores?.volumeAvailableCapacityForImportantUsage, valores?.volumeAvailableCapacity.map(Int64.init)]
            .compactMap(\.self).max()
    }
}
