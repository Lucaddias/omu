import PapagaioCore
import SwiftUI

/// A janela: os lugares do app de um lado; do outro, a lista com a conversa aberta, ou uma página inteira.
struct JanelaPrincipal<Conta: View, Pagina: View, Gravacao: View>: View {
    let loja: LojaDoMac
    @Bindable var navegacao: NavegacaoDoMac
    let pastas: PastasDoMac
    let acoes: AcoesNaLista
    let quantidades: BarraLateral<Conta>.Quantidades
    let reunioes: AnyView?
    let modelos: ModelosViewModel?
    let responsaveis: [ResponsavelDaTarefa]
    let podeGravar: Bool
    let aoGravar: () -> Void
    let aoImportar: () -> Void
    let aoSoltarArquivos: ([URL]) -> Void
    let aoNotificarTarefa: (String, String) -> Void
    @ViewBuilder let conta: () -> Conta
    @ViewBuilder let pagina: (NavegacaoDoMac.Lugar) -> Pagina
    @ViewBuilder let gravacao: () -> Gravacao

    @SceneStorage("larguraDaLista") private var larguraDaLista = 320.0
    @State private var larguraNoComeco: Double?
    @State private var larguraDaJanela: CGFloat = 0
    @State private var larguraDoConteudo: CGFloat = 0
    @State private var recolhimento = RecolhimentoDaBarra()
    @State private var recebendoArquivo = false
    #if DEBUG
    @State private var colunas: NavigationSplitViewVisibility = Demonstracao.ativa && Demonstracao.barraEscondida
        ? .detailOnly
        : .all
    #else
    @State private var colunas = NavigationSplitViewVisibility.all
    #endif

    private var bola: EstadoDaBola {
        EstadoDaBola(
            emCurso: loja.gravador.gravando, captando: loja.gravador.estado == .gravando,
            segundos: loja.gravador.segundos
        )
    }

    private var estreita: Bool { larguraDaJanela > 0 && larguraDaJanela < MedidasDaJanela.comBarra }
    private var comBarra: Bool { colunas != .detailOnly }
    private var gravando: Bool { loja.gravador.gravando }

    var body: some View {
        NavigationSplitView(columnVisibility: $colunas) {
            BarraLateral(
                navegacao: navegacao, pastas: pastas, quantidades: quantidades, bola: bola, podeGravar: podeGravar,
                acoes: acoes, aoGravar: aoGravar, aoImportar: aoImportar, conta: conta
            )
            .navigationSplitViewColumnWidth(min: 200, ideal: 224, max: 300)
        } detail: {
            Group {
                if navegacao.lugar.temConversas {
                    listaEConversa
                } else if navegacao.gravacaoAberta, gravando {
                    gravacao()
                } else {
                    pagina(navegacao.lugar)
                }
            }
            // Sobe até o alto: a faixa do título ficaria vazia. Sem a barra lateral, os botões da janela caem em cima
            // do conteúdo, e ele desce.
            .environment(\.altoDaJanela, comBarra ? 14 : 48)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { larguraDoConteudo = $0 }
            .ignoresSafeArea(.container, edges: .top)
            .background(OmuTema.fundo.ignoresSafeArea())
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { antes, agora in
            larguraDaJanela = agora
            guard let abrir = recolhimento.mudou(de: antes, para: agora, aberta: comBarra) else { return }
            colunas = abrir ? .all : .detailOnly
        }
        .onChange(of: colunas) { if comBarra { recolhimento.aPessoaAbriu() } }
        // Na janela estreita a barra é um menu: escolher um lugar ou uma conversa a fecha.
        .onChange(of: navegacao.lugar) { fecharMenu() }
        .onChange(of: navegacao.aberta) { fecharMenu() }
        .overlay(alignment: .bottom) {
            VStack(spacing: OmuTema.Espaco.curto) {
                AvisoView(avisos: loja.avisos)
                if gravando, !comBarra, !navegacao.gravacaoAberta { PilulaDaGravacao(bola: bola, aoVoltar: aoGravar) }
            }
            .padding(.bottom, 84)
        }
        .dropDestination(for: URL.self) { urls, _ in
            aoSoltarArquivos(urls)
            return true
        } isTargeted: { recebendoArquivo = $0 }
        .overlay { if recebendoArquivo { alvoDoArquivo } }
    }

    private func fecharMenu() {
        if estreita, comBarra { withAnimation(OmuTema.Movimento.padrao) { colunas = .detailOnly } }
    }

    private var listaEConversa: some View {
        let soALista = estreita && comBarra && !(navegacao.gravacaoAberta && gravando)
        return HStack(spacing: 0) {
            ListaDeConversas(
                loja: loja, navegacao: navegacao, pastas: pastas, acoes: acoes, reunioes: reunioes, modelos: modelos
            )
            .frame(width: soALista ? nil : MedidasDaJanela.lista(escolhida: larguraDaLista, em: larguraDoConteudo))
            if !soALista {
                divisa
                aoLado.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    @ViewBuilder
    private var aoLado: some View {
        if navegacao.gravacaoAberta, gravando {
            gravacao()
        } else if let id = navegacao.aberta {
            ConversaNoMac(
                loja: loja, pastas: pastas, acoes: acoes, id: id, foco: navegacao.focoDaAberta,
                responsaveis: responsaveis, aoNotificarTarefa: aoNotificarTarefa
            )
            .id(Aberta(id: id, foco: navegacao.focoDaAberta))
        } else if navegacao.selecao.count > 1 {
            EstadoVazio(
                titulo: "%d conversas marcadas".localized(navegacao.selecao.count),
                mensagem: "Clique com o botão direito para mover, marcar como favoritas ou apagar todas de uma vez.".localized,
                simbolo: "checklist"
            )
        } else if loja.biblioteca.arquivos.isEmpty {
            BoasVindasDaBiblioteca(podeGravar: podeGravar, aoGravar: aoGravar, aoImportar: aoImportar)
        } else if !loja.cartoes.contains(where: { pastas.pertence($0.id, a: navegacao.lugar) }) {
            // A lista ao lado já diz que não há nada ali.
            Color.clear
        } else {
            EstadoVazio(
                titulo: "Nenhuma conversa aberta".localized,
                mensagem: "Escolha uma na lista para ler o resumo, a transcrição e as notas.".localized,
                simbolo: "text.bubble"
            )
        }
    }

    private struct Aberta: Hashable {
        let id: ArquivoID
        let foco: FocoNaConversa?
    }

    private var divisa: some View {
        OmuTema.borda.opacity(0.5)
            .frame(width: 0.5)
            .ignoresSafeArea()
            .overlay {
                Color.clear
                    .frame(width: 9)
                    .contentShape(.rect)
                    .pointerStyle(.columnResize)
                    .gesture(
                        DragGesture(coordinateSpace: .global)
                            .onChanged { gesto in
                                let inicio = larguraNoComeco ?? MedidasDaJanela.lista(escolhida: larguraDaLista, em: larguraDoConteudo)
                                larguraNoComeco = inicio
                                larguraDaLista = MedidasDaJanela.lista(escolhida: inicio + gesto.translation.width, em: larguraDoConteudo)
                            }
                            .onEnded { _ in larguraNoComeco = nil }
                    )
            }
    }

    private var alvoDoArquivo: some View {
        RoundedRectangle(cornerRadius: OmuTema.Raio.cartao, style: .continuous)
            .strokeBorder(OmuTema.destaque, style: StrokeStyle(lineWidth: 2, dash: [8, 6]))
            .background(OmuTema.fundo.opacity(0.86), in: .rect(cornerRadius: OmuTema.Raio.cartao))
            .overlay {
                EstadoVazio(
                    titulo: "Solte para importar".localized,
                    mensagem: "O áudio entra na biblioteca e começa a ser transcrito.".localized,
                    simbolo: "square.and.arrow.down"
                )
            }
            .padding(OmuTema.Espaco.medio)
            .allowsHitTesting(false)
    }
}

extension EnvironmentValues {
    /// Quanto o conteúdo deixa livre no alto da janela.
    @Entry var altoDaJanela: CGFloat = 14
}
