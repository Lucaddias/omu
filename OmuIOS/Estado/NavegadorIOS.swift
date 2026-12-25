import Foundation
import Observation
import PapagaioCore

enum AbaOmuIOS: Hashable, CaseIterable {
    case conversas
    case pastas
}

/// Onde abrir a conversa: no topo, ou no ponto que a busca encontrou.
struct FocoNaConversa: Hashable, Sendable {
    enum Secao: Hashable, Sendable { case resumo, transcricao, notas }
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

enum DestinoIOS: Hashable {
    case conversa(ArquivoID, foco: FocoNaConversa? = nil)
    case pasta(String)
    case semPasta
}

enum SecaoDosAjustes: Hashable, Identifiable {
    case inicio, transcricao, equipes, lixeira
    var id: Self { self }
}

/// Para onde a pessoa está olhando. Fica fora das telas para que cada aba
/// guarde sua posição e para que um aviso ou uma gravação concluída possam
/// levar até uma conversa.
@MainActor
@Observable
final class NavegadorIOS {
    var aba: AbaOmuIOS = .conversas
    var caminhoDasConversas: [DestinoIOS] = []
    var caminhoDasPastas: [DestinoIOS] = []
    var gravacaoAberta = false
    /// Sheet de Ajustes, já na seção pedida.
    var ajustes: SecaoDosAjustes?
    /// Sobe a cada toque na aba que já está aberta e na raiz: a lista volta
    /// ao topo.
    private(set) var pedidosDeTopo = 0

    func escolher(_ nova: AbaOmuIOS) {
        guard nova == aba else {
            aba = nova
            return
        }
        switch nova {
        case .conversas:
            if caminhoDasConversas.isEmpty { pedidosDeTopo += 1 } else { caminhoDasConversas = [] }
        case .pastas:
            if caminhoDasPastas.isEmpty { pedidosDeTopo += 1 } else { caminhoDasPastas = [] }
        }
    }

    func abrirConversa(_ id: ArquivoID, foco: FocoNaConversa? = nil) {
        gravacaoAberta = false
        ajustes = nil
        aba = .conversas
        caminhoDasConversas = [.conversa(id, foco: foco)]
    }
}
