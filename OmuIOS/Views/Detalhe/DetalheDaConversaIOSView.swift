import PapagaioCore
import SwiftUI

/// Uma conversa: o que se combinou, o que foi dito e o que se anotou, com o
/// áudio sempre à mão.
struct DetalheDaConversaIOSView: View {
    let store: OmuIOSStore
    let arquivoID: ArquivoID
    var foco: FocoNaConversa?

    var body: some View {
        ConversaAberta(store: store, id: arquivoID, foco: foco)
            // Um aviso ou a busca pode trocar a conversa aberta por outra no
            // mesmo lugar da pilha.
            .id(DestinoIOS.conversa(arquivoID, foco: foco))
    }
}

/// Segura o modelo enquanto a tela existe e o mantém em dia com o banco.
private struct ConversaAberta: View {
    @State private var modelo: ModeloDoDetalhe
    @Environment(\.dismiss) private var voltar
    @Environment(\.scenePhase) private var fase

    init(store: OmuIOSStore, id: ArquivoID, foco: FocoNaConversa?) {
        _modelo = State(initialValue: ModeloDoDetalhe(store: store, conversa: id, foco: foco))
    }

    /// Muda quando a conversa muda no banco ou, na equipe, no que foi baixado.
    private struct Versao: Equatable {
        let revisao: Int
        let daEquipe: CartaoDaConversa?
    }

    private var versao: Versao {
        Versao(
            revisao: modelo.store.biblioteca.revisoes[modelo.id] ?? 0,
            daEquipe: modelo.podeEditar ? nil : modelo.cartao
        )
    }

    var body: some View {
        Group {
            switch modelo.carga {
            case let .sumiu(naLixeira): sumiu(naLixeira: naLixeira)
            case .falhou: falhou
            case .carregando, .pronta: TelaDaConversa(modelo: modelo)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(OmuIOSTema.fundo.ignoresSafeArea())
        .toolbarTitleDisplayMode(.inline)
        .task(id: versao) { await modelo.carregar() }
        .onAppear { modelo.entrar() }
        .onDisappear { modelo.sair() }
        // O iOS pode encerrar o app sem avisar enquanto ele está atrás.
        .onChange(of: fase) { _, nova in if nova == .background { modelo.notas.finalizar() } }
    }

    private func sumiu(naLixeira: Bool) -> some View {
        EstadoVazio(
            titulo: "Esta conversa foi apagada",
            mensagem: naLixeira
                ? "Ela foi para Apagadas recentemente, talvez por outro aparelho seu. Ainda dá para trazer de volta."
                : "Ela não está mais neste aparelho nem no seu iCloud.",
            simbolo: "trash"
        ) {
            VStack(spacing: OmuIOSTema.Espaco.medio) {
                if naLixeira {
                    Button("Trazer de volta") {
                        Task {
                            await modelo.store.biblioteca.restaurar(modelo.id)
                            await modelo.carregar()
                        }
                    }
                    .buttonStyle(.omuPrincipal)
                }
                Button("Voltar") { voltar() }.buttonStyle(.omuSecundario)
            }
        }
    }

    private var falhou: some View {
        EstadoVazio(
            titulo: "Não deu para abrir a conversa",
            mensagem: "O áudio e a transcrição continuam guardados. Tente de novo.",
            simbolo: "exclamationmark.triangle"
        ) {
            Button("Tentar de novo") { Task { await modelo.carregar() } }.buttonStyle(.omuPrincipal)
        }
    }
}

/// O que rola e o que flutua por cima.
struct TelaDaConversa: View {
    let modelo: ModeloDoDetalhe

    @Environment(\.verticalSizeClass) private var alturaDaJanela
    @Environment(\.alturaDoRodape) private var alturaDoRodape
    @State private var tituloNaBarra = false
    @State private var alturaFlutuante: CGFloat = 0

    private var baixa: Bool { alturaDaJanela == .compact }

    var body: some View {
        ScrollViewReader { rolagem in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    CabecalhoDaConversa(modelo: modelo)
                    Section {
                        secao
                    } header: {
                        BarraDeSecoes(modelo: modelo, seletorNaBarraDeCima: baixa)
                    }
                    .id(RolagemDaConversa.topoDaSecao)
                }
                .scrollTargetLayout()
            }
            .folgaDoRodape(extra: alturaFlutuante)
            .scrollDismissesKeyboard(.interactively)
            .onScrollPhaseChange { _, nova in if nova == .interacting { modelo.pessoaRolou() } }
            .onScrollTargetVisibilityChange(idType: UUID.self, threshold: 0.1) { modelo.falasNaTela($0) }
            .onScrollGeometryChange(for: Bool.self) { geometria in
                geometria.contentOffset.y + geometria.contentInsets.top > 44
            } action: { _, passou in
                modelo.longeDoAlto = passou
                withAnimation(OmuIOSTema.Movimento.rapido) { tituloNaBarra = passou }
            }
            .background { RolagemDaConversa(modelo: modelo, rolagem: rolagem) }
        }
        .overlay(alignment: .bottom) {
            FlutuantesDaConversa(modelo: modelo)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { alturaFlutuante = $0 }
                .padding(.bottom, alturaDoRodape)
                .background(alignment: .bottom) { esmaecer }
        }
        .navigationTitle(tituloNaBarra && !baixa ? modelo.titulo : "")
        .toolbar {
            if baixa {
                ToolbarItem(placement: .principal) { SeletorDeSecao(modelo: modelo).frame(maxWidth: 320) }
            }
            AcoesDaConversa(modelo: modelo, comLupa: baixa)
        }
    }

    /// Até o meio do player ou, quando ele não existe, até a curva da barra.
    private var esmaecer: some View {
        let temPlayer = alturaFlutuante >= OmuIOSTema.alvoDeToque
        let queda = temPlayer ? alturaFlutuante / 2 : 60
        return Esmaecer(queda: queda, altura: alturaDoRodape + (temPlayer ? queda : -OmuIOSTema.Espaco.largo))
    }

    @ViewBuilder
    private var secao: some View {
        switch modelo.secao {
        case .resumo: SecaoDoResumo(modelo: modelo)
        case .transcricao: SecaoDaTranscricao(modelo: modelo)
        case .notas: SecaoDasNotas(modelo: modelo)
        }
    }
}

/// Obedece aos pedidos de rolagem e segue a fala. É uma view à parte porque lê
/// o que muda com o áudio correndo: a tela inteira não pode ler.
struct RolagemDaConversa: View {
    static let topoDaSecao = "topo-da-secao"

    let modelo: ModeloDoDetalhe
    let rolagem: ScrollViewProxy

    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento
    @Environment(\.accessibilityVoiceOverEnabled) private var comVoiceOver
    @Environment(\.dynamicTypeSize) private var tamanhoDoTexto

    var body: some View {
        Color.clear
            .onChange(of: modelo.rolagem) { _, pedido in if let pedido { rolar(pedido) } }
            .onChange(of: modelo.escuta.falaAtiva) { modelo.seguirAFala(comVoiceOver: comVoiceOver) }
    }

    private func rolar(_ pedido: ModeloDoDetalhe.Rolagem) {
        let animacao = pedido.animada && !reduzirMovimento ? OmuIOSTema.Movimento.padrao : nil
        // Com o tipo exato de cada id: dentro de `AnyHashable`, a pilha
        // preguiçosa não acha a fala.
        func ir(_ alvo: some Hashable, _ altura: CGFloat) {
            withAnimation(animacao) { rolagem.scrollTo(alvo, anchor: UnitPoint(x: 0.5, y: altura)) }
        }
        switch pedido.destino {
        // No terço de cima: sobra tela para o que vem depois. Com texto
        // enorme, as seções presas no alto ocupam esse terço.
        case let .fala(id): ir(id, tamanhoDoTexto.isAccessibilitySize ? 0.44 : 0.28)
        case let .nota(id): ir(id, 0.4)
        case let .resumo(lugar): ir(lugar, 0.3)
        case .topoDaSecao: ir(Self.topoDaSecao, 0)
        }
    }
}
