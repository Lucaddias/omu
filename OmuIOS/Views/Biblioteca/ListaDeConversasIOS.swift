import Combine
import PapagaioCore
import SwiftUI
import UIKit

/// A lista de conversas de todas as telas: por data, com as mesmas ações de
/// renomear, mover e apagar.
struct ListaDeConversasIOS<Cabecalho: View, Vazio: View>: View {
    let store: OmuIOSStore
    let cartoes: [CartaoDaConversa]
    var mostrarPasta = true
    var topo: TopoDaLista?
    @ViewBuilder var cabecalho: () -> Cabecalho
    @ViewBuilder var vazio: () -> Vazio

    @State private var acoes = AcoesDeConversaIOS()
    @State private var agrupador = AgrupadorDeConversas()
    @State private var regua = ReguaDeDatas()
    /// Do alto da lista ao fim da área segura.
    @State private var alturaDaLista: CGFloat = 0
    @Environment(\.alturaDoRodape) private var alturaDoRodape
    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento

    var body: some View {
        List {
            cabecalho()
            // Dentro da lista, e não por cima: com texto grande ou deitado, ele
            // rola em vez de sumir atrás da barra.
            if cartoes.isEmpty && store.biblioteca.carregada {
                Section {
                    // Centrado no que sobra entre o alto e a barra.
                    vazio()
                        .frame(
                            maxWidth: .infinity,
                            minHeight: max(0, alturaDaLista - alturaDoRodape - OmuIOSTema.Espaco.amplo)
                        )
                        .linhaSolta()
                }
            }
            ForEach(agrupador.grupos(de: cartoes, regua: regua)) { grupo in
                Section {
                    ForEach(grupo.cartoes) { cartao in
                        LinhaViva(
                            cartao: cartao, regua: regua, grupo: grupo.faixa, mostrarPasta: mostrarPasta,
                            store: store, acoes: acoes
                        )
                    }
                } header: {
                    CabecalhoDeSecaoIOS(grupo.titulo)
                }
            }
        }
        .listStyle(.insetGrouped)
        .listSectionSpacing(OmuIOSTema.Espaco.largo)
        .margensDaLista()
        .fundoOmu()
        .folgaDoRodape()
        .acompanhaOTopo(topo)
        .onScrollGeometryChange(for: CGFloat.self) { geo in
            geo.containerSize.height - geo.contentInsets.top - geo.contentInsets.bottom
        } action: { _, nova in
            alturaDaLista = nova
        }
        // A conversa que chega empurra as outras; a que sai fecha o espaço.
        .animation(reduzirMovimento ? nil : OmuIOSTema.Movimento.padrao, value: cartoes.map(\.id))
        .folhasDasAcoes(acoes, store: store)
        .onReceive(ViradaDoDia.avisos) { _ in regua = ReguaDeDatas() }
    }
}

extension ListaDeConversasIOS where Cabecalho == EmptyView {
    init(
        store: OmuIOSStore, cartoes: [CartaoDaConversa], mostrarPasta: Bool = true,
        topo: TopoDaLista? = nil, @ViewBuilder vazio: @escaping () -> Vazio
    ) {
        self.init(
            store: store, cartoes: cartoes, mostrarPasta: mostrarPasta, topo: topo,
            cabecalho: { EmptyView() }, vazio: vazio
        )
    }
}

/// Lê o que muda sozinho: a etapa da transcrição e a pasta. Fica fora da lista
/// para que cada passo do trabalho redesenhe só as linhas à vista, e não as
/// trezentas.
private struct LinhaViva: View {
    let cartao: CartaoDaConversa
    let regua: ReguaDeDatas
    let grupo: FaixaDeData
    let mostrarPasta: Bool
    let store: OmuIOSStore
    let acoes: AcoesDeConversaIOS

    @Environment(NavegadorIOS.self) private var navegador: NavegadorIOS?

    var body: some View {
        let situacao = store.situacao(de: cartao)
        NavigationLink(value: DestinoIOS.conversa(cartao.id)) {
            LinhaDaConversaIOS(
                cartao: cartao, situacao: situacao, regua: regua, grupo: grupo,
                pasta: mostrarPasta ? store.pastas.pasta(de: cartao.id) : nil
            ) {
                $0.executar(em: cartao.id, store: store, navegador: navegador)
            }
            .animation(OmuIOSTema.Movimento.padrao, value: situacao)
        }
        .navigationLinkIndicatorVisibility(.hidden)
        .linhaOmu()
        .gestosDaConversa(cartao, store: store, acoes: acoes)
    }
}

/// Título de grupo: quieto, para o olho ir primeiro ao nome das conversas.
struct CabecalhoDeSecaoIOS: View {
    let titulo: String

    init(_ titulo: String) { self.titulo = titulo }

    var body: some View {
        Text(titulo)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(OmuIOSTema.textoSecundario)
            .textCase(nil)
    }
}

// MARK: - Margens

private struct MargensDaLista: ViewModifier {
    @State private var margem = OmuIOSTema.Espaco.largo

    func body(content: Content) -> some View {
        content
            .contentMargins(.horizontal, margem, for: .scrollContent)
            .contentMargins(.top, OmuIOSTema.Espaco.curto, for: .scrollContent)
            .environment(\.defaultMinListRowHeight, 1)
            .onGeometryChange(for: CGFloat.self) { geo in
                // A lista conta a margem a partir da borda da tela, e não da
                // área segura: deitado, uma margem menor que ela some.
                let lado = max(geo.safeAreaInsets.leading, geo.safeAreaInsets.trailing)
                let total = geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing
                return max(lado + OmuIOSTema.Espaco.largo, (total - OmuIOSTema.Largura.leitura) / 2)
            } action: {
                margem = $0
            }
    }
}

extension View {
    /// A margem da página no iPhone; no iPad e deitado, a largura de leitura
    /// centrada, com a barra de rolagem na borda da tela.
    func margensDaLista() -> some View { modifier(MargensDaLista()) }
}

// MARK: - Topo

/// Sabe se a lista está no alto e a leva até lá. É como a tela responde ao
/// toque na aba que já está aberta.
@MainActor
@Observable
final class TopoDaLista {
    @ObservationIgnored fileprivate(set) var chegou = true
    fileprivate(set) var pedidos = 0

    func subir() { pedidos += 1 }
}

private struct AcompanhaOTopo: ViewModifier {
    let topo: TopoDaLista
    @State private var posicao = ScrollPosition(edge: .top)
    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento

    func body(content: Content) -> some View {
        content
            .scrollPosition($posicao)
            .onScrollGeometryChange(for: Bool.self) { geo in
                geo.contentOffset.y + geo.contentInsets.top < 12
            } action: { _, noAlto in
                topo.chegou = noAlto
            }
            .onChange(of: topo.pedidos) {
                withAnimation(reduzirMovimento ? nil : OmuIOSTema.Movimento.padrao) { posicao.scrollTo(edge: .top) }
            }
    }
}

extension View {
    @ViewBuilder
    func acompanhaOTopo(_ topo: TopoDaLista?) -> some View {
        if let topo { modifier(AcompanhaOTopo(topo: topo)) } else { self }
    }
}

// MARK: - Virada do dia

/// "Hoje" vira "Ontem" com o app aberto ou quando ele volta no dia seguinte.
enum ViradaDoDia {
    @MainActor static var avisos: some Publisher<Notification, Never> {
        NotificationCenter.default.publisher(for: .NSCalendarDayChanged)
            .merge(with: NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification))
            .receive(on: DispatchQueue.main)
    }
}

extension View {
    /// Conteúdo da lista que não é linha: sem fundo, sem traço e sem recuo.
    func linhaSolta() -> some View {
        listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}
