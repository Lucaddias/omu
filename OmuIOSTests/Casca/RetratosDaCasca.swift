import SwiftUI
import Testing
@testable import OmuIOS

/// Só rodam quando há onde guardar as imagens (`OMU_RETRATOS`).
@MainActor
@Suite(.serialized, .enabled(if: ProcessInfo.processInfo.environment["OMU_RETRATOS"] != nil))
struct RetratosDaCasca {
    private func raiz(_ loja: OmuIOSStore, _ navegador: NavegadorIOS = NavegadorIOS()) -> some View {
        OmuIOSRootView(store: loja, navegador: navegador).environment(navegador)
    }

    /// Uma loja que já passou pela abertura.
    private func loja(_ semente: AmbienteOmuIOS.Semente = .padrao) async -> OmuIOSStore {
        await LojaDeTeste.aberta(semente: semente)
    }

    @Test func lista() async throws {
        let loja = await loja()
        try await Retrato.tirar("casca-lista") { raiz(loja) }
        try await Retrato.tirar("casca-lista-escuro", escuro: true) { raiz(loja) }
        try await Retrato.tirar("casca-lista-pequeno", em: .iPhonePequeno) { raiz(loja) }
        try await Retrato.tirar("casca-lista-texto-grande", texto: .accessibility3) { raiz(loja) }
        try await Retrato.tirar("casca-lista-deitado", em: .iPhoneDeitado) { raiz(loja) }
        try await Retrato.tirar("casca-lista-ipad", em: .iPad) { raiz(loja) }
    }

    @Test func abertura() async throws {
        func tela(_ estado: OmuIOSStore.Abertura, em tempo: TimeInterval) -> some View {
            ZStack {
                OmuIOSTema.fundo.ignoresSafeArea()
                TelaDeAberturaIOS(
                    abertura: estado, alvo: nil, aoComecarAQueda: {}, aoPousar: {}, aoTerminar: {},
                    aoTocarNaBola: {}, aoTentarDeNovo: {}, parada: tempo
                )
            }
        }
        try await Retrato.tirar("abertura-parada") { tela(.abrindo, em: 0) }
        try await Retrato.tirar("abertura-falando") { tela(.abrindo, em: 1.3) }
        try await Retrato.tirar("abertura-falando-escuro", escuro: true) { tela(.abrindo, em: 1.3) }
        try await Retrato.tirar("abertura-falhou") { tela(.falhou(""), em: 0) }
        try await Retrato.tirar("abertura-falhou-texto-grande", em: .iPhonePequeno, texto: .accessibility3) {
            tela(.falhou(""), em: 0)
        }
    }

    @Test func gravandoEAvisos() async throws {
        let loja = await loja()
        await loja.gravador.iniciar()
        try await Retrato.tirar("casca-gravando", espera: .milliseconds(1_300)) { raiz(loja) }
        await loja.gravador.pausar()
        loja.avisos.mostrar("Conversa apagada", simbolo: "trash.fill", acao: .init(titulo: "Desfazer") {})
        try await Retrato.tirar("casca-pausada-com-aviso") { raiz(loja) }
        loja.avisos.erro("Não foi possível importar “reunião final revisada.pdf”. Confira se é um arquivo de áudio.")
        try await Retrato.tirar("casca-erro-texto-grande", texto: .accessibility2) { raiz(loja) }
        await loja.gravador.descartar()
    }
}
