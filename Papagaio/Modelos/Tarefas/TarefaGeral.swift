import Foundation
import PapagaioCore

/// Uma tarefa no quadro, com a conversa de onde ela veio.
struct TarefaGeral: Identifiable {
    let arquivo: Arquivo
    let conversa: String
    let tarefa: TarefaDaConversa

    /// Também é a chave das que a pessoa escondeu do quadro.
    var id: String { Self.id(da: tarefa, em: arquivo.id) }

    static func id(da tarefa: TarefaDaConversa, em conversa: ArquivoID) -> String {
        "\(conversa.rawValue.uuidString)-\(tarefa.id.uuidString)"
    }
}
