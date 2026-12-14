import Foundation

/// A fila mantém a sequência exclusiva durante await, pois atores são reentrantes. Isso protege o contexto
/// e o estado recorrente do VAD. Chame sair() em todos os caminhos, inclusive em erro.
actor FilaEstrita {
    private var ocupado = false
    private var fila: [CheckedContinuation<Void, Never>] = []

    func entrar() async {
        if ocupado {
            await withCheckedContinuation { continuacao in
                fila.append(continuacao)
            }
            // Ao retomar, o dono anterior já entregou a vez: a exclusividade é nossa sem tocar em `ocupado`
            // (continua `true`).
            return
        }
        ocupado = true
    }

    func sair() {
        if let proximo = fila.first {
            fila.removeFirst()
            proximo.resume()
        } else {
            ocupado = false
        }
    }
}
