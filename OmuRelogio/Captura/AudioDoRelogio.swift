import AVFoundation
import Foundation

enum ErroDeGravacaoNoRelogio: LocalizedError {
    case semPermissao, semEspaco, microfone, curta

    var errorDescription: String? {
        switch self {
        case .semPermissao:
            "Permita o microfone em Ajustes › Privacidade e Segurança e tente de novo."
        case .semEspaco:
            "Libere pelo menos 200 MB no Apple Watch para gravar."
        case .microfone:
            "O microfone ficou indisponível. Tente continuar a gravação."
        case .curta:
            "Grave pelo menos um segundo para guardar a conversa."
        }
    }
}

enum AudioDoRelogio {
    static let taxa = 16_000.0
    static let pcm: [String: any Sendable] = [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: taxa,
        AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 16,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false,
    ]
    private static let aac: [String: any Sendable] = [
        AVFormatIDKey: kAudioFormatMPEG4AAC,
        AVSampleRateKey: taxa,
        AVNumberOfChannelsKey: 1,
        AVEncoderBitRateKey: 32_000,
    ]

    static func partes(em pasta: URL) -> [URL] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: pasta, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.lastPathComponent.hasPrefix("parte-") && $0.pathExtension == "wav" }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    static func proximaParte(em pasta: URL) -> URL {
        let ultimo = partes(em: pasta).last
            .flatMap { Int($0.deletingPathExtension().lastPathComponent.dropFirst("parte-".count)) } ?? 0
        return pasta.appending(path: "parte-\(ultimo + 1).wav")
    }

    static func finalizar(em pasta: URL) throws -> (FormatoDeAudioDoRelogio, TimeInterval) {
        let partes = partes(em: pasta)
        var legiveis: [URL] = []
        var total: AVAudioFramePosition = 0
        for parte in partes {
            try ReparoDeWAV.reparar(parte)
            if try parte.resourceValues(forKeys: [.fileSizeKey]).fileSize == 0 { continue }
            let entrada = try AVAudioFile(forReading: parte)
            if entrada.length > 0 {
                total += entrada.length
                legiveis.append(parte)
            }
        }
        let duracao = Double(total) / taxa
        guard duracao >= 1 else { throw ErroDeGravacaoNoRelogio.curta }

        do {
            try escrever(legiveis, em: pasta, formato: .m4a)
            return (.m4a, duracao)
        } catch {
            try escrever(legiveis, em: pasta, formato: .wav)
            return (.wav, duracao)
        }
    }

    private static func escrever(
        _ partes: [URL], em pasta: URL, formato: FormatoDeAudioDoRelogio
    ) throws {
        let temporario = pasta.appending(path: "convertendo.\(formato.rawValue)")
        let destino = pasta.appending(path: "audio.\(formato.rawValue)")
        let arquivos = FileManager.default
        defer { try? arquivos.removeItem(at: temporario) }

        try converter(partes, para: temporario, formato: formato)
        if arquivos.fileExists(atPath: destino.path) {
            _ = try arquivos.replaceItemAt(destino, withItemAt: temporario)
        } else {
            try arquivos.moveItem(at: temporario, to: destino)
        }
    }

    private static func converter(
        _ partes: [URL], para destino: URL, formato: FormatoDeAudioDoRelogio
    ) throws {
        let ajustes = formato == .m4a ? aac : pcm
        let saida: AVAudioFile
        if formato == .m4a {
            saida = try AVAudioFile(forWriting: destino, settings: ajustes)
        } else {
            saida = try AVAudioFile(
                forWriting: destino, settings: ajustes, commonFormat: .pcmFormatInt16, interleaved: true
            )
        }
        guard let buffer = AVAudioPCMBuffer(pcmFormat: saida.processingFormat, frameCapacity: 16_000) else {
            throw CocoaError(.fileWriteUnknown)
        }
        for parte in partes {
            let entrada = try AVAudioFile(
                forReading: parte,
                commonFormat: saida.processingFormat.commonFormat,
                interleaved: saida.processingFormat.isInterleaved
            )
            while entrada.framePosition < entrada.length {
                try entrada.read(into: buffer)
                guard buffer.frameLength > 0 else { throw CocoaError(.fileReadCorruptFile) }
                try saida.write(from: buffer)
            }
        }
    }
}
