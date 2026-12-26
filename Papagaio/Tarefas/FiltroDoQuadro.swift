import Foundation
import PapagaioCore

/// O que o quadro mostra.
struct FiltroDoQuadro: Equatable {
    var termo = ""
    var prioridade: PrioridadeDaTarefa?
    var prazo: FiltroDePrazo = .todos
    /// Vazio: de todas as conversas.
    var conversas: Set<ArquivoID> = []
    var comOcultas = false

    /// Há algo escolhido além do que se digitou na busca.
    var ativo: Bool { prioridade != nil || prazo != .todos || !conversas.isEmpty || comOcultas }

    func inclui(_ geral: TarefaGeral, ocultas: Set<String>) -> Bool {
        let tarefa = geral.tarefa
        guard comOcultas || !ocultas.contains(geral.id),
              prioridade == nil || tarefa.prioridade == prioridade,
              prazo.inclui(tarefa.prazo, status: tarefa.status),
              conversas.isEmpty || conversas.contains(geral.arquivo.id)
        else { return false }
        let termo = termo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !termo.isEmpty else { return true }
        return [
            tarefa.titulo, tarefa.responsavelValido, tarefa.descricao, geral.conversa,
            tarefa.prazo.map(DataDigitada.texto(de:)), DataDigitada.texto(de: geral.arquivo.criadoEm),
        ]
        .compactMap(\.self)
        .contains { $0.casaComBusca(termo) }
    }
}

enum FiltroDePrazo: CaseIterable, Hashable {
    case todos, atrasadas, hoje, proximosSeteDias, semData

    var titulo: String {
        switch self {
        case .todos: "Qualquer prazo".localized
        case .atrasadas: "Atrasadas".localized
        case .hoje: "Hoje".localized
        case .proximosSeteDias: "Próximos 7 dias".localized
        case .semData: "Sem prazo".localized
        }
    }

    func inclui(_ prazo: Date?, status: StatusDaTarefa? = nil) -> Bool {
        let calendario = Calendar.current
        let hoje = calendario.startOfDay(for: .now)
        switch self {
        case .todos: return true
        case .semData: return prazo == nil
        case .atrasadas:
            guard status != .concluida else { return false }
            return prazo.map { calendario.startOfDay(for: $0) < hoje } ?? false
        case .hoje: return prazo.map(calendario.isDateInToday) ?? false
        case .proximosSeteDias:
            guard let prazo, let limite = calendario.date(byAdding: .day, value: 7, to: hoje) else { return false }
            return (hoje...limite).contains(calendario.startOfDay(for: prazo))
        }
    }
}

/// As colunas. Atrasada não é um andamento: é o que pede decisão, e por isso vem primeiro e só aparece quando há.
enum ColunaDoQuadro: String, CaseIterable, Identifiable {
    case atrasadas = "ocultarColunaAtrasada"
    case naoIniciadas = "ocultarColunaNaoIniciado"
    case emAndamento = "ocultarColunaEmAndamento"
    case concluidas = "ocultarColunaConcluidas"

    var id: Self { self }

    var titulo: String {
        switch self {
        case .atrasadas: "Atrasadas".localized
        case .naoIniciadas: "Não iniciadas".localized
        case .emAndamento: "Em andamento".localized
        case .concluidas: "Concluídas".localized
        }
    }

    /// Como fica a tarefa solta aqui. Ninguém solta em Atrasadas: quem atrasa é o prazo.
    var status: StatusDaTarefa? {
        switch self {
        case .atrasadas: nil
        case .naoIniciadas: .naoIniciado
        case .emAndamento: .emAndamento
        case .concluidas: .concluida
        }
    }

    func recebe(_ tarefa: TarefaDaConversa) -> Bool {
        tarefa.atrasada ? self == .atrasadas : tarefa.status == status
    }
}
