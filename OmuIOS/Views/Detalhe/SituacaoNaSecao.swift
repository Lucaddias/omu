import SwiftUI

/// O cartão que explica por que a seção está vazia ou esperando, com o botão
/// que resolve.
struct SituacaoNaSecao: View {
    let modelo: ModeloDoDetalhe
    @Environment(NavegadorIOS.self) private var navegador

    var body: some View {
        CartaoDeSituacao(situacao: modelo.situacao) { acao in
            acao.executar(em: modelo.id, store: modelo.store, navegador: navegador)
        }
    }
}

extension SituacaoDaConversa {
    /// Diz respeito só ao resumo: a transcrição está pronta.
    var ehDoResumo: Bool {
        switch self {
        case .trabalhando(.resumindo), .semResumo: true
        case let .falhou(falha): falha.ehDoResumo
        default: false
        }
    }
}
