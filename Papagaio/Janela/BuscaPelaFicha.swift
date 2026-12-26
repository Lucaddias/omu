import Foundation
import PapagaioCore

/// O que só a ficha da conversa sabe: quem participou, a pasta, o dia e quanto durou.
enum BuscaPelaFicha {
    static func casa(_ arquivo: Arquivo, termo: String) -> Bool {
        let ficha = PreferenciasVisuaisDoArquivo.metadados(arquivo.id)
        let participantes = ficha.participantes.map {
            $0 == 1 ? "1 participante".localized : "%d participantes".localized($0)
        }
        return [
            PreferenciasVisuaisDoArquivo.pasta(arquivo.id),
            ficha.entrevistado, ficha.entrevistadores, ficha.descricao, ficha.formato,
            DataDigitada.textoComHora(de: arquivo.criadoEm), arquivo.duracao.comoDuracaoPorExtenso, participantes,
        ]
        .compactMap(\.self)
        .contains { $0.casaComBusca(termo) }
    }
}
