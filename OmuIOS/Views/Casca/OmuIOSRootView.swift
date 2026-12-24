import SwiftUI

/// Raiz do app: a aba escolhida e, embaixo, a barra única com o botão de
/// gravar no "bump" central, sempre à mão.
///
/// Ajustes não é aba: é visitado raramente, então fica na engrenagem da
/// barra superior e abre como sheet.
struct OmuIOSRootView: View {
    let store: OmuIOSStore
    @Bindable var navegador: NavegadorIOS

    /// Como a abertura entrega o app: a bola cai, toca a barra e o resto sobe.
    private enum Chegada: Int, Comparable {
        case esperando, caindo, pousada, completa
        static func < (a: Self, b: Self) -> Bool { a.rawValue < b.rawValue }
    }

    @Environment(\.scenePhase) private var fase
    @Environment(\.accessibilityReduceMotion) private var reduzirMovimento
    @Namespace private var espacoDaBola
    @State private var chegada: Chegada = .esperando
    @State private var tamanho = CGSize(width: 390, height: 844)
    @State private var alvo: TelaDeAberturaIOS.Alvo?
    @State private var tranco: CGFloat = 0
    @State private var tecladoAberto = false
    @State private var alturaDoRodape: CGFloat = 0
    /// A bola da abertura já deu lugar ao botão de verdade.
    @State private var bolaNaBarra = false

    private static let idDaBola = "bola"
    private var medidas: MedidasDaBarra { .para(tamanho) }

    private var lendoConversa: Bool {
        let caminho = navegador.aba == .conversas ? navegador.caminhoDasConversas : navegador.caminhoDasPastas
        if case .conversa = caminho.last { return true }
        return false
    }

    /// Deitado, player e barra juntos tomam metade da leitura: dentro de uma
    /// conversa fica só o player.
    private var barraRecolhida: Bool {
        tecladoAberto || (lendoConversa && tamanho.height < 500 && !store.gravador.emCurso)
    }

    var body: some View {
        ZStack {
            OmuIOSTema.fundo.ignoresSafeArea()
            abas
                .environment(\.alturaDoRodape, alturaDoRodape)
                .overlay {
                    if chegada != .completa {
                        VeuDaAbertura(centro: alvo?.centro ?? .zero, aberto: chegada >= .pousada)
                    }
                }
                .overlay(alignment: .bottom) { rodape }
            if !bolaNaBarra { abertura }
        }
        .tint(OmuIOSTema.destaqueEscuro)
        .onGeometryChange(for: CGSize.self) { geo in
            // Com as margens somadas: o teclado encolhe a área útil, e a
            // barra não pode trocar de tamanho por causa dele.
            CGSize(
                width: geo.size.width + geo.safeAreaInsets.leading + geo.safeAreaInsets.trailing,
                height: geo.size.height + geo.safeAreaInsets.top + geo.safeAreaInsets.bottom
            )
        } action: { tamanho = $0 }
        .fullScreenCover(isPresented: $navegador.gravacaoAberta) {
            GravacaoIOSView(store: store, aoFechar: { navegador.gravacaoAberta = false })
                .comAvisos(store.avisos)
                .navigationTransition(.zoom(sourceID: Self.idDaBola, in: espacoDaBola))
        }
        .sheet(item: $navegador.ajustes) { secao in
            ConfiguracoesIOSView(store: store, secao: secao)
                .comAvisos(store.avisos)
        }
        .onChange(of: navegador.aba) { store.calar() }
        .task {
            await store.abrir()
            if store.ambiente.semAnimacaoDeAbertura, store.abertura == .pronta {
                bolaNaBarra = true
                chegada = .completa
            }
        }
        .task(id: chegada) {
            // Só depois da animação: iCloud e pendências disputariam a main
            // com ela.
            if chegada == .completa { await store.terminarDeAbrir() }
        }
        .onOpenURL(perform: receber)
        .onChange(of: fase) { _, nova in
            switch nova {
            case .active: Task { await store.voltarAoPrimeiroPlano() }
            case .background: store.irParaSegundoPlano()
            default: break
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { aviso in
            // Com teclado físico só aparece uma tira de atalhos.
            let quadro = aviso.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? CGRect
            withAnimation(OmuIOSTema.Movimento.padrao) { tecladoAberto = (quadro?.height ?? 0) > 120 }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in
            withAnimation(OmuIOSTema.Movimento.padrao) { tecladoAberto = false }
        }
    }

    // MARK: - Abas

    @ViewBuilder
    private var abas: some View {
        // Só nascem com a biblioteca lida, atrás do véu da abertura.
        if store.abertura == .pronta {
            // A `TabView` do sistema, sem a barra dela: guarda a posição, a
            // busca e a conversa aberta de cada aba, e tira a que está
            // escondida do VoiceOver.
            TabView(selection: $navegador.aba) {
                Tab(value: AbaOmuIOS.conversas) {
                    BibliotecaIOSView(store: store, navegador: navegador)
                        .toolbarVisibility(.hidden, for: .tabBar)
                }
                Tab(value: AbaOmuIOS.pastas) {
                    PastasIOSView(store: store, navegador: navegador)
                        .toolbarVisibility(.hidden, for: .tabBar)
                }
            }
            .accessibilityHidden(chegada < .pousada)
        } else {
            Color.clear
        }
    }

    // MARK: - Rodapé

    private var rodape: some View {
        VStack(spacing: OmuIOSTema.Espaco.curto) {
            // Tela cheia e folha mostram os próprios: aqui seriam dois botões
            // iguais, um deles onde ninguém alcança.
            if !navegador.gravacaoAberta, navegador.ajustes == nil { AvisoIOSView(avisos: store.avisos) }
            if !barraRecolhida {
                // Dentro da conversa, quem conta em que pé ela está é a tela.
                if store.avisos.atual == nil, chegada == .completa, !lendoConversa,
                   !store.gravador.emCurso, let atividade = store.atividade {
                    PilulaDeAtividadeIOS(texto: atividade)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                barra
            }
        }
        .animation(OmuIOSTema.Movimento.padrao, value: store.atividade)
        .animation(OmuIOSTema.Movimento.padrao, value: store.avisos.atual?.id)
        .animation(OmuIOSTema.Movimento.padrao, value: barraRecolhida)
        .padding(.bottom, barraRecolhida ? OmuIOSTema.Espaco.curto : 0)
        // A barra em ilha é mais estreita que a tela, e o esmaecer não.
        .frame(maxWidth: .infinity)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { alturaDoRodape = $0 }
        .background(alignment: .bottom) {
            // O texto some antes de chegar à curva, em vez de ser cortado no
            // meio pela bola. Dentro da conversa, quem cuida disso é ela, por
            // causa do player.
            if !barraRecolhida, !lendoConversa, chegada == .completa {
                Esmaecer(queda: medidas.bump + 44, altura: medidas.altura)
            }
        }
    }

    private var barra: some View {
        BarraDeAbasIOS(
            navegador: navegador, gravador: store.gravador, medidas: medidas,
            mostraBola: bolaNaBarra, espacoDaBola: espacoDaBola, idDaBola: Self.idDaBola,
            aoTocarGravar: abrirGravacao
        )
        // Fora da tela até a bola cair; ao recebê-la, cede um pouco.
        .offset(y: chegada == .esperando ? medidas.alturaTotal + 60 : tranco)
        .padding(.bottom, medidas.flutuante ? OmuIOSTema.Espaco.curto : 0)
        .onGeometryChange(for: TelaDeAberturaIOS.Alvo.self) { [medidas] geo in
            let quadro = geo.frame(in: .global)
            return TelaDeAberturaIOS.Alvo(
                centro: CGPoint(x: quadro.midX, y: quadro.minY + medidas.folga + medidas.bola / 2),
                diametro: medidas.bola
            )
        } action: { alvo = $0 }
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }

    // MARK: - Abertura

    private var abertura: some View {
        TelaDeAberturaIOS(
            abertura: store.abertura,
            alvo: alvo,
            aoComecarAQueda: {
                withAnimation(.spring(response: 0.46, dampingFraction: 0.86)) { chegada = .caindo }
            },
            aoPousar: {
                UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                withAnimation(.timingCurve(0.2, 0.6, 0.3, 1, duration: 0.62)) { chegada = .pousada } completion: {
                    chegada = .completa
                }
                withAnimation(.easeOut(duration: 0.08)) { tranco = 7 } completion: {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.5)) { tranco = 0 }
                }
            },
            aoTerminar: { bolaNaBarra = true },
            // É o botão de gravar antes de chegar à barra: quem tem pressa
            // toca, e a gravação começa já, com a tela dela, sem esperar o
            // banco nem a animação.
            gravando: store.gravador.estado != .parado,
            aoTocarNaBola: {
                // Sem a biblioteca não há onde guardar uma gravação nova, mas
                // a que já corre precisa de um caminho de volta.
                if case .falhou = store.abertura, store.gravador.estado == .parado { return }
                UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                abrirGravacao()
            },
            aoTentarDeNovo: { Task { await store.abrir() } }
        )
    }

    // MARK: - Ações

    /// Parado: abre a tela e já começa a gravar, porque quem toca em gravar
    /// quer gravar. Gravando: só reabre a tela, para nunca parar por acidente.
    private func abrirGravacao() {
        // O que estiver tocando entraria na gravação.
        store.calar()
        store.gravador.comecar()
        navegador.gravacaoAberta = true
    }

    /// Áudio aberto no Ōmu a partir de outro app (Arquivos, WhatsApp…).
    private func receber(_ url: URL) {
        guard url.isFileURL else { return }
        Task {
            _ = await store.esperarAbertura()
            await store.biblioteca.importar([url])
        }
    }
}
