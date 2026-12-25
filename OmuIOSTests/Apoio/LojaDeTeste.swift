import Foundation
import PapagaioCore
@testable import OmuIOS

/// Um app inteiro numa pasta temporária: banco novo, sem iCloud, com gravador
/// e transcrição simulados.
@MainActor
enum LojaDeTeste {
    static func aberta(
        semente: AmbienteOmuIOS.Semente = .padrao,
        ajustar: (inout AmbienteOmuIOS) -> Void = { _ in }
    ) async -> OmuIOSStore {
        var ambiente = AmbienteOmuIOS.deTeste(semente: semente)
        ajustar(&ambiente)
        let loja = OmuIOSStore(ambiente: ambiente)
        await loja.abrir()
        await loja.terminarDeAbrir()
        return loja
    }

    /// Espera uma condição sem prender o teste num tempo fixo.
    static func esperar(
        ate limite: Duration = .seconds(10), _ condicao: @MainActor () -> Bool
    ) async -> Bool {
        let fim = ContinuousClock.now + limite
        while ContinuousClock.now < fim {
            if condicao() { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return condicao()
    }
}
