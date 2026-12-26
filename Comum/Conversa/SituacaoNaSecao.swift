import SwiftUI

/// O cartão que explica por que a seção está vazia ou esperando, com o botão
/// que resolve.
struct SituacaoNaSecao: View {
    let modelo: ModeloDoDetalhe
    @Environment(\.agirNaConversa) private var agir

    var body: some View {
        CartaoDeSituacao(situacao: modelo.situacao, andamento: modelo.loja.andamento(de: modelo.id)) { agir($0, modelo.id) }
    }
}

extension SituacaoDaConversa {
    /// Diz respeito só ao resumo: a transcrição está pronta.
    var ehDoResumo: Bool {
        switch self {
        case .trabalhando(.resumindo), .semResumo, .resumoAdiado: true
        case let .falhou(falha): falha.ehDoResumo
        default: false
        }
    }
}
