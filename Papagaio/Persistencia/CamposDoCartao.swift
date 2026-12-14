import Foundation

/// O que cada cartão da biblioteca mostra abaixo do título. Vale para a grade inteira, não para um cartão
/// só. Além disso, a pessoa configuraria a mesma coisa dezenas de vezes.
struct CamposDoCartao: OptionSet, Sendable {
    let rawValue: Int

    static let capa = CamposDoCartao(rawValue: 1 << 0)
    static let descricao = CamposDoCartao(rawValue: 1 << 1)
    static let pessoas = CamposDoCartao(rawValue: 1 << 2)
    static let data = CamposDoCartao(rawValue: 1 << 3)
    static let duracao = CamposDoCartao(rawValue: 1 << 4)
    static let origem = CamposDoCartao(rawValue: 1 << 5)
    static let participantes = CamposDoCartao(rawValue: 1 << 6)
    static let modalidade = CamposDoCartao(rawValue: 1 << 7)
    /// Os avisos de campo em branco — "Sem descrição", "Participantes não informados". São úteis para
    /// quem está preenchendo as fichas e puro ruído para quem já decidiu que não vai preencher.
    static let lacunas = CamposDoCartao(rawValue: 1 << 8)
    static let pasta = CamposDoCartao(rawValue: 1 << 9)

    static let padrao: CamposDoCartao = [
        .capa, .descricao, .pessoas, .data, .duracao, .origem,
        .participantes, .modalidade, .lacunas, .pasta,
    ]

    /// Chave única de `UserDefaults`, lida por `@AppStorage` em cada cartão.
    static let chave = "camposVisiveisDoCartao"

    /// Quais campos já existiam da última vez que o app rodou.
    private static let chaveConhecidos = "camposConhecidosDoCartao"

    /// Liga os campos que passaram a existir desde a última execução. Campo desligado continua desligado:
    /// só entram aqui os bits que nunca foram oferecidos a esta pessoa.
    static func ligarCamposNovos() {
        let padroes = UserDefaults.standard
        let conhecidos = CamposDoCartao(rawValue: padroes.integer(forKey: chaveConhecidos))
        let novos = padrao.subtracting(conhecidos)
        guard !novos.isEmpty else { return }

        // `object(forKey:)` e não `integer`: quem nunca personalizou não tem valor gravado, e ali `integer`
        // devolveria zero — todos os campos desligados — em vez do padrão.
        let atual = padroes.object(forKey: chave) as? Int ?? padrao.rawValue
        padroes.set(CamposDoCartao(rawValue: atual).union(novos).rawValue, forKey: chave)
        padroes.set(padrao.rawValue, forKey: chaveConhecidos)
    }
}
