import Foundation
import PapagaioCore

enum LixeiraDeTarefas {
    static func itens(no espaco: EspacoID? = nil, em defaults: UserDefaults = .standard) -> [TarefaNaLixeira] {
        guard let dados = defaults.data(forKey: chave),
              let itens = try? JSONDecoder().decode([TarefaNaLixeira].self, from: dados)
        else { return [] }
        return itens
            .filter { EspacoDaLixeira.pertence($0.espacoID, ao: espaco, em: defaults) }
            .sorted { $0.apagadoEm > $1.apagadoEm }
    }

    static func mover(
        _ tarefa: TarefaDaConversa,
        arquivoID: ArquivoID,
        conversaTitulo: String,
        espaco: EspacoID? = nil,
        em defaults: UserDefaults = .standard
    ) {
        var atuais = itens(em: defaults)
        guard !atuais.contains(where: { $0.arquivoID == arquivoID && $0.tarefa.id == tarefa.id }) else { return }
        atuais.append(
            TarefaNaLixeira(
                arquivoID: arquivoID, conversaTitulo: conversaTitulo, tarefa: tarefa,
                espacoID: espaco?.rawValue.uuidString
            )
        )
        salvar(atuais, em: defaults)
    }

    static func restaurar(_ item: TarefaNaLixeira, arquivos: [Arquivo], em defaults: UserDefaults = .standard) {
        guard let arquivo = arquivos.first(where: { $0.id == item.arquivoID }) else { return }
        var tarefas = TarefasGeraisStore.carregar(arquivo)
        if !tarefas.contains(where: { $0.id == item.tarefa.id }) {
            tarefas.append(item.tarefa)
            TarefasGeraisStore.salvar(tarefas, para: item.arquivoID)
        }
        remover(item, em: defaults)
    }

    static func remover(_ item: TarefaNaLixeira, em defaults: UserDefaults = .standard) {
        salvar(itens(em: defaults).filter { $0.id != item.id }, em: defaults)
    }

    static func restaurarTudo(
        arquivos: [Arquivo],
        no espaco: EspacoID? = nil,
        em defaults: UserDefaults = .standard
    ) {
        itens(no: espaco, em: defaults).forEach { restaurar($0, arquivos: arquivos, em: defaults) }
    }

    static func esvaziar(no espaco: EspacoID? = nil, em defaults: UserDefaults = .standard) {
        if let espaco {
            let restantes = itens(em: defaults).filter {
                !EspacoDaLixeira.pertence($0.espacoID, ao: espaco, em: defaults)
            }
            salvar(restantes, em: defaults)
        } else {
            defaults.removeObject(forKey: chave)
            NotificationCenter.default.post(name: PrazoDaLixeira.mudou, object: nil)
        }
    }

    static func removerRegistros(
        do arquivoID: ArquivoID,
        em defaults: UserDefaults = .standard
    ) {
        guard let dados = defaults.data(forKey: chave),
              let atuais = try? JSONDecoder().decode([TarefaNaLixeira].self, from: dados),
              let novos = try? JSONEncoder().encode(atuais.filter { $0.arquivoID != arquivoID })
        else { return }
        defaults.set(novos, forKey: chave)
    }

    private static func salvar(_ itens: [TarefaNaLixeira], em defaults: UserDefaults = .standard) {
        guard let dados = try? JSONEncoder().encode(itens) else { return }
        defaults.set(dados, forKey: chave)
        NotificationCenter.default.post(name: PrazoDaLixeira.mudou, object: nil)
    }

    private static let chave = "tarefasNaLixeira"
}
