import Foundation

public enum MotorDeTranscricao: String, CaseIterable, Sendable {
    case apple, whisper

    public static func escolhido(em defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: "motorDeTranscricao").flatMap(Self.init(rawValue:)) ?? .apple
    }

    public func guardar(em defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: "motorDeTranscricao")
    }
}

/// Perfis multilíngues ordenados por bytes, sem presumir uma ordem de WER.
/// A revisão de cada binário é fixa para que o hash não dependa de main.
public enum ModeloWhisper: String, CaseIterable, Sendable {
    case tiny, base, small, turbo

    public var nome: String {
        switch self {
        case .tiny: "Tiny"
        case .base: "Base"
        case .small: "Small"
        case .turbo: "Large v3 Turbo"
        }
    }

    public var peso: PesoDeModelo {
        switch self {
        case .tiny:
            Self.quantizado("ggml-tiny-q5_1.bin", bytes: 32_152_673,
                sha256: "818710568da3ca15689e31a743197b520007872ff9576237bda97bd1b469c3d7")
        case .base:
            Self.quantizado("ggml-base-q5_1.bin", bytes: 59_707_625,
                sha256: "422f1ae452ade6f30a004d7e5c6a43195e4433bc370bf23fac9cc591f01a8898")
        case .small:
            Self.quantizado("ggml-small-q5_1.bin", bytes: 190_085_487,
                sha256: "ae85e4a935d7a567bd102fe55afc16bb595bdb618e11b2fc7591bc08120411bb")
        case .turbo:
            Pesos.whisperLargeV3TurboQ5
        }
    }

    private static func quantizado(_ nome: String, bytes: Int64, sha256: String) -> PesoDeModelo {
        let base = URL(string: "https://huggingface.co/ggerganov/whisper.cpp/resolve/5359861c739e955e79d9a303bcbc70fb988958b1/")!
        return PesoDeModelo(nomeArquivo: nome, bytes: bytes, sha256: sha256, url: base.appendingPathComponent(nome))
    }

    /// Reutiliza o peso das instalações anteriores quando Whisper é ativado.
    public static func escolhido(em defaults: UserDefaults = .standard) -> Self {
        defaults.string(forKey: "modeloWhisper").flatMap(Self.init(rawValue:)) ?? .turbo
    }

    public func guardar(em defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: "modeloWhisper")
    }
}
