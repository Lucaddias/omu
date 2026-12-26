import Foundation
import PapagaioCore

/// Uma pasta apagada, com tudo o que é preciso para trazê-la de volta. Guarda os ids das conversas que
/// estavam nela, e não as conversas: pasta é um rótulo, e apagá-la nunca move nem apaga áudio. Restaurar
/// é recolocar o rótulo em quem o tinha.
struct PastaNaLixeira: Identifiable, Codable, Equatable {
    let id: UUID
    let nome: String
    let conversas: [UUID]
    let aparencia: AparenciaDasPastas.Estado
    let apagadaEm: Date
    let espacoID: String?

    init(
        id: UUID = UUID(),
        nome: String,
        conversas: [UUID],
        aparencia: AparenciaDasPastas.Estado,
        apagadaEm: Date = Date(),
        espacoID: String? = nil
    ) {
        self.id = id
        self.nome = nome
        self.conversas = conversas
        self.aparencia = aparencia
        self.apagadaEm = apagadaEm
        self.espacoID = espacoID
    }
}

/// A lixeira das pastas, no mesmo contrato das outras: listar, mandar para lá, restaurar, apagar de vez,
/// esvaziar.
enum LixeiraDePastas {
    private static let chave = "pastasNaLixeira"

    static func itens(no espaco: EspacoID? = nil, em defaults: UserDefaults = .standard) -> [PastaNaLixeira] {
        guard let dados = defaults.data(forKey: chave),
              let itens = try? JSONDecoder().decode([PastaNaLixeira].self, from: dados)
        else { return [] }
        return itens
            .filter { EspacoDaLixeira.pertence($0.espacoID, ao: espaco, em: defaults) }
            .sorted { $0.apagadaEm > $1.apagadaEm }
    }

    static func guardar(_ item: PastaNaLixeira, em defaults: UserDefaults = .standard) {
        var atuais = itens(em: defaults)
        atuais.append(item)
        salvar(atuais, em: defaults)
    }

    /// Recria a pasta sem retirar seu retrato da lixeira. É usado durante uma restauração parcial: se uma
    /// conversa falhar, o vínculo continua disponível para a próxima tentativa.
    @MainActor
    static func recriar(_ item: PastaNaLixeira) {
        PreferenciasVisuaisDoArquivo.criarPasta(item.nome)
        AparenciaDasPastas.restaurar(item.aparencia, para: item.nome)
    }

    /// Conversa que já foi para outra pasta nesse meio-tempo fica onde está: a escolha mais recente da
    /// pessoa vale mais do que o estado de antes da exclusão.
    @MainActor
    static func devolverRotulo(_ nome: String, para id: ArquivoID) {
        guard PreferenciasVisuaisDoArquivo.pasta(id) == nil else { return }
        PreferenciasVisuaisDoArquivo.definirPasta(nome, para: id)
    }

    static func remover(_ item: PastaNaLixeira, em defaults: UserDefaults = .standard) {
        salvar(itens(em: defaults).filter { $0.id != item.id }, em: defaults)
    }

    /// Usado quando a pessoa restaura só um arquivo de dentro dela: a pasta segue na lixeira, mas deixa de
    /// reclamar aquele arquivo — senão restaurá-la depois tentaria trazer de volta algo que já voltou.
    static func desvincular(_ id: ArquivoID, em defaults: UserDefaults = .standard) {
        let atuais = itens(em: defaults).map { item -> PastaNaLixeira in
            guard item.conversas.contains(id.rawValue) else { return item }
            return PastaNaLixeira(
                id: item.id,
                nome: item.nome,
                conversas: item.conversas.filter { $0 != id.rawValue },
                aparencia: item.aparencia,
                apagadaEm: item.apagadaEm,
                espacoID: item.espacoID
            )
        }
        salvar(atuais, em: defaults)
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

    static func removerReferencias(
        ao arquivoID: ArquivoID,
        em defaults: UserDefaults = .standard
    ) {
        guard let dados = defaults.data(forKey: chave),
              let atuais = try? JSONDecoder().decode([PastaNaLixeira].self, from: dados)
        else { return }

        let novos = atuais.map { item in
            PastaNaLixeira(
                id: item.id,
                nome: item.nome,
                conversas: item.conversas.filter { $0 != arquivoID.rawValue },
                aparencia: item.aparencia,
                apagadaEm: item.apagadaEm,
                espacoID: item.espacoID
            )
        }
        guard let codificados = try? JSONEncoder().encode(novos) else { return }
        defaults.set(codificados, forKey: chave)
    }

    private static func salvar(_ itens: [PastaNaLixeira], em defaults: UserDefaults = .standard) {
        guard let dados = try? JSONEncoder().encode(itens) else { return }
        defaults.set(dados, forKey: chave)
        NotificationCenter.default.post(name: PrazoDaLixeira.mudou, object: nil)
    }
}
