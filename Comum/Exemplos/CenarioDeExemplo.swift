/// Cenários de conversas prontas. Só os builds de Debug sabem plantar.
enum CenarioDeExemplo: String, Sendable, CaseIterable {
    /// Biblioteca vazia: primeiro uso.
    case vazia
    /// Conversas com resumo, sem resumo, esperando e sem áudio, em várias datas e pastas.
    case padrao
    /// Trezentas conversas longas (mais de um ano de reuniões), para medir desempenho.
    case grande
}
