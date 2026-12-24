import Foundation
import Observation
import PapagaioCore

/// Pastas da biblioteca no iPhone.
///
/// Usa as mesmas chaves do app Mac (`pastasDaBiblioteca` e
/// `arquivoPasta.<uuid>`): o nome **é** a identidade da pasta, como lá.
/// Diferença de propósito: no Mac, apagar a pasta manda as conversas dela
/// para a lixeira; aqui elas só voltam para "Sem pasta".
@MainActor
@Observable
final class PastasIOS {
    private static let chaveLista = "pastasDaBiblioteca"
    private static let prefixoPasta = "arquivoPasta."

    @ObservationIgnored private let padroes: UserDefaults

    /// Nomes em ordem alfabética, sem diferenciar maiúsculas.
    private(set) var nomes: [String] = []
    /// Rótulo de cada conversa (id → pasta). Espelho do UserDefaults para a
    /// interface reagir sem reler o disco.
    private(set) var rotulos: [UUID: String] = [:]

    init(padroes: UserDefaults = .standard) {
        self.padroes = padroes
        recarregar()
    }

    func recarregar() {
        nomes = Self.ordenar(padroes.stringArray(forKey: Self.chaveLista) ?? [])
        var mapa: [UUID: String] = [:]
        for (chave, valor) in padroes.dictionaryRepresentation()
        where chave.hasPrefix(Self.prefixoPasta) {
            guard let nome = valor as? String,
                  let id = UUID(uuidString: String(chave.dropFirst(Self.prefixoPasta.count)))
            else { continue }
            mapa[id] = nome
        }
        rotulos = mapa
    }

    // MARK: - Consulta

    func pasta(de id: ArquivoID) -> String? {
        rotulos[id.rawValue]
    }

    func conversas(em pasta: String?, de cartoes: [CartaoDaConversa]) -> [CartaoDaConversa] {
        cartoes.filter { rotulos[$0.id.rawValue] == pasta }
    }

    func existe(_ nome: String) -> Bool {
        nomes.contains { $0.localizedCaseInsensitiveCompare(nome) == .orderedSame }
    }

    // MARK: - Mudanças

    /// Cria a pasta. Devolve o nome limpo, ou `nil` se vazio ou repetido.
    @discardableResult
    func criar(_ nome: String) -> String? {
        let limpo = nome.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpo.isEmpty, !existe(limpo) else { return nil }
        nomes = Self.ordenar(nomes + [limpo])
        padroes.set(nomes, forKey: Self.chaveLista)
        return limpo
    }

    /// Põe a conversa numa pasta (criando-a se preciso) ou tira de todas (`nil`).
    func mover(_ id: ArquivoID, para pasta: String?) {
        let chave = Self.prefixoPasta + id.rawValue.uuidString
        if let pasta {
            let nome = criar(pasta) ?? nomes.first {
                $0.localizedCaseInsensitiveCompare(pasta) == .orderedSame
            } ?? pasta
            padroes.set(nome, forKey: chave)
            rotulos[id.rawValue] = nome
        } else {
            padroes.removeObject(forKey: chave)
            rotulos[id.rawValue] = nil
        }
    }

    /// Renomeia e leva junto os rótulos. Devolve `false` se o novo nome é
    /// vazio ou já pertence a outra pasta.
    @discardableResult
    func renomear(_ antigo: String, para novo: String) -> Bool {
        let limpo = novo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpo.isEmpty else { return false }
        if limpo == antigo { return true }
        let soCaixa = limpo.localizedCaseInsensitiveCompare(antigo) == .orderedSame
        guard soCaixa || !existe(limpo) else { return false }

        nomes = Self.ordenar(nomes.filter { $0 != antigo } + [limpo])
        padroes.set(nomes, forKey: Self.chaveLista)
        for (id, nome) in rotulos where nome == antigo {
            rotulos[id] = limpo
            padroes.set(limpo, forKey: Self.prefixoPasta + id.uuidString)
        }
        return true
    }

    /// Remove a pasta; as conversas dela voltam para "Sem pasta".
    func apagar(_ nome: String) {
        for (id, rotulo) in rotulos where rotulo == nome {
            rotulos[id] = nil
            padroes.removeObject(forKey: Self.prefixoPasta + id.uuidString)
        }
        nomes.removeAll { $0 == nome }
        padroes.set(nomes, forKey: Self.chaveLista)
    }

    /// Chamado quando a conversa é apagada para sempre, para não deixar rótulo órfão.
    func esquecer(_ id: ArquivoID) {
        mover(id, para: nil)
    }

    private static func ordenar(_ lista: [String]) -> [String] {
        lista.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
}
