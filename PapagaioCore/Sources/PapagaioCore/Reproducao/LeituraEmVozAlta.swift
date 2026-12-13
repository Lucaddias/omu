import AVFoundation
import Observation

/// O mínimo do `AVSpeechSynthesizer` que a leitura usa. Existe para os testes
/// trocarem o sintetizador por um que não toca som.
public protocol SintetizadorDeFala: AnyObject {
    var delegate: (any AVSpeechSynthesizerDelegate)? { get set }
    func speak(_ utterance: AVSpeechUtterance)
    @discardableResult func stopSpeaking(at boundary: AVSpeechBoundary) -> Bool
}

extension AVSpeechSynthesizer: SintetizadorDeFala {}

/// Usa apenas as vozes do sistema. O texto só é lido após uma ação explícita.
@MainActor @Observable
public final class LeituraEmVozAlta: NSObject, AVSpeechSynthesizerDelegate {
    public private(set) var lendo = false
    @ObservationIgnored private let sintetizador: any SintetizadorDeFala
    @ObservationIgnored private var ultima: ObjectIdentifier?

    public override convenience init() {
        self.init(sintetizador: AVSpeechSynthesizer())
    }

    init(sintetizador: any SintetizadorDeFala) {
        self.sintetizador = sintetizador
        super.init()
        sintetizador.delegate = self
    }

    /// - Parameter idioma: BCP-47 da voz. Sem ele, a voz segue o idioma do
    ///   próprio texto: uma transcrição em português num sistema em inglês não
    ///   pode sair lida com a pronúncia inglesa.
    public func ler(_ trechos: [Trecho], idioma: String? = nil) {
        parar()
        for fala in Self.falas(para: trechos, idioma: idioma) {
            ultima = ObjectIdentifier(fala)
            lendo = true
            sintetizador.speak(fala)
        }
    }

    public func parar() {
        ultima = nil
        lendo = false
        sintetizador.stopSpeaking(at: .immediate)
    }

    /// Uma fala por trecho com texto, todas com a mesma voz.
    nonisolated static func falas(para trechos: [Trecho], idioma: String? = nil) -> [AVSpeechUtterance] {
        let textos = trechos
            .map { $0.texto.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard !textos.isEmpty else { return [] }
        let voz = voz(
            idioma: idioma,
            detectado: DetectorDeIdiomaDaTranscricao.detectar(em: textos.joined(separator: " "))
        )
        return textos.map {
            let fala = AVSpeechUtterance(string: $0)
            fala.voice = voz
            return fala
        }
    }

    /// Prioridade: idioma pedido; idioma do sistema se for o mesmo do texto;
    /// uma voz instalada no idioma do texto, de preferência da região do
    /// sistema; por fim, a voz do sistema.
    nonisolated static func voz(
        idioma: String?,
        detectado: String?,
        sistema: String = AVSpeechSynthesisVoice.currentLanguageCode(),
        regiao: String? = Locale.current.region?.identifier,
        instaladas: [String] = AVSpeechSynthesisVoice.speechVoices().map(\.language)
    ) -> AVSpeechSynthesisVoice? {
        AVSpeechSynthesisVoice(language: idiomaDaVoz(
            idioma: idioma, detectado: detectado, sistema: sistema, regiao: regiao, instaladas: instaladas
        ))
    }

    nonisolated static func idiomaDaVoz(
        idioma: String?, detectado: String?, sistema: String, regiao: String?, instaladas: [String]
    ) -> String {
        if let idioma { return idioma }
        func base(_ codigo: String) -> String {
            String(codigo.split(whereSeparator: { $0 == "-" || $0 == "_" }).first ?? "").lowercased()
        }
        let alvo = detectado.map(base) ?? ""
        guard !alvo.isEmpty, alvo != base(sistema) else { return sistema }
        let doIdioma = instaladas.filter { base($0) == alvo }
        if let regiao, let daRegiao = doIdioma.first(where: { $0.lowercased().hasSuffix("-" + regiao.lowercased()) }) {
            return daRegiao
        }
        return doIdioma.first ?? sistema
    }

    nonisolated public func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
    ) {
        finalizar(ObjectIdentifier(utterance))
    }

    nonisolated public func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance
    ) {
        finalizar(ObjectIdentifier(utterance))
    }

    nonisolated private func finalizar(_ id: ObjectIdentifier) {
        Task { @MainActor [weak self] in
            guard let self, ultima == id else { return }
            ultima = nil
            lendo = false
        }
    }
}
