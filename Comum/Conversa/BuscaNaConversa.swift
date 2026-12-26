import Foundation
import Observation
import PapagaioCore

typealias SecaoDaConversa = FocoNaConversa.Secao

extension SecaoDaConversa {
    #if os(macOS)
    static let todas: [SecaoDaConversa] = [.resumo, .transcricao, .notas, .tarefas, .midias]
    #else
    static let todas: [SecaoDaConversa] = [.resumo, .transcricao, .notas]
    #endif

    /// Há texto onde procurar.
    var temBusca: Bool { self != .tarefas && self != .midias }

    var titulo: String {
        switch self {
        case .resumo: "Resumo".localized
        case .transcricao: "Transcrição".localized
        case .notas: "Notas".localized
        case .tarefas: "Tarefas".localized
        case .midias: "Mídias".localized
        }
    }
}

/// Onde o termo aparece dentro da conversa aberta.
struct OcorrenciaNaConversa: Equatable, Sendable {
    enum Lugar: Hashable, Sendable {
        case fala(UUID)
        case nota(UUID)
        case visaoGeral
        case passo(Int), responsavel(Int)
        case tema(Int), detalheDoTema(Int)
        case citacao(Int)
    }

    let lugar: Lugar
    /// Posição no texto daquele lugar, em bytes UTF-8.
    let faixa: Range<Int>
}

/// A procura dentro da conversa: a mesma para quem chega pela busca da
/// biblioteca e para quem toca na lupa.
///
/// Vale para a seção aberta, como o "buscar nesta página" de um navegador.
@MainActor
@Observable
final class BuscaNaConversa {
    /// Os textos de uma seção, na ordem em que aparecem.
    typealias Textos = [(lugar: OcorrenciaNaConversa.Lugar, texto: String)]

    var aberta = false
    var termo = ""
    private(set) var ocorrencias: [OcorrenciaNaConversa] = []
    private(set) var atual: Int?
    /// As mesmas ocorrências por lugar: cada linha pega só as suas.
    private(set) var faixas: [OcorrenciaNaConversa.Lugar: [Range<Int>]] = [:]
    /// Falso enquanto o termo digitado ainda não foi procurado.
    private(set) var procurou = false

    var ocorrenciaAtual: OcorrenciaNaConversa? {
        atual.flatMap { ocorrencias.indices.contains($0) ? ocorrencias[$0] : nil }
    }

    func faixaAtual(em lugar: OcorrenciaNaConversa.Lugar) -> Range<Int>? {
        guard let ocorrenciaAtual, ocorrenciaAtual.lugar == lugar else { return nil }
        return ocorrenciaAtual.faixa
    }

    /// Procura fora da `MainActor`: numa reunião de duas horas são centenas de
    /// falas a cada letra digitada.
    func procurar(
        em textos: Textos, preferindo: @escaping @Sendable (OcorrenciaNaConversa) -> Bool = { _ in false }
    ) async {
        let limpo = termo.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !limpo.isEmpty else { return limpar() }
        let (achadas, porLugar, inicial) = await Task.detached(priority: .userInitiated) {
            let achadas = Self.ocorrencias(de: limpo, em: textos)
            return (
                achadas,
                Dictionary(grouping: achadas, by: \.lugar).mapValues { $0.map(\.faixa) },
                achadas.firstIndex(where: preferindo)
            )
        }.value
        guard !Task.isCancelled else { return }
        ocorrencias = achadas
        faixas = porLugar
        atual = achadas.isEmpty ? nil : inicial ?? 0
        procurou = true
    }

    /// Dá a volta nas pontas, como nos navegadores.
    func andar(_ passo: Int) {
        guard let atual, !ocorrencias.isEmpty else { return }
        self.atual = (atual + passo + ocorrencias.count) % ocorrencias.count
    }

    func fechar() {
        aberta = false
        termo = ""
        limpar()
    }

    private func limpar() {
        ocorrencias = []
        faixas = [:]
        atual = nil
        procurou = false
    }

    /// A regra é a da busca da biblioteca: sem diferenciar caixa nem acento.
    nonisolated static func ocorrencias(de termo: String, em textos: Textos) -> [OcorrenciaNaConversa] {
        textos.flatMap { lugar, texto in
            faixas(de: termo, em: texto).map { OcorrenciaNaConversa(lugar: lugar, faixa: $0) }
        }
    }

    nonisolated static func faixas(de termo: String, em texto: String) -> [Range<Int>] {
        var achadas: [Range<Int>] = []
        var inicio = texto.startIndex
        while inicio < texto.endIndex, let achado = texto.range(
            of: termo, options: [.caseInsensitive, .diacriticInsensitive],
            range: inicio..<texto.endIndex, locale: .current
        ), !achado.isEmpty {
            achadas.append(
                texto.utf8.distance(from: texto.startIndex, to: achado.lowerBound)
                    ..< texto.utf8.distance(from: texto.startIndex, to: achado.upperBound)
            )
            inicio = achado.upperBound
        }
        return achadas
    }
}
