import Foundation

/// Para onde uma tarefa vai ao ser arrastada — só o status, nunca a prioridade. Uma tarefa de prioridade
/// Baixa que alguém movia para lá virava Alta sem que ninguém tivesse pedido isso. Prioridade agora é só
/// uma etiqueta, escolhida à parte; mover uma tarefa entre colunas muda só onde ela está no fluxo.
enum DestinoDeTarefa {
    case naoIniciado
    case emAndamento
    case concluida

    var status: StatusDaTarefa {
        switch self {
        case .naoIniciado: .naoIniciado
        case .emAndamento: .emAndamento
        case .concluida: .concluida
        }
    }
}

extension DestinoDeTarefa: CaseIterable, Hashable {}
