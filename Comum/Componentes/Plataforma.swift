import SwiftUI

/// O que muda de nome entre o iPhone e o Mac.
@MainActor
enum Plataforma {
    /// Há sempre um teclado de verdade: ⏎ guarda, esc desiste.
    static var comTeclado: Bool {
        #if os(macOS)
        true
        #else
        false
        #endif
    }

    /// "neste Mac", "neste aparelho".
    static var aqui: String {
        #if os(macOS)
        "neste Mac".localized
        #else
        "neste aparelho"
        #endif
    }

    static func copiar(_ texto: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(texto, forType: .string)
        #else
        UIPasteboard.general.string = texto
        #endif
    }

    /// Quem usa VoiceOver ou Controle Assistivo precisa de mais tempo.
    static var comTecnologiaAssistiva: Bool {
        #if os(macOS)
        NSWorkspace.shared.isVoiceOverEnabled || NSWorkspace.shared.isSwitchControlEnabled
        #else
        UIAccessibility.isVoiceOverRunning || UIAccessibility.isSwitchControlRunning
        #endif
    }

    static func confirmarGravacao() {
        #if os(iOS)
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
        #endif
    }

    /// O toque leve de quem escolheu algo. O Mac responde com o ponteiro.
    static func confirmarEscolha() {
        #if os(iOS)
        UISelectionFeedbackGenerator().selectionChanged()
        #endif
    }
}

extension View {
    /// Com o ponteiro, todo texto de leitura se seleciona. No iPhone, segurar abre o menu de cada linha.
    func selecionavelNoMac() -> some View {
        #if os(macOS)
        textSelection(.enabled)
        #else
        self
        #endif
    }

    /// Teclado de nome próprio no iPhone.
    func campoDeNome() -> some View {
        #if os(iOS)
        textInputAutocapitalization(.words).autocorrectionDisabled().submitLabel(.next)
        #else
        autocorrectionDisabled()
        #endif
    }
}
