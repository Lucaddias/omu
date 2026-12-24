import Observation
import SwiftUI
import UIKit

/// Aviso curto que aparece logo acima da barra. Um por vez: o novo toma o
/// lugar do anterior, porque o que acabou de acontecer é o que interessa.
/// Menos o erro, que espera a pessoa: o que vier depois aguarda a vez.
@MainActor
@Observable
final class AvisosIOS {
    enum Tom: Sendable { case neutro, sucesso, erro }

    struct Acao {
        let titulo: String
        let executar: @MainActor () -> Void
    }

    struct Aviso: Identifiable {
        let id = UUID()
        let texto: String
        /// Como o VoiceOver diz, quando o texto tem um tempo ou uma sigla.
        let falado: String
        let simbolo: String
        let tom: Tom
        let acao: Acao?
    }

    private(set) var atual: Aviso?
    @ObservationIgnored private var expiracao: Task<Void, Never>?
    @ObservationIgnored private var fila: [Aviso] = []

    func mostrar(
        _ texto: String,
        falado: String? = nil,
        simbolo: String = "checkmark.circle.fill",
        tom: Tom = .neutro,
        acao: Acao? = nil
    ) {
        let aviso = Aviso(texto: texto, falado: falado ?? texto, simbolo: simbolo, tom: tom, acao: acao)
        guard let atual, atual.tom == .erro else { return exibir(aviso) }
        // O mesmo erro de novo não vira dois. Das novidades, só a última
        // interessa quando a vez delas chegar.
        guard aviso.texto != atual.texto else { return exibir(aviso) }
        fila.removeAll { $0.texto == aviso.texto || (tom != .erro && $0.tom != .erro) }
        fila.append(aviso)
    }

    private func exibir(_ aviso: Aviso) {
        atual = aviso
        AccessibilityNotification.Announcement(aviso.falado).post()

        expiracao?.cancel()
        guard aviso.tom != .erro else { return }
        let assistida = UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning
        let segundos: Double = aviso.acao == nil ? (assistida ? 8 : 3.5) : (assistida ? 20 : 10)
        expiracao = Task { [weak self] in
            try? await Task.sleep(for: .seconds(segundos))
            guard !Task.isCancelled else { return }
            self?.dispensar(aviso.id)
        }
    }

    func erro(_ texto: String, acao: Acao? = nil) {
        mostrar(texto, simbolo: "exclamationmark.triangle.fill", tom: .erro, acao: acao)
    }

    /// O que ele dizia deixou de valer.
    func retirar(simbolo: String) {
        fila.removeAll { $0.simbolo == simbolo }
        if atual?.simbolo == simbolo { dispensar() }
    }

    func executarAcao() {
        guard let acao = atual?.acao else { return }
        dispensar()
        acao.executar()
    }

    func dispensar() {
        expiracao?.cancel()
        expiracao = nil
        if fila.isEmpty { atual = nil } else { exibir(fila.removeFirst()) }
    }

    private func dispensar(_ id: UUID) {
        guard atual?.id == id else { return }
        dispensar()
    }
}
