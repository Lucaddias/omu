import Foundation

/// A migração única corrige “Em andamento”, que era o padrão até existir “Não iniciado”.
/// Preserva concluídas e movimentações feitas depois da migração.
enum MigracaoDeStatusDeTarefas {
    private static let chaveDeControle = "migracaoStatusTarefaNaoIniciado.v1"
    private static let prefixoDeChave = "tarefasDaConversa."

    static func executarUmaVez(_ defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: chaveDeControle) else { return }
        defaults.set(true, forKey: chaveDeControle)

        for chave in defaults.dictionaryRepresentation().keys where chave.hasPrefix(prefixoDeChave) {
            guard let dados = defaults.data(forKey: chave),
                  var tarefas = try? JSONDecoder().decode([TarefaDaConversa].self, from: dados)
            else { continue }

            var mudou = false
            for indice in tarefas.indices where tarefas[indice].status == .emAndamento {
                tarefas[indice].status = .naoIniciado
                mudou = true
            }

            guard mudou, let novos = try? JSONEncoder().encode(tarefas) else { continue }
            defaults.set(novos, forKey: chave)
        }
    }
}
