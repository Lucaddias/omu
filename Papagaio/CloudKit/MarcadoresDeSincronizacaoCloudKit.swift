import Foundation
import PapagaioCore

/// Guarda, por equipe, até onde este Mac já leu as alterações da zona.
///
/// Com o marcador a baixa traz só o que mudou — sem ele cada troca de espaço
/// baixava de novo todas as conversas — e o servidor passa a relatar as
/// conversas apagadas, que numa leitura completa simplesmente não aparecem.
///
/// Perder este arquivo é inofensivo: a próxima baixa volta a ser completa.
actor MarcadoresDeSincronizacaoCloudKit {
    private struct Entrada: Codable {
        let equipeID: String
        /// Banco, dono e zona. Se a equipe passar a apontar para outro lugar,
        /// o marcador antigo deixa de valer.
        let referencia: String
        let marcador: Data
        /// Revisões (`atualizadoEm`) cujo conteúdo já chegou a este Mac, por
        /// conversa. Opcional: arquivos de versões anteriores não têm o campo.
        var revisoes: [String: [Date]]?
    }

    /// Revisões guardadas por conversa. Mais que isso não ajuda a reconhecer
    /// o registro atual da zona.
    static let revisoesPorConversa = 4

    private let url: URL
    private let fm: FileManager
    private var carregadas: [Entrada]?

    init(url: URL, fm: FileManager = .default) {
        self.url = url
        self.fm = fm
    }

    func marcador(para equipe: EquipeDisponivel) -> Data? {
        entradas().first {
            $0.equipeID == equipe.id && $0.referencia == Self.referencia(de: equipe)
        }?.marcador
    }

    /// Revisões guardadas com o marcador atual da equipe.
    func revisoes(para equipe: EquipeDisponivel) -> [ArquivoID: Set<Date>] {
        guard let entrada = entradas().first(where: {
            $0.equipeID == equipe.id && $0.referencia == Self.referencia(de: equipe)
        }) else { return [:] }
        var resultado: [ArquivoID: Set<Date>] = [:]
        for (nome, datas) in entrada.revisoes ?? [:] {
            guard let id = UUID(uuidString: nome).map(ArquivoID.init(rawValue:)) else { continue }
            resultado[id] = Set(datas)
        }
        return resultado
    }

    /// `revisoes` nulo mantém as já guardadas para a mesma equipe e zona.
    func guardar(
        _ marcador: Data?,
        revisoes: [ArquivoID: Set<Date>]? = nil,
        para equipe: EquipeDisponivel
    ) throws {
        var atuais = entradas()
        let referencia = Self.referencia(de: equipe)
        let anteriores = atuais.first { $0.equipeID == equipe.id && $0.referencia == referencia }?.revisoes
        atuais.removeAll { $0.equipeID == equipe.id }
        if let marcador {
            let guardadas = revisoes.map { mapa in
                Dictionary(uniqueKeysWithValues: mapa.compactMap { id, datas -> (String, [Date])? in
                    guard !datas.isEmpty else { return nil }
                    return (id.rawValue.uuidString, Array(datas.sorted().suffix(Self.revisoesPorConversa)))
                })
            } ?? anteriores
            atuais.append(
                Entrada(equipeID: equipe.id, referencia: referencia, marcador: marcador, revisoes: guardadas)
            )
        }
        try salvar(atuais)
    }

    func descartar(daEquipeComID equipeID: String) throws {
        var atuais = entradas()
        guard atuais.contains(where: { $0.equipeID == equipeID }) else { return }
        atuais.removeAll { $0.equipeID == equipeID }
        try salvar(atuais)
    }

    private static func referencia(de equipe: EquipeDisponivel) -> String {
        [equipe.bancoCloudKit, equipe.donoDaZonaCloudKit, equipe.zonaCloudKit]
            .map { $0 ?? "" }
            .joined(separator: "\u{1F}")
    }

    private func entradas() -> [Entrada] {
        if let carregadas { return carregadas }
        let lidas = (try? Data(contentsOf: url))
            .flatMap { try? JSONDecoder().decode([Entrada].self, from: $0) } ?? []
        carregadas = lidas
        return lidas
    }

    private func salvar(_ entradas: [Entrada]) throws {
        try fm.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try JSONEncoder().encode(entradas).write(to: url, options: .atomic)
        carregadas = entradas
    }
}
