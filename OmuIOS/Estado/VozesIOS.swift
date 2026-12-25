import Foundation
import Observation
import PapagaioCore

/// Os nomes dados às vozes de uma conversa ("S1" → "Marina").
///
/// Usa a mesma chave e o mesmo JSON do app Mac
/// (`PreferenciasVisuaisDoArquivo`): o rótulo da separação de vozes é a chave
/// do mapa, e apagar o nome tira a entrada.
@MainActor
@Observable
final class VozesIOS {
    static let prefixo = "arquivoNomesDeVoz."

    private(set) var nomes: [String: String] = [:]

    @ObservationIgnored private let conversa: ArquivoID
    @ObservationIgnored private let defaults: UserDefaults

    init(conversa: ArquivoID, defaults: UserDefaults) {
        self.conversa = conversa
        self.defaults = defaults
    }

    private static func chave(_ conversa: ArquivoID) -> String {
        prefixo + conversa.rawValue.uuidString
    }

    static func nomes(de conversa: ArquivoID, em defaults: UserDefaults) -> [String: String] {
        defaults.data(forKey: chave(conversa))
            .flatMap { try? JSONDecoder().decode([String: String].self, from: $0) } ?? [:]
    }

    func recarregar() {
        let lidos = Self.nomes(de: conversa, em: defaults)
        if lidos != nomes { nomes = lidos }
    }

    /// Nome vazio volta ao padrão ("Falante 1").
    func renomear(_ voz: String, para nome: String) {
        let limpo = nome.trimmingCharacters(in: .whitespacesAndNewlines)
        guard limpo != nomes[voz, default: ""] else { return }
        nomes[voz] = limpo.isEmpty ? nil : limpo
        guard let dados = try? JSONEncoder().encode(nomes) else { return }
        defaults.set(dados, forKey: Self.chave(conversa))
    }

    func nome(de voz: VozDaConversa) -> String {
        Self.nome(de: voz, em: nomes)
    }

    nonisolated static func nome(de voz: VozDaConversa, em nomes: [String: String]) -> String {
        let escolhido = nomes[voz.id]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return escolhido.isEmpty ? voz.padrao : escolhido
    }
}

/// Uma voz da conversa, antes de alguém dizer de quem é.
struct VozDaConversa: Identifiable, Hashable, Sendable {
    /// Rótulo da separação de vozes ("S1", "eu-S2") ou, sem ela, o canal.
    let id: String
    let padrao: String
    /// Ordem em que falou pela primeira vez: escolhe a cor.
    let ordem: Int
    /// Só voz separada recebe nome: o canal é um lado da chamada, com quantas
    /// pessoas houver.
    var renomeavel = true
    /// A voz de quem gravou ("Você"): só existe numa chamada, quando o
    /// microfone tem uma voz. É quem o resumo chama de "eu".
    var ehDeQuemGravou = false
}

extension VozDaConversa {
    /// `rotulos` na ordem em que aparecem, com o canal de cada um.
    ///
    /// O microfone do iPhone ouve a sala toda: uma voz só pode ser a do
    /// professor. "Você" só vale numa chamada gravada no Mac, em que há outro
    /// canal, quando o microfone tem uma voz.
    static func identificar(
        _ rotulos: [(rotulo: String, canal: String?)], importada: Bool
    ) -> [VozDaConversa] {
        let noMicrofone = rotulos.filter { ($0.canal ?? canal(de: $0.rotulo)) == Speaker.eu }
        let ehChamada = noMicrofone.count < rotulos.count
        var usados: Set<String> = []
        return rotulos.enumerated().map { ordem, item in
            let sozinha = ehChamada && !importada && noMicrofone.count == 1 && noMicrofone[0].rotulo == item.rotulo
            var nome = sozinha ? "Você" : "Falante \(numero(de: item.rotulo))"
            // Numa chamada, cada lado conta as vozes a partir do 1.
            if usados.contains(nome) { nome = "Interlocutor \(numero(de: item.rotulo))" }
            usados.insert(nome)
            return VozDaConversa(id: item.rotulo, padrao: nome, ordem: ordem, ehDeQuemGravou: sozinha)
        }
    }

    /// "eu-S1" → "eu". `nil` quando a gravação tem um canal só.
    private static func canal(de rotulo: String) -> String? {
        guard let hifen = rotulo.lastIndex(of: "-") else { return nil }
        return String(rotulo[..<hifen])
    }

    /// A mesma conta do Mac (`RotuloDeVoz`): "eu-S2" → "2".
    private static func numero(de rotulo: String) -> String {
        let puro = rotulo.lastIndex(of: "-").map { String(rotulo[rotulo.index(after: $0)...]) } ?? rotulo
        guard puro.hasPrefix("S"), let numero = Int(puro.dropFirst()) else { return puro }
        return "\(numero)"
    }
}
