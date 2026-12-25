import Foundation

/// Quem o resumo apontou como dono de um próximo passo, já separado do que não é gente.
///
/// O modelo recebe a transcrição com o canal de cada fala — "(eu)", "(interlocutor)",
/// "(desconhecido)" — e às vezes devolve esse rótulo no campo `responsavel`, como se fosse o nome de
/// alguém. Também escreve o "nulo" por extenso ("null", "n/a"). Esta é a regra única para as duas
/// telas: o Mac e o iPhone decidem só como mostrar `.eu`, porque o microfone do iPhone ouve a sala
/// toda e "eu" ali não diz de quem é a tarefa.
public enum ResponsavelDoPasso: Sendable, Equatable {
    /// O canal do microfone: quem gravou, quando a gravação tem outro lado.
    case eu
    /// Um nome, como o modelo escreveu.
    case pessoa(String)

    /// O que o modelo devolve no lugar de "ninguém": nulos por extenso e os rótulos de canal que não
    /// apontam uma pessoa só.
    static let naoSaoPessoas: Set<String> = [
        "null", "nil", "n/a", "none", "",
        Speaker.interlocutor, "desconhecido", "unknown", "other", "them",
    ]

    /// `nil` quando o texto não aponta ninguém.
    public static func interpretar(_ texto: String?) -> ResponsavelDoPasso? {
        guard let texto else { return nil }
        let limpo = texto.trimmingCharacters(in: .whitespacesAndNewlines)
        // O rótulo costuma voltar com a moldura da transcrição: "(interlocutor)".
        let chave = limpo.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "()[] "))
        guard !naoSaoPessoas.contains(chave) else { return nil }
        if chave == Speaker.eu || chave == "me" { return .eu }
        return .pessoa(limpo)
    }
}

extension ProximoPasso {
    /// O `responsavel` interpretado. Use este, e não o texto cru, em tudo que a pessoa vê.
    public var responsavelInterpretado: ResponsavelDoPasso? {
        ResponsavelDoPasso.interpretar(responsavel)
    }
}
