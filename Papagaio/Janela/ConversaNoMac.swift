import AppKit
import PapagaioCore
import SwiftUI

/// A conversa aberta ao lado da lista. O modelo e as seções são os do iPhone; aqui moram o alto da janela, as
/// tarefas e as mídias.
struct ConversaNoMac: View {
    let loja: LojaDoMac
    let pastas: PastasDoMac
    let acoes: AcoesNaLista
    let responsaveis: [ResponsavelDaTarefa]
    let aoNotificarTarefa: (String, String) -> Void

    @State private var modelo: ModeloDoDetalhe

    init(
        loja: LojaDoMac, pastas: PastasDoMac, acoes: AcoesNaLista, id: ArquivoID, foco: FocoNaConversa?,
        responsaveis: [ResponsavelDaTarefa], aoNotificarTarefa: @escaping (String, String) -> Void
    ) {
        self.loja = loja
        self.pastas = pastas
        self.acoes = acoes
        self.responsaveis = responsaveis
        self.aoNotificarTarefa = aoNotificarTarefa
        _modelo = State(initialValue: ModeloDoDetalhe(loja: loja, conversa: id, foco: foco))
    }

    /// Muda quando a conversa muda no banco ou quando o áudio dela chega do iCloud.
    private var versao: [Int] {
        [loja.biblioteca.revisao(de: modelo.id.rawValue), loja.biblioteca.versaoDoAudio[modelo.id, default: 0]]
    }

    @State private var alturaFlutuante: CGFloat = 0
    @State private var editandoTitulo = false
    @State private var monitorDeEspaco = MonitorDeEspaco()

    var body: some View {
        Group {
            switch modelo.carga {
            case let .sumiu(naLixeira): sumiu(naLixeira: naLixeira)
            case .falhou: falhou
            case .carregando, .pronta: conteudo
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(OmuTema.fundo.ignoresSafeArea())
        .environment(\.agirNaConversa) { acoes.agir($0, em: $1) }
        .task(id: versao) { await modelo.carregar() }
        .onAppear {
            modelo.entrar()
            monitorDeEspaco.instalar { evento in tratarTeclaEspaco(evento) }
        }
        .onDisappear {
            monitorDeEspaco.remover()
            modelo.sair()
        }
    }

    private var conteudo: some View {
        ScrollViewReader { rolagem in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                    CabecalhoNoMac(modelo: modelo, pastas: pastas, acoes: acoes, editando: $editandoTitulo)
                    Section {
                        secao
                    } header: {
                        BarraDeSecoes(modelo: modelo, seletorNaBarraDeCima: false)
                    }
                    .id(RolagemDaConversa.topoDaSecao)
                }
                .scrollTargetLayout()
            }
            .contentMargins(.bottom, alturaFlutuante + OmuTema.Espaco.largo, for: .scrollContent)
            .onScrollPhaseChange { _, nova in if nova == .interacting { modelo.pessoaRolou() } }
            .onScrollTargetVisibilityChange(idType: UUID.self, threshold: 0.1) { modelo.falasNaTela($0) }
            .onScrollGeometryChange(for: Bool.self) { $0.contentOffset.y + $0.contentInsets.top > 44 } action: { _, passou in
                modelo.longeDoAlto = passou
            }
            .background { RolagemDaConversa(modelo: modelo, rolagem: rolagem) }
        }
        .overlay(alignment: .bottom) {
            FlutuantesDaConversa(modelo: modelo)
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { alturaFlutuante = $0 }
                .padding(.bottom, OmuTema.Espaco.curto)
                .background(alignment: .bottom) {
                    let meio = alturaFlutuante / 2
                    Esmaecer(queda: meio, altura: meio + OmuTema.Espaco.curto)
                }
        }
        .background { atalhos }
    }

    private func sumiu(naLixeira: Bool) -> some View {
        EstadoVazio(
            titulo: "Esta conversa foi apagada".localized,
            mensagem: (naLixeira
                ? "Ela foi para Apagadas. Ainda dá para trazer de volta."
                : "Ela não está mais neste Mac nem no seu iCloud.").localized,
            simbolo: "trash"
        ) {
            if naLixeira {
                Button("Trazer de volta".localized) {
                    Task {
                        if let apagada = loja.biblioteca.arquivosNaLixeira.first(where: { $0.id == modelo.id }) {
                            await loja.biblioteca.restaurarDaLixeira(apagada)
                        }
                        await modelo.carregar()
                    }
                }
                .buttonStyle(.omuPrincipal)
            }
        }
    }

    private var falhou: some View {
        EstadoVazio(
            titulo: "Não deu para abrir a conversa".localized,
            mensagem: "O áudio e a transcrição continuam guardados. Tente de novo.".localized,
            simbolo: "exclamationmark.triangle"
        ) {
            Button("Tentar de novo".localized) { Task { await modelo.carregar() } }.buttonStyle(.omuPrincipal)
        }
    }

    @ViewBuilder
    private var secao: some View {
        switch modelo.secao {
        case .resumo: SecaoDoResumo(modelo: modelo)
        case .transcricao: SecaoDaTranscricao(modelo: modelo)
        case .notas: SecaoDasNotas(modelo: modelo) { DitadoNasNotas(modelo: modelo, loja: loja) }
        case .tarefas: TarefasNaConversa(modelo: modelo, loja: loja, responsaveis: responsaveis, aoNotificar: aoNotificarTarefa)
        case .midias: MidiasNaConversa(modelo: modelo, loja: loja)
        }
    }

    /// Botões invisíveis: existem para o sistema levar as teclas até aqui.
    private var atalhos: some View {
        Group {
            Button("") { modelo.escuta.andar(-10) }.keyboardShortcut(.leftArrow, modifiers: [.command, .option])
            Button("") { modelo.escuta.andar(10) }.keyboardShortcut(.rightArrow, modifiers: [.command, .option])
            Button("") {
                if !modelo.secao.temBusca { modelo.secao = .transcricao }
                withAnimation(OmuTema.Movimento.padrao) { modelo.abrirBusca() }
            }
            .keyboardShortcut("f")
            if Self.escFechaBusca(
                buscaAberta: modelo.busca.aberta,
                editandoTitulo: editandoTitulo,
                emCorrecao: modelo.emCorrecao != nil,
                editandoNota: modelo.notas.emEdicao != nil
            ) {
                Button("") { withAnimation(OmuTema.Movimento.padrao) { modelo.fecharBusca() } }.keyboardShortcut(.cancelAction)
            }
            ForEach(Array(SecaoDaConversa.todas.enumerated()), id: \.offset) { indice, secao in
                Button("") { modelo.secao = secao }.keyboardShortcut(KeyEquivalent(Character("\(indice + 1)")))
            }
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    private func tratarTeclaEspaco(_ evento: NSEvent) -> Bool {
        guard evento.keyCode == 49,
              !evento.isARepeat,
              evento.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty,
              let janela = evento.window ?? NSApp.keyWindow,
              !(janela is NSPanel),
              janela.attachedSheet == nil,
              !janela.isSheet,
              Self.espacoToca(comFocoEm: janela.firstResponder),
              modelo.escuta.audio == .pronto
        else { return false }
        modelo.alternarPlayer()
        return true
    }

    static func escFechaBusca(
        buscaAberta: Bool, editandoTitulo: Bool, emCorrecao: Bool, editandoNota: Bool
    ) -> Bool {
        buscaAberta && !editandoTitulo && !emCorrecao && !editandoNota
    }

    /// Escrevendo ou acionando um controle, o espaço pertence ao controle focado.
    static func espacoToca(comFocoEm foco: NSResponder?) -> Bool {
        guard let foco else { return true }
        if foco is NSText { return false }
        if foco is NSTableView { return true }
        if foco is NSControl { return false }
        return true
    }
}

@MainActor
private final class MonitorDeEspaco {
    private var monitor: Any?

    func instalar(aoPressionar: @escaping @MainActor (NSEvent) -> Bool) {
        remover()
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { evento in
            let consumiu = MainActor.assumeIsolated { aoPressionar(evento) }
            return consumiu ? nil : evento
        }
    }

    func remover() {
        if let monitor {
            NSEvent.removeMonitor(monitor)
            self.monitor = nil
        }
    }

    isolated deinit {
        remover()
    }
}

/// Título, quando foi, a pasta e as ações da conversa.
private struct CabecalhoNoMac: View {
    let modelo: ModeloDoDetalhe
    let pastas: PastasDoMac
    let acoes: AcoesNaLista
    @Binding var editando: Bool

    @Environment(\.altoDaJanela) private var alto
    @State private var titulo = ""
    @FocusState private var noTitulo: Bool

    private var arquivo: Arquivo? { acoes.loja.biblioteca.arquivo(id: modelo.id.rawValue) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: OmuTema.Espaco.largo) {
                campoDoTitulo
                Spacer(minLength: 0)
                botoes
            }
            HStack(spacing: OmuTema.Espaco.medio) {
                if let quando { Text(quando) }
                menuDaPasta
                participantes
            }
            .font(OmuTema.Tipo.apoio)
            .foregroundStyle(OmuTema.textoSecundario)
            .lineLimit(1)
            if !descricao.isEmpty {
                Text(descricao)
                    .font(OmuTema.Tipo.apoio)
                    .foregroundStyle(OmuTema.textoSecundario)
                    .lineLimit(3)
                    .textSelection(.enabled)
                    .help(descricao)
            }
        }
        .padding(.horizontal, OmuTema.Espaco.pagina)
        .padding(.top, alto)
        .padding(.bottom, OmuTema.Espaco.medio)
        .larguraDeLeitura()
    }

    @ViewBuilder
    private var campoDoTitulo: some View {
        if editando {
            TextField("Título".localized, text: $titulo, axis: .vertical)
                .textFieldStyle(.plain)
                .font(OmuTema.Tipo.titulo)
                .focused($noTitulo)
                .onSubmit(guardarTitulo)
                .onExitCommand { editando = false }
                .onChange(of: noTitulo) { _, dentro in if !dentro { guardarTitulo() } }
                .onAppear { noTitulo = true }
                .onDisappear(perform: guardarTitulo)
        } else {
            Text(modelo.titulo)
                .font(OmuTema.Tipo.titulo)
                .foregroundStyle(OmuTema.texto)
                .fixedSize(horizontal: false, vertical: true)
                .contentShape(.rect)
                .onTapGesture {
                    titulo = modelo.titulo
                    editando = true
                }
                .help("Clique para renomear".localized)
                .accessibilityAddTraits(.isHeader)
                .accessibilityAction(named: Text("Renomear".localized)) {
                    titulo = modelo.titulo
                    editando = true
                }
        }
    }

    private func guardarTitulo() {
        guard editando else { return }
        editando = false
        let limpo = titulo.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !limpo.isEmpty, limpo != modelo.titulo, let arquivo else { return }
        Task { await acoes.loja.biblioteca.renomear(arquivo, para: limpo) }
    }

    private var quando: String? {
        guard let cartao = modelo.cartao else { return nil }
        let dia = FormatadorDeTempo.dataComHora(cartao.criadoEm)
        return cartao.duracao > 0 ? "\(dia) · \(FormatadorDeTempo.duracao(cartao.duracao))" : dia
    }

    private var menuDaPasta: some View {
        let atual = pastas.pasta(de: modelo.id)
        return Menu {
            ForEach(pastas.nomes, id: \.self) { nome in
                Button(nome) { pastas.mover([modelo.id], para: nome) }.disabled(nome == atual)
            }
            if !pastas.nomes.isEmpty { Divider() }
            Button("Nova pasta…".localized) { acoes.aoCriarPasta([modelo.id]) }
            if atual != nil { Button("Tirar da pasta".localized) { pastas.mover([modelo.id], para: nil) } }
        } label: {
            Label(atual ?? "Pasta".localized, systemImage: "folder")
                .foregroundStyle(atual == nil ? OmuTema.textoSecundario : OmuTema.destaqueEscuro)
        }
        .menuStyle(.button)
        .buttonStyle(.plain)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Mover para outra pasta".localized)
    }

    private var ficha: MetadadosVisuaisDoArquivo { pastas.ficha(de: modelo.id) }
    private var descricao: String { ficha.descricao }

    @ViewBuilder
    private var participantes: some View {
        let nomes = nomesDePessoas(ficha.entrevistado) + nomesDePessoas(ficha.entrevistadores)
        if !nomes.isEmpty, let arquivo {
            Button { acoes.aoAbrirFicha(arquivo) } label: {
                Label(nomes.formatted(.list(type: .and).locale(FormatadorDeTempo.locale)), systemImage: "person.2")
            }
            .buttonStyle(.plain)
            .help("Ver a ficha da conversa".localized)
        }
    }

    private var botoes: some View {
        HStack(spacing: 2) {
            if let arquivo {
                let favorita = pastas.favorita(modelo.id)
                botao(favorita ? "star.fill" : "star", favorita ? "Tirar das favoritas".localized : "Marcar como favorita".localized) {
                    pastas.favoritar([modelo.id], !favorita)
                }
                botao("person.text.rectangle", "Ficha da conversa".localized) { acoes.aoAbrirFicha(arquivo) }
                botao("square.and.arrow.up", "Compartilhar".localized) {
                    let completa = modelo.conversaComNotas
                    acoes.compartilhar(completa ?? arquivo, jaCompleto: completa != nil)
                }
                Menu {
                    Button(
                        modelo.leitura.lendo ? "Parar de ler".localized : "Ler em voz alta".localized,
                        systemImage: modelo.leitura.lendo ? "stop.fill" : "speaker.wave.2", action: modelo.alternarLeitura
                    )
                    .disabled(modelo.transcricao.falas.isEmpty)
                    Toggle("Destacar palavras duvidosas".localized, systemImage: "character.magnify", isOn: Binding {
                        modelo.destacaDuvidas
                    } set: { modelo.destacaDuvidas = $0; if $0 { modelo.secao = .transcricao } })
                    .disabled(modelo.transcricao.falas.isEmpty)
                    Button("Copiar a conversa inteira".localized, systemImage: "doc.on.doc") {
                        guard let conversa = modelo.conversaComNotas else { return }
                        Plataforma.copiar(DossieDaConversa.gerar(arquivo: conversa))
                        acoes.loja.avisar("Conversa copiada".localized, simbolo: "doc.on.doc.fill", desfazer: nil)
                    }
                    Divider()
                    acoes.menu(para: [modelo.id], completa: modelo.conversaComNotas)
                } label: {
                    simbolo("ellipsis")
                }
                .menuStyle(.button)
                .buttonStyle(.plain)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Mais ações".localized)
            }
        }
        .padding(.horizontal, 4)
        .glassEffect(.regular, in: Capsule())
    }

    private func botao(_ nome: String, _ ajuda: String, acao: @escaping () -> Void) -> some View {
        Button(action: acao) { simbolo(nome) }
            .buttonStyle(.plain)
            .help(ajuda)
            .accessibilityLabel(ajuda)
    }

    private func simbolo(_ nome: String) -> some View {
        Image(systemName: nome)
            .font(.system(size: 14, weight: .medium))
            .foregroundStyle(OmuTema.destaqueEscuro)
            .frame(width: 32, height: 32)
            .contentShape(.rect)
    }
}
