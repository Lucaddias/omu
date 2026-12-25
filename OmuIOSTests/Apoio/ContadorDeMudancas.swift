import Observation

/// Conta quantas vezes o SwiftUI redesenharia uma view que lê o que `ler` lê.
@MainActor
final class ContadorDeMudancas {
    private(set) var total = 0
    private let ler: @MainActor () -> Void

    init(_ ler: @escaping @MainActor () -> Void) {
        self.ler = ler
        observar()
    }

    private func observar() {
        withObservationTracking { ler() } onChange: { [weak self] in
            Task { @MainActor in
                self?.total += 1
                self?.observar()
            }
        }
    }
}
