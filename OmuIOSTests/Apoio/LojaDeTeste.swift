@MainActor
enum LojaDeTeste {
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
