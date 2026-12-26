import Foundation
import PapagaioCore

/// Onde abrir a conversa: no topo, ou no ponto que a busca encontrou.
struct FocoNaConversa: Hashable, Sendable {
    enum Secao: Hashable, Sendable {
        case resumo, transcricao, notas
        /// Só no Mac.
        case tarefas, midias
    }
    var secao: Secao
    var momento: TimeInterval?
    var trechoID: UUID?
    var termo: String?

    init(secao: Secao, momento: TimeInterval? = nil, trechoID: UUID? = nil, termo: String? = nil) {
        self.secao = secao
        self.momento = momento
        self.trechoID = trechoID
        self.termo = termo
    }

    init?(_ achado: AchadoDaBusca, termo: String) {
        switch achado.origem {
        case .titulo: return nil
        case .resumo: self.init(secao: .resumo, termo: termo)
        case .nota: self.init(secao: .notas, momento: achado.inicio, termo: termo)
        case .fala: self.init(secao: .transcricao, momento: achado.inicio, trechoID: achado.trechoID, termo: termo)
        }
    }
}
