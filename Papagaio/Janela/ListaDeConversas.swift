import PapagaioCore
import SwiftUI

/// As conversas por data, com a busca em cima. Uma marcada abre ao lado; várias, só mostram o que dá para fazer
/// com todas.
struct ListaDeConversas: View {
    let loja: LojaDoMac
    @Bindable var navegacao: NavegacaoDoMac
    let pastas: PastasDoMac
    let acoes: AcoesNaLista
    let reunioes: AnyView?
    let modelos: ModelosViewModel?

    @Environment(\.altoDaJanela) private var alto
    @State private var agrupador = AgrupadorDeConversas()
    @State private var regua = ReguaDeDatas()
    @FocusState private var listaEmFoco: Bool

    private var cartoes: [CartaoDaConversa] {
        switch navegacao.lugar {
        case .favoritas, .pasta: loja.cartoes.filter { pastas.pertence($0.id, a: navegacao.lugar) }
        default: loja.cartoes
        }
    }

    private var titulo: String {
        switch navegacao.lugar {
        case .favoritas: "Favoritas".localized
        case let .pasta(nome): nome
        default: "Conversas".localized
        }
    }

    var body: some View {
        let cartoes = cartoes
        VStack(spacing: 0) {
            cabecalho(quantidade: cartoes.count)
            if let modelos { FaixaDosModelos(modelos: modelos, aoAbrirAjustes: acoes.aoAbrirAjustes) }
            conteudo(cartoes)
        }
        .defaultFocus($listaEmFoco, true)
        .background(OmuTema.fundo.ignoresSafeArea())
        .task(id: chaveDaBusca) { await navegacao.busca.buscar(com: loja.buscar) }
        .onChange(of: navegacao.lugar, initial: true) { navegacao.acomodarSelecao(em: self.cartoes.map(\.id)) }
        .onReceive(NotificationCenter.default.publisher(for: .NSCalendarDayChanged).receive(on: RunLoop.main)) { _ in
            regua = ReguaDeDatas()
        }
    }

    /// Refaz a busca quando o termo muda, quando uma conversa muda embaixo dela ou ao trocar de espaço.
    private var chaveDaBusca: String {
        guard navegacao.busca.ativa else { return "" }
        let espaco = loja.biblioteca.espacoDaListaCarregada?.rawValue.uuidString ?? ""
        return "\(navegacao.busca.termo)|\(espaco)|\(loja.biblioteca.revisoes.values.reduce(0, +))"
    }

    // MARK: - Alto

    private func cabecalho(quantidade: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(titulo)
                    .font(OmuTema.Tipo.secao)
                    .foregroundStyle(OmuTema.texto)
                    .lineLimit(1)
                    .accessibilityAddTraits(.isHeader)
                if quantidade > 0 {
                    Text("\(quantidade)")
                        .font(OmuTema.Tipo.apoio)
                        .monospacedDigit()
                        .foregroundStyle(OmuTema.textoSecundario)
                }
            }
            if !loja.biblioteca.arquivos.isEmpty {
                CampoDeBusca(
                    titulo: "Buscar em títulos, falas e notas".localized, texto: Bindable(navegacao.busca).texto,
                    aoConfirmar: abrirPrimeiroAchado, pedido: navegacao.pedidosDeBusca
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, OmuTema.Espaco.medio)
        .padding(.top, alto)
        .padding(.bottom, 10)
    }

    private func abrirPrimeiroAchado() {
        guard let resultado = navegacao.busca.resultado, let achado = daqui(resultado).first else { return }
        navegacao.abrir(achado.id, foco: FocoNaConversa(achado, termo: resultado.termo))
    }

    // MARK: - Conteúdo

    @ViewBuilder
    private func conteudo(_ cartoes: [CartaoDaConversa]) -> some View {
        if navegacao.busca.ativa {
            resultados
        } else if cartoes.isEmpty, reunioesDaqui == nil {
            vazio
                .focusable()
                .focused($listaEmFoco)
                .focusEffectDisabled()
        } else {
            lista(agrupador.grupos(de: cartoes, regua: regua))
        }
    }

    private func lista(_ grupos: [GrupoDeData]) -> some View {
        ScrollViewReader { rolagem in
            List(selection: $navegacao.selecao) {
                reunioesDaqui
                ForEach(grupos) { grupo in
                    Section {
                        ForEach(grupo.cartoes) { cartao in
                            LinhaDaConversa(
                                cartao: cartao, situacao: loja.situacao(de: cartao), regua: regua,
                                grupo: grupo.faixa, pasta: pastaNaLinha(cartao.id), andamento: loja.andamento(de: cartao.id),
                                aoAgir: { acoes.agir($0, em: cartao.id) }
                            )
                            .linhaDoMac(marcada: navegacao.selecao.contains(cartao.id), favorita: pastas.favorita(cartao.id))
                            .tag(cartao.id)
                            .draggable(ConversaArrastada(id: cartao.id))
                        }
                    } header: {
                        TituloDeGrupo(grupo.titulo)
                    }
                }
            }
            .listaDoMac()
            .focused($listaEmFoco)
            .contextMenu(forSelectionType: ArquivoID.self) { acoes.menu(para: $0) }
            .onDeleteCommand { acoes.apagar(navegacao.selecao) }
            .onChange(of: navegacao.aberta) { _, nova in
                if let nova { withAnimation(OmuTema.Movimento.rapido) { rolagem.scrollTo(nova) } }
            }
        }
    }

    private var reunioesDaqui: AnyView? { navegacao.lugar == .conversas ? reunioes : nil }

    /// Dentro da pasta, dizer a pasta em cada linha seria repetir o título.
    private func pastaNaLinha(_ id: ArquivoID) -> String? {
        if case .pasta = navegacao.lugar { return nil }
        return pastas.pasta(de: id)
    }

    @ViewBuilder
    private var resultados: some View {
        if navegacao.busca.falhou {
            centrado { EstadoVazio(titulo: "A busca falhou".localized, mensagem: "Suas conversas continuam guardadas. Tente de novo.".localized, simbolo: "exclamationmark.magnifyingglass") }
        } else if let resultado = navegacao.busca.resultado {
            let achados = daqui(resultado)
            let fora = resultado.achados.count { loja.cartao($0.id) != nil } - achados.count
            if achados.isEmpty {
                centrado {
                    EstadoVazio(
                        titulo: "Nada com “%@”".localized(resultado.termo),
                        mensagem: "A busca olha títulos, falas, notas, resumos e a ficha de cada conversa.".localized,
                        simbolo: "magnifyingglass"
                    ) { if fora > 0 { emTodas(fora) } }
                }
            } else {
                List(selection: marcadosNaBusca(resultado)) {
                    Section {
                        ForEach(achados) { achado in
                            LinhaDoAchado(achado: achado, termo: resultado.termo, regua: regua, pasta: pastaNaLinha(achado.id))
                                .linhaDoMac(marcada: navegacao.selecao.contains(achado.id), favorita: pastas.favorita(achado.id))
                                .tag(achado.id)
                        }
                        if fora > 0 {
                            emTodas(fora)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, OmuTema.Espaco.curto)
                                .listRowSeparator(.hidden)
                                .selectionDisabled()
                        }
                    } header: {
                        TituloDeGrupo(achados.count == 1 ? "1 conversa".localized : "%d conversas".localized(achados.count))
                    }
                }
                .listaDoMac()
                .contextMenu(forSelectionType: ArquivoID.self) { acoes.menu(para: $0) }
                .onDeleteCommand { acoes.apagar(navegacao.selecao) }
            }
        } else {
            Color.clear
        }
    }

    /// A busca olha a biblioteca inteira. Numa pasta ou nas favoritas, a lista mostra o que é dali e conta o resto.
    /// Ao trocar de espaço, o que sobrou da busca anterior não é mais daqui.
    private func daqui(_ resultado: BuscaNaBiblioteca.Resultado) -> [AchadoDaBusca] {
        resultado.achados.filter { loja.cartao($0.id) != nil && pastas.pertence($0.id, a: navegacao.lugar) }
    }

    private func emTodas(_ quantas: Int) -> some View {
        Button(quantas == 1 ? "Ver mais 1 em Conversas".localized : "Ver mais %d em Conversas".localized(quantas)) {
            navegacao.lugar = .conversas
        }
        .buttonStyle(EstiloDeBotaoNaLinha())
    }

    /// Na busca, abrir é abrir no ponto em que o termo aparece.
    private func marcadosNaBusca(_ resultado: BuscaNaBiblioteca.Resultado) -> Binding<Set<ArquivoID>> {
        Binding { navegacao.selecao } set: { novos in
            if novos.count == 1, let id = novos.first, let achado = resultado.achados.first(where: { $0.id == id }) {
                navegacao.abrir(id, foco: FocoNaConversa(achado, termo: resultado.termo))
            } else {
                navegacao.selecao = novos
            }
        }
    }

    @ViewBuilder
    private var vazio: some View {
        centrado {
            switch navegacao.lugar {
            case .favoritas:
                EstadoVazio(titulo: "Nenhuma favorita".localized, mensagem: "Clique com o botão direito numa conversa para marcar as que você mais procura.".localized, simbolo: "star")
            case .pasta:
                EstadoVazio(titulo: "Pasta vazia".localized, mensagem: "Arraste conversas para o nome dela, na barra ao lado.".localized, simbolo: "folder")
            default:
                // Quem recebe a pessoa é a área ao lado.
                Color.clear
            }
        }
    }

    private func centrado(@ViewBuilder _ conteudo: () -> some View) -> some View {
        conteudo().frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    /// A lista do sistema, com teclado e seleção, na paleta do app.
    func listaDoMac() -> some View {
        listStyle(.inset)
            .scrollContentBackground(.hidden)
            .background(SemRealceDoSistema())
            .environment(\.defaultMinListRowHeight, 20)
    }

    /// O realce da linha é do app: o do sistema pintaria tudo de uma cor só e apagaria a prévia.
    func linhaDoMac(marcada: Bool, favorita: Bool) -> some View {
        padding(.horizontal, 6)
            .overlay(alignment: .topTrailing) {
                if favorita {
                    Image(systemName: "star.fill")
                        .font(.system(size: 9))
                        .foregroundStyle(OmuTema.destaque)
                        .padding(.top, 9)
                        .accessibilityLabel("Favorita".localized)
                }
            }
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 1, leading: 4, bottom: 1, trailing: 4))
            .listRowBackground(
                RoundedRectangle(cornerRadius: OmuTema.Raio.controle, style: .continuous)
                    .fill(marcada ? OmuTema.destaqueSuave : .clear)
                    .padding(.horizontal, 6)
            )
    }
}

/// "Hoje", "Ontem": fica no lugar enquanto as conversas daquele dia passam.
struct TituloDeGrupo: View {
    private let texto: String
    init(_ texto: String) { self.texto = texto }

    var body: some View {
        Text(texto)
            .font(OmuTema.Tipo.nota.weight(.semibold))
            .foregroundStyle(OmuTema.textoSecundario)
            .padding(.leading, 6)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OmuTema.fundo)
            .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
            .listSectionSeparator(.hidden)
    }
}

/// Desliga o realce que a tabela do sistema desenha por cima das linhas.
private struct SemRealceDoSistema: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Buscadora() }
    func updateNSView(_ view: NSView, context: Context) { (view as? Buscadora)?.procurar() }

    private final class Buscadora: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            procurar()
        }

        func procurar() {
            Task { @MainActor [weak self] in
                guard let self, let raiz = self.superview?.superview else { return }
                for tabela in Self.tabelas(em: raiz) {
                    tabela.selectionHighlightStyle = .none
                    // Preso no alto, o título do dia ganha um traço do sistema.
                    tabela.floatsGroupRows = false
                }
            }
        }

        private static func tabelas(em view: NSView) -> [NSTableView] {
            if let tabela = view as? NSTableView { return [tabela] }
            return view.subviews.flatMap(tabelas(em:))
        }
    }
}
