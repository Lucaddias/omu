import Foundation
import PapagaioCore

/// Como o iPhone mostra o dono de um próximo passo.
///
/// O resumo devolve o canal da fala quando não sabe o nome. No iPhone isso pede cuidado: numa aula ou
/// reunião gravada no próprio aparelho, toda fala chega como "(eu)", e "Você" seria chute. "Eu" só
/// aponta alguém quando a transcrição tem a voz de quem gravou (`VozDaConversa.ehDeQuemGravou`), como
/// numa chamada gravada no Mac.
enum ResponsavelIOS {
    /// O nome para a tela, para a busca e para o que se compartilha. `nil` quando não há dono.
    nonisolated static func nome(
        _ passo: ProximoPasso, vozes: [VozDaConversa], nomes: [String: String]
    ) -> String? {
        switch passo.responsavelInterpretado {
        case nil:
            return nil
        case .pessoa(let nome):
            return nome
        case .eu:
            guard let quemGravou = vozes.first(where: \.ehDeQuemGravou) else { return nil }
            return VozesIOS.nome(de: quemGravou, em: nomes)
        }
    }

    /// Só os nomes de gente: é o que serve de sugestão em "Quem é quem?".
    nonisolated static func pessoa(_ passo: ProximoPasso) -> String? {
        guard case .pessoa(let nome) = passo.responsavelInterpretado else { return nil }
        return nome
    }
}
