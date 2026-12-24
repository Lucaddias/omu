import Foundation
import Observation
import PapagaioCore

/// A busca enquanto a pessoa digita: espera uma pausa, larga a anterior e
/// guarda o resultado, para ele continuar na tela na volta de uma conversa.
@MainActor
@Observable
final class BuscaDaBibliotecaIOS {
    struct Resultado: Equatable {
        /// O termo que achou isto. Enquanto a pessoa digita mais, é ele que
        /// continua marcado, e não o que está no campo.
        let termo: String
        let achados: [AchadoDaBusca]
    }

    var texto = ""
    private(set) var resultado: Resultado?
    /// A busca já passou do tempo em que se nota a espera.
    private(set) var demorando = false
    private(set) var falhou = false

    /// Quanto esperar parado antes de buscar.
    @ObservationIgnored private let pausa: Duration
    /// Quanto uma busca pode durar sem que se diga nada.
    @ObservationIgnored private let paciencia: Duration

    init(pausa: Duration = .milliseconds(220), paciencia: Duration = .milliseconds(450)) {
        self.pausa = pausa
        self.paciencia = paciencia
    }

    var termo: String { texto.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    var ativa: Bool { !termo.isEmpty }

    /// Para rodar numa `task(id:)`: digitar de novo a cancela. Com o mesmo
    /// termo (a volta de uma conversa, um nome trocado), refaz calada.
    func buscar(com procurar: @MainActor (String) async throws -> [AchadoDaBusca]) async {
        let termo = termo
        demorando = false
        guard !termo.isEmpty else {
            resultado = nil
            falhou = false
            return
        }
        if resultado?.termo != termo {
            try? await Task.sleep(for: pausa)
            guard !Task.isCancelled else { return }
        }

        let paciencia = paciencia
        let relogio = Task { [weak self] in
            try? await Task.sleep(for: paciencia)
            guard !Task.isCancelled else { return }
            self?.demorando = true
        }
        defer { relogio.cancel() }

        do {
            let achados = try await procurar(termo)
            guard !Task.isCancelled else { return }
            resultado = Resultado(termo: termo, achados: achados)
            falhou = false
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            falhou = true
        }
        demorando = false
    }

    func esquecer() {
        resultado = nil
        falhou = false
    }

    /// Outras buscas a tentar quando uma frase não deu em nada: cada palavra
    /// que diz alguma coisa, da mais comprida para a mais curta.
    static func sugestoes(para termo: String, limite: Int = 2) -> [String] {
        let palavras = termo.split(whereSeparator: \.isWhitespace).map(String.init)
        guard palavras.count > 1 else { return [] }
        var vistas: Set<String> = []
        return palavras
            .filter { $0.count >= 4 && vistas.insert($0.lowercased()).inserted }
            .enumerated()
            .sorted { ($1.element.count, $0.offset) < ($0.element.count, $1.offset) }
            .prefix(limite)
            .map(\.element)
    }
}
