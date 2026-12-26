import Observation
import PapagaioCore
import SwiftUI

/// Onde a pessoa está na janela: o lugar da barra lateral, a conversa aberta ao lado e a gravação.
@MainActor
@Observable
final class NavegacaoDoMac {
    enum Lugar: Hashable {
        case conversas, favoritas
        case pasta(String)
        case tarefas, midias, apagadas
        case perfil, equipe

        /// Lista de um lado, conversa do outro. Os outros lugares usam a largura toda.
        var temConversas: Bool {
            switch self {
            case .conversas, .favoritas, .pasta: true
            case .tarefas, .midias, .apagadas, .perfil, .equipe: false
            }
        }
    }

    var lugar: Lugar = .conversas {
        didSet { if lugar != oldValue { gravacaoAberta = false } }
    }
    /// As conversas marcadas na lista. Com uma só, é ela que está aberta ao lado.
    var selecao: Set<ArquivoID> = [] {
        didSet {
            guard selecao != oldValue else { return }
            if foco?.conversa != aberta { foco = nil }
            if !selecao.isEmpty { gravacaoAberta = false }
        }
    }
    /// A tela da gravação no lugar da conversa. Sair dela não para de gravar.
    private(set) var gravacaoAberta = false
    /// O que estava aberto quando a gravação tomou o lugar.
    @ObservationIgnored private var antesDaGravacao: Set<ArquivoID> = []
    @ObservationIgnored private var espacoDaSelecao: EspacoID?
    let busca = BuscaNaBiblioteca()
    /// Onde a bola mora, na janela: é para lá que a da abertura cai.
    var lugarDaBola: TelaDeAbertura.Alvo?
    /// Some enquanto a da abertura está no ar: as duas são a mesma.
    var bolaNoLugar = false
    /// Muda para levar o cursor ao campo de busca.
    private(set) var pedidosDeBusca = 0

    private var foco: (conversa: ArquivoID, ponto: FocoNaConversa)?

    var aberta: ArquivoID? { selecao.count == 1 ? selecao.first : nil }
    var focoDaAberta: FocoNaConversa? { foco.flatMap { $0.conversa == aberta ? $0.ponto : nil } }

    func abrir(_ id: ArquivoID, foco ponto: FocoNaConversa? = nil) {
        if !lugar.temConversas { lugar = .conversas }
        foco = ponto.map { (id, $0) }
        selecao = [id]
        gravacaoAberta = false
    }

    func reconciliarSelecao(com arquivos: [Arquivo], no espaco: EspacoID) {
        let tinhaEspaco = espacoDaSelecao != nil
        let mudouDeEspaco = espacoDaSelecao != espaco
        espacoDaSelecao = espaco
        let anterior = gravacaoAberta ? antesDaGravacao : selecao
        let validas = anterior.intersection(arquivos.map(\.id))
        guard validas != anterior || (mudouDeEspaco && anterior.isEmpty) else { return }

        let recente = arquivos.max { $0.entradaNaBiblioteca < $1.entradaNaBiblioteca }
        let nova = validas.isEmpty ? recente.map { Set([$0.id]) } ?? [] : validas
        if gravacaoAberta {
            antesDaGravacao = nova
        } else {
            if validas.isEmpty, mudouDeEspaco, tinhaEspaco, lugar.temConversas { lugar = .conversas }
            selecao = nova
        }
    }

    /// Ao trocar de pasta, a conversa aberta tem de estar na lista: senão, abre a primeira dela.
    func acomodarSelecao(em ids: [ArquivoID]) {
        guard lugar.temConversas, !gravacaoAberta, !busca.ativa, selecao.isDisjoint(with: ids) else { return }
        selecao = Set(ids.prefix(1))
    }

    /// Nada fica marcado na lista: clicar em qualquer conversa, até na de antes, leva a ela.
    func abrirGravacao() {
        if !lugar.temConversas { lugar = .conversas }
        if !gravacaoAberta { antesDaGravacao = selecao }
        selecao = []
        gravacaoAberta = true
    }

    func ocultarGravacao() {
        guard gravacaoAberta else { return }
        gravacaoAberta = false
        if selecao.isEmpty { selecao = antesDaGravacao }
    }

    func irParaBusca() {
        if !lugar.temConversas { lugar = .conversas }
        pedidosDeBusca += 1
    }
}
