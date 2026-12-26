import AppKit
import PapagaioCore
import SwiftUI
import UniformTypeIdentifiers

/// A janela do app: monta as telas em cima do `AmbienteDoMac` e cuida do que é da conta: perfil, equipes e em
/// que espaço a pessoa está.
struct ContentView: View {
    let ambiente: AmbienteDoMac
    private let politicaDeInicializacaoExterna: PoliticaDeInicializacaoExterna

    init(
        ambiente: AmbienteDoMac,
        politicaDeInicializacaoExterna: PoliticaDeInicializacaoExterna = .init()
    ) {
        self.ambiente = ambiente
        self.politicaDeInicializacaoExterna = politicaDeInicializacaoExterna
        // Fechada com ⌘W e aberta de novo, a janela só pula a abertura se ela terminou de verdade.
        #if DEBUG
        _comAbertura = State(initialValue: !ambiente.aberturaConcluida && !(Demonstracao.ativa && Demonstracao.semAbertura))
        #else
        _comAbertura = State(initialValue: !ambiente.aberturaConcluida)
        #endif
    }

    private var modelo: GravadorViewModel { ambiente.gravador }
    private var biblioteca: Biblioteca? { ambiente.biblioteca }
    private var navegacao: NavegacaoDoMac { ambiente.navegacao }
    private var notificacoes: NotificacoesViewModel { ambiente.notificacoes }
    private var avisos: Avisos { ambiente.avisos }

    @State private var tarefaDeSelecaoDeEspaco: Task<Void, Never>?
#if OMU_PERF
    @State private var perfil = PerfilViewModel(semPersistenciaDeConta: PerfProbe.ativada)
#else
    @State private var perfil = PerfilViewModel()
#endif
#if DEBUG
    @State private var equipes = Demonstracao.ativa ? Demonstracao.equipes : EquipesDoUsuario.carregar()
#else
    @State private var equipes = EquipesDoUsuario.carregar()
#endif
    @State private var mostrandoImportador = false
    @State private var renomeando: ArquivoID?
    @State private var nomeNovo = ""
    /// As conversas que vão para a pasta que a pessoa está criando.
    @State private var pastaPara: Set<ArquivoID>?
    @State private var exportacao = ExportacaoDaConversa()
    @State private var abertura = EstadoDaAbertura.abrindo
    /// A tela da abertura por cima da janela, e o véu que ela abre ao pousar.
    @State private var comAbertura: Bool
    @State private var veuAberto = false
    /// Adie a criação do CKContainer até a primeira ação de equipe para preservar o host de testes sem
    /// assinatura.
    private var servicoDeEquipesCloudKit: ServicoDeEquipesCloudKit {
        ServicoDeEquipesCloudKit()
    }

    @AppStorage("exibirFichaAutomaticamente") private var exibirFichaAutomaticamente = true
    @AppStorage("contextoDaConta") private var contextoDaContaRaw = ContextoDaConta.perfil.rawValue
    @AppStorage("equipeAtiva") private var equipeAtivaID = ""
    @Environment(\.openSettings) private var abrirAjustes
    @Environment(\.openWindow) private var openWindow
    @AppStorage("aparenciaDoApp") private var aparenciaRaw = AparenciaDoApp.sistema.rawValue

#if OMU_PERF
    private var telaDaSonda: String {
        switch navegacao.lugar {
        case .conversas, .favoritas, .pasta: navegacao.aberta == nil ? "biblioteca" : "detalhe"
        case .tarefas: "tarefas"
        case .midias: "midias"
        case .apagadas: "lixeira"
        case .perfil: "perfil"
        case .equipe: "equipe"
        }
    }
#endif

    private var aparencia: AparenciaDoApp { AparenciaDoApp(rawValue: aparenciaRaw) ?? .sistema }

    private var contextoDaConta: ContextoDaConta {
        get { ContextoDaConta(rawValue: contextoDaContaRaw) ?? .perfil }
        nonmutating set { contextoDaContaRaw = newValue.rawValue }
    }

    /// `nil` enquanto a pessoa não tiver criado nenhuma equipe.
    private var equipeAtiva: EquipeDisponivel? {
        equipes.first { $0.id == equipeAtivaID } ?? equipes.first
    }

    private var responsaveisDaEquipeAtiva: [ResponsavelDaTarefa] {
        guard let equipeAtiva else { return [] }
        return MembrosDasEquipes.carregar(equipeID: equipeAtiva.id).map {
            ResponsavelDaTarefa(nome: $0.nome, email: $0.email)
        }
    }

    var body: some View {
        comFolhas(ouvindo(raiz))
    }

    /// A janela com a abertura por cima, as teclas e a aparência escolhida.
    private var raiz: some View {
        ZStack {
            janela
            if comAbertura { telaDaAbertura }
        }
#if OMU_PERF
        .overlay(alignment: .topLeading) {
            MarcadorDoPrimeiroFrame(tela: telaDaSonda)
                .frame(width: 1, height: 1)
                .opacity(0.01)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
#endif
        .frame(minWidth: MedidasDaJanela.largura, minHeight: MedidasDaJanela.altura)
        .background { atalhos }
        // `nil` em "Sistema": sem esquema preferido a janela herda a aparência do Mac. Nos outros dois casos
        // isto fixa a aparência da janela, e as cores dinâmicas do tema resolvem em cima dela.
        .preferredColorScheme(aparencia.esquemaPreferido)
        .onChange(of: aparenciaRaw) { SincroniaDeAparencia.aplicar(aparencia) }
        // No relançamento, `preferredColorScheme` aplica, mas `window.appearance` ainda é nil sem isto.
        .onAppear {
            SincroniaDeAparencia.aplicar(aparencia)
            #if DEBUG
            if !Demonstracao.ativa { equipes = EquipesDoUsuario.carregar() }
            #else
            equipes = EquipesDoUsuario.carregar()
            #endif
            ambiente.aoReabrirJanelaPrincipal = { openWindow(id: "principal") }
            ambiente.aoAceitarEquipeCloudKit = { equipe in
                equipes = EquipesDoUsuario.carregar()
                usarEquipe(equipe)
            }
        }
        .onDisappear {
            ambiente.aoAceitarEquipeCloudKit = nil
        }
    }

    /// O que chega de fora da janela: o navegador, o gravador e os avisos do banco.
    private func ouvindo(_ janela: some View) -> some View {
        janela
        .task {
            #if DEBUG
            if Demonstracao.ativa, Demonstracao.semAbertura { navegacao.bolaNoLugar = true }
            #endif
            await abrir()
            await politicaDeInicializacaoExterna.executar {
                notificacoes.preparar()
                perfil.iniciar()
                await conectarGoogleCalendarSeAutorizado()
            }
#if OMU_PERF
            if PerfProbe.ativada { iniciarCenarioDaSonda() }
#endif
        }
        // Retorno do navegador quando a autorização do Granola roda no navegador padrão do sistema.
        .onOpenURL { url in
            _ = GerenciadorDeCallbackDeAutorizacao.compartilhado.entregar(url)
        }
        .onChange(of: biblioteca?.arquivos.map(\.id), initial: true) {
            ambiente.loja?.atualizarTarefasAbertas()
            reconciliarSelecao()
        }
        .onChange(of: biblioteca?.arquivosNaLixeira.count, initial: true) { ambiente.loja?.atualizarApagadas() }
        .onReceive(NotificationCenter.default.publisher(for: PrazoDaLixeira.mudou).receive(on: RunLoop.main)) { _ in
            ambiente.loja?.atualizarApagadas()
        }
        .onChange(of: biblioteca?.espacoDaListaCarregada) {
            ambiente.loja?.atualizarApagadas()
            reconciliarSelecao()
        }
        .onReceive(NotificationCenter.default.publisher(for: TarefasDaConversa.mudaram).receive(on: RunLoop.main)) {
            guard let id = $0.object as? ArquivoID, biblioteca?.arquivo(id: id.rawValue) != nil else { return }
            ambiente.loja?.atualizarTarefasAbertas()
        }
        .onChange(of: biblioteca?.arquivosComFichaPendente) { _, pendentes in abrirFichaPendente(pendentes) }
        .onChange(of: modelo.avisos) { _, novos in
            guard !novos.isEmpty else { return }
            avisos.mostrar(novos.joined(separator: " "), simbolo: "waveform")
            // Dito uma vez: a próxima importação pode trazer a mesma frase.
            modelo.esquecerAvisos()
        }
        .onChange(of: modelo.estado) { _, novo in if case let .falhou(motivo) = novo { avisos.erro(motivo) } }
    }

    private func comFolhas(_ janela: some View) -> some View {
        janela
        .fileImporter(
            isPresented: $mostrandoImportador,
            // Sai da mesma lista do arraste: antes o painel aceitava menos formatos que o drop, e o mesmo
            // arquivo entrava por um caminho e era recusado pelo outro.
            allowedContentTypes: Self.tiposDeAudio
        ) { resultado in
            guard case let .success(url) = resultado,
                  url.startAccessingSecurityScopedResource()
            else { return }
            Task {
                defer { url.stopAccessingSecurityScopedResource() }
                await modelo.importar(url)
            }
        }
        .sheet(item: Binding { ambiente.ficha } set: { ambiente.ficha = $0 }) { ficha in
            EditorDaFicha(ficha: ficha) { ambiente.guardar(ficha) }
        }
        .alert("Renomear conversa".localized, isPresented: Binding { renomeando != nil } set: { if !$0 { renomeando = nil } }) {
            TextField("Nome da conversa".localized, text: $nomeNovo)
            Button("Salvar".localized) { renomear() }
            Button("Cancelar".localized, role: .cancel) { renomeando = nil }
        }
        .alert("Criar pasta".localized, isPresented: Binding { pastaPara != nil } set: { if !$0 { pastaPara = nil } }) {
            TextField("Nome da pasta".localized, text: $nomeNovo)
            Button("Criar".localized) {
                if let ids = pastaPara, ambiente.pastas?.criar(nomeNovo) == true {
                    ambiente.pastas?.mover(Array(ids), para: nomeNovo.trimmingCharacters(in: .whitespacesAndNewlines))
                }
                pastaPara = nil
            }
            Button("Cancelar".localized, role: .cancel) { pastaPara = nil }
        }
        .alert("Não foi possível entrar".localized, isPresented: Binding(
            get: { perfil.erro != nil },
            set: { if !$0 { perfil.dispensarErro() } }
        )) {
            Button("OK".localized, role: .cancel) { perfil.dispensarErro() }
        } message: {
            Text(perfil.erro ?? "")
        }
    }

    private var podeGravar: Bool {
        modelo.gravando || !(modelo.iniciando || modelo.finalizando || modelo.importando)
    }

    private var bloqueadoParaTrocarEspaco: Bool {
        modelo.gravando || modelo.finalizando || modelo.iniciando
    }

    /// Botões invisíveis: existem só para o sistema levar as teclas às ações.
    private var atalhos: some View {
        Group {
            Button("") { gravarOuVoltar() }
                .keyboardShortcut("r")
                .disabled(comAbertura || biblioteca == nil || !podeGravar)
            Button("") { mostrandoImportador = true }
                .keyboardShortcut("o")
                .disabled(comAbertura || biblioteca == nil || !podeGravar)
            Button("") { navegacao.irParaBusca() }.keyboardShortcut("f", modifiers: [.command, .option])
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }

    @ViewBuilder
    private var janela: some View {
        if let loja = ambiente.loja, let pastas = ambiente.pastas {
            JanelaPrincipal(
                loja: loja, navegacao: navegacao, pastas: pastas, acoes: acoes(loja, pastas),
                quantidades: quantidades(loja, pastas), reunioes: reunioesPendentes, modelos: ambiente.modelos,
                responsaveis: responsaveisDaEquipeAtiva,
                podeGravar: podeGravar,
                aoGravar: gravarOuVoltar, aoImportar: { mostrandoImportador = true }, aoSoltarArquivos: importarArrastados,
                aoNotificarTarefa: { notificacoes.registrar(titulo: $0, mensagem: $1, tipo: .aviso) },
                conta: { conta }, pagina: { pagina($0, loja) }, gravacao: { gravacao }
            )
        } else {
            OmuTema.fundo.ignoresSafeArea()
        }
    }

    private func reconciliarSelecao() {
        guard let biblioteca, let espaco = biblioteca.espacoDaListaCarregada else { return }
        navegacao.reconciliarSelecao(com: biblioteca.arquivos, no: espaco)
    }

    private func quantidades(_ loja: LojaDoMac, _ pastas: PastasDoMac) -> BarraLateral<SeletorDeConta>.Quantidades {
        .init(
            conversas: loja.biblioteca.arquivos.count,
            favoritas: pastas.quantidadeDeFavoritas,
            tarefas: loja.tarefasAbertas,
            apagadas: loja.apagadas
        )
    }

    private func acoes(_ loja: LojaDoMac, _ pastas: PastasDoMac) -> AcoesNaLista {
        AcoesNaLista(
            loja: loja, pastas: pastas, exportacao: exportacao,
            aoRenomear: { id in
                nomeNovo = loja.cartao(id)?.titulo ?? ""
                renomeando = id
            },
            aoAbrirFicha: { ambiente.abrirFicha(de: $0) },
            aoCriarPasta: { nomeNovo = ""; pastaPara = $0 },
            aoAbrirAjustes: { abrirAjustes() }
        )
    }

    private var conta: SeletorDeConta {
        SeletorDeConta(
            perfil: perfil, contexto: contextoDaConta, equipeAtiva: equipeAtiva, equipes: equipes, notificacoes: notificacoes,
            gravando: modelo.gravando, processando: biblioteca?.processando ?? false,
            trocaDeEspacoBloqueada: bloqueadoParaTrocarEspaco,
            aoUsarPerfil: selecionarPerfilPessoal, aoUsarEquipe: usarEquipe,
            aoGerenciarPerfil: abrirPerfil, aoGerenciarEquipe: abrirEquipe, aoSair: sairDoPerfil
        )
    }

    private var gravacao: some View {
        GravacaoNoMac(
            gravador: modelo,
            aoPausar: modelo.pausar, aoContinuar: modelo.continuar, aoConcluir: ambiente.concluirGravacao,
            aoDescartar: modelo.cancelarComConfirmacao,
            aoOcultar: { withAnimation(OmuTema.Movimento.padrao) { navegacao.ocultarGravacao() } }
        )
    }

    @ViewBuilder
    private func pagina(_ lugar: NavegacaoDoMac.Lugar, _ loja: LojaDoMac) -> some View {
        switch lugar {
        case .conversas, .favoritas, .pasta:
            EmptyView()
        case .tarefas:
            QuadroDeTarefas(loja: loja, responsaveis: responsaveisDaEquipeAtiva) { navegacao.abrir($0) }
        case .midias:
            PaginaDeMidias(loja: loja) { navegacao.abrir($0) }
        case .apagadas:
            ApagadasNoMac(biblioteca: loja.biblioteca, googleCalendar: ambiente.googleCalendar) { ambiente.pastas?.reler() }
        case .perfil:
            PaginaDoPerfil(
                perfil: perfil, equipeAtiva: contextoDaConta == .equipe ? equipeAtiva : nil, equipes: equipes, avisos: avisos,
                trocaDeEspacoBloqueada: bloqueadoParaTrocarEspaco,
                aoUsarEquipe: usarEquipe,
                aoGerenciarEquipe: { usarEquipe($0); abrirEquipe() },
                aoCriarEquipe: adicionarEquipe, aoEntrarComCodigo: entrarNaEquipeComCodigo,
                aoSair: sairDoPerfil, aoExcluirConta: excluirConta
            )
        case .equipe:
            if let equipeAtiva {
                PaginaDaEquipe(
                    equipe: equipeAtiva, equipes: equipes, nomeDoPerfil: perfil.nome,
                    sincronizacao: loja.biblioteca.estadoDaSincronizacaoCloudKit, acoes: acoesDaEquipe, avisos: avisos,
                    trocaDeEspacoBloqueada: bloqueadoParaTrocarEspaco,
                    aoTrocar: usarEquipe, aoAtualizar: atualizarEquipe,
                    aoSincronizar: { Task { await biblioteca?.sincronizarEquipeAgora() } }
                )
            } else {
                EstadoVazio(
                    titulo: "Nenhuma equipe ainda".localized,
                    mensagem: "Crie uma, ou entre com um código, em Perfil e equipes.".localized, simbolo: "person.3"
                ) {
                    Button("Perfil e equipes".localized, action: abrirPerfil).buttonStyle(.omuSecundario)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var acoesDaEquipe: AcoesDaEquipe {
#if DEBUG
        if Demonstracao.ativa { return Demonstracao.acoesDaEquipe }
#endif
        return AcoesDaEquipe(servico: { servicoDeEquipesCloudKit }, nomeDoPerfil: perfil.nome, excluir: excluirEquipe)
    }

    // MARK: - Abertura

    @ViewBuilder
    private var telaDaAbertura: some View {
        VeuDaAbertura(centro: navegacao.lugarDaBola?.centro ?? .zero, aberto: veuAberto)
            // Só o véu: a mesma animação na bola a faria deslizar depois de pousar.
            .animation(.easeOut(duration: 0.55), value: veuAberto)
        TelaDeAbertura(
            abertura: abertura, alvo: navegacao.lugarDaBola, aoComecarAQueda: {},
            aoPousar: { veuAberto = true },
            aoTerminar: {
                navegacao.bolaNoLugar = true
                Task {
                    try? await Task.sleep(for: .milliseconds(450))
                    comAbertura = false
                }
            },
            aoTocarNaBola: {}, aoTentarDeNovo: { Task { await abrir() } }
        )
    }

    private func abrir() async {
        guard !ambiente.aberturaConcluida else { return }
        if biblioteca == nil {
            abertura = .abrindo
            do {
                try await ambiente.abrir(politicaDeInicializacaoExterna)
            } catch {
                abertura = .falhou(error.localizedDescription)
                return
            }
        }
        guard !Task.isCancelled else { return }
        abertura = .pronta
        atualizarEspacoDaBiblioteca()
        await ambiente.concluirAbertura(politicaDeInicializacaoExterna)
        guard !Task.isCancelled else { return }
        #if DEBUG
        if Demonstracao.ativa { await aplicarDemonstracao() }
        #endif
        // Consulta o banco público depois de carregar a biblioteca, para a rede lenta não atrasar a primeira tela.
        if politicaDeInicializacaoExterna.permiteServicosExternos { Task { await reconciliarEquipesExcluidas() } }
        ambiente.marcarAberturaConcluida()
#if OMU_PERF
        if PerfProbe.ativada {
            await tarefaDeSelecaoDeEspaco?.value
            PerfProbe.shared.registrarBibliotecaPronta()
        }
#endif
    }

    #if DEBUG
    private func irParaATelaPedida() {
        guard let tela = Demonstracao.tela else { return }
        switch tela {
        case .conversas: navegacao.lugar = .conversas
        case .favoritas: navegacao.lugar = .favoritas
        case .tarefas: navegacao.lugar = .tarefas
        case .midias: navegacao.lugar = .midias
        case .apagadas: navegacao.lugar = .apagadas
        case .perfil: navegacao.lugar = .perfil
        case .equipe:
            equipeAtivaID = "demo-produto"
            navegacao.lugar = .equipe
        case .equipeMembro:
            equipeAtivaID = "demo-pesquisa"
            navegacao.lugar = .equipe
        case .pastaVazia:
            navegacao.lugar = .pasta("Arquivo")
        }
    }

    private func aplicarDemonstracao() async {
        perfil.limparParaDemonstracao()
        contextoDaConta = .perfil
        irParaATelaPedida()
        if let loja = ambiente.loja, (Demonstracao.conversa != nil || Demonstracao.secao != nil),
           let id = Demonstracao.escolherConversa(em: loja.cartoes) {
            let foco = Demonstracao.secao.map { FocoNaConversa(secao: $0) }
            navegacao.abrir(id, foco: foco)
        }
        if let termo = Demonstracao.busca {
            navegacao.busca.texto = termo
        }
        guard let abertura = Demonstracao.abrir else { return }
        switch abertura {
        case .ficha:
            let id = navegacao.aberta ?? ambiente.loja?.cartoes.first?.id
            if let id, let conversa = biblioteca?.arquivo(id: id.rawValue) {
                ambiente.abrirFicha(de: conversa)
            }
        case .tarefa:
            navegacao.lugar = .tarefas
        case .avisos:
            break
        case .ajustes:
            abrirAjustes()
        case .gravacao:
            await ambiente.alternarGravacao()
            irParaATelaPedida()
            if Demonstracao.gravacaoPausada {
                try? await Task.sleep(for: .milliseconds(1_800))
                await modelo.pausar()
            }
        case .painel:
            await ambiente.alternarGravacao()
            if Demonstracao.gravacaoPausada {
                try? await Task.sleep(for: .milliseconds(1_800))
                await modelo.pausar()
            }
            NotificationCenter.default.post(name: .mostrarPainelDemonstracao, object: nil)
        }
    }
    #endif

#if OMU_PERF
    private func iniciarCenarioDaSonda() {
        PerfProbe.shared.iniciarCenario(
            importar: { url in await modelo.importar(url) },
            navegar: { tela in
                switch tela {
                case "biblioteca": navegacao.lugar = .conversas
                case "tarefas": navegacao.lugar = .tarefas
                case "midias": navegacao.lugar = .midias
                default: break
                }
            },
            buscar: { texto in
                PerfProbe.shared.registrarBuscaSolicitada(texto)
                navegacao.busca.texto = texto
            },
            abrirDetalhe: { id in navegacao.abrir(ArquivoID(rawValue: id)) }
        )
    }
#endif

    private func abrirFichaPendente(_ pendentes: Set<ArquivoID>?) {
        guard exibirFichaAutomaticamente, ambiente.ficha == nil,
              let conversa = pendentes?.first.flatMap({ biblioteca?.arquivo(id: $0.rawValue) })
        else { return }
        ambiente.abrirFicha(de: conversa, nova: true)
    }

    // MARK: - Reuniões do Calendar

    private var reunioesPendentes: AnyView? {
        guard let agenda = ambiente.googleCalendar, !agenda.reunioesPendentes.isEmpty else { return nil }
        return AnyView(
            ReunioesNaLista(
                reunioes: agenda.reunioesPendentes,
                podeGravar: !modelo.gravando && !modelo.finalizando && !modelo.importando && !modelo.iniciando,
                aoGravar: { reuniao in Task { await ambiente.gravar(reuniao) } },
                aoImportar: importarAudio(da:), aoIgnorar: agenda.ignorarPendente
            )
        )
    }

    private func importarAudio(da pendente: ReuniaoPendenteCalendar) {
        guard let biblioteca else { return }
        let painel = NSOpenPanel()
        painel.title = "Escolha o arquivo de áudio da reunião".localized
        painel.allowedContentTypes = [.audio, .mpeg4Audio, .mp3, .wav]
        painel.allowsMultipleSelection = false
        guard painel.runModal() == .OK, let url = painel.url else { return }
        Task {
            let acesso = url.startAccessingSecurityScopedResource()
            defer { if acesso { url.stopAccessingSecurityScopedResource() } }
            await ambiente.googleCalendar?.importarAudioParaReuniao(pendente, audioURL: url, biblioteca: biblioteca)
        }
    }

    private func conectarGoogleCalendarSeAutorizado() async {
        guard let agenda = ambiente.googleCalendar, let biblioteca,
              CredenciaisGoogle.estaConfigurado,
              agenda.temAutorizacaoPersistida
        else { return }
        await agenda.conectar(biblioteca: biblioteca, interativo: false)
    }

    // MARK: - Importação e gravação

    /// A URL de dropDestination vem autorizada pelo arraste. startAccessingSecurityScopedResource retornaria
    /// falso e abortaria uma importação válida.
    private func importarArrastados(_ urls: [URL]) {
        let audios = urls.filter { Self.extensoesDeAudio.contains($0.pathExtension.lowercased()) }
        guard !audios.isEmpty else { return }
        // Mesmo caminho do `.fileImporter`: quem importa é o gravador, que já
        // sabe avisar sobre canal único e devolver o arquivo para a biblioteca.
        Task {
            for url in audios {
                await modelo.importar(url)
            }
        }
    }

    /// As extensões aceitas na importação — única fonte de verdade, usada
    /// pelo `.fileImporter` (via `tiposDeAudio`) e pelo filtro do arraste.
    private static let extensoesDeAudio: Set<String> = [
        "m4a", "mp3", "wav", "aac", "aiff", "aif", "caf", "flac", "mp4", "mov",
    ]

    /// Os mesmos formatos do arraste, como `UTType`, para o painel de importação. Extensão sem tipo
    /// conhecido não entra no painel — o caminho do arraste continua cobrindo.
    private static var tiposDeAudio: [UTType] {
        extensoesDeAudio.sorted().compactMap { UTType(filenameExtension: $0) }
    }

    /// A bola: parada, começa; com uma gravação aberta, só mostra a tela dela.
    private func gravarOuVoltar() {
        guard !comAbertura, biblioteca != nil, podeGravar else { return }
        guard !modelo.gravando else { return voltarParaGravacao() }
        Task { await ambiente.alternarGravacao() }
    }

    /// Traz a pessoa de volta à tela da gravação, de onde quer que ela esteja.
    private func voltarParaGravacao() {
        withAnimation(OmuTema.Movimento.padrao) { navegacao.abrirGravacao() }
    }

    private func renomear() {
        let limpo = nomeNovo.trimmingCharacters(in: .whitespacesAndNewlines)
        defer { renomeando = nil }
        guard !limpo.isEmpty, let id = renomeando, let arquivo = biblioteca?.arquivo(id: id.rawValue) else { return }
        Task { await biblioteca?.renomear(arquivo, para: limpo) }
    }

    // MARK: - Conta e equipes

    private func abrirPerfil() { navegacao.lugar = .perfil }
    private func abrirEquipe() { navegacao.lugar = .equipe }

    private func avisarGravacaoAntesDeTrocarEspaco() {
        avisos.erro("Finalize a gravação em andamento antes de trocar de espaço.".localized)
    }

    private func selecionarPerfilPessoal() {
        guard politicaDeInicializacaoExterna.permiteServicosExternos else { return }
        guard !bloqueadoParaTrocarEspaco else { return avisarGravacaoAntesDeTrocarEspaco() }
        contextoDaConta = .perfil
        atualizarEspacoDaBiblioteca()
    }

    private func usarEquipe(_ equipe: EquipeDisponivel) {
        guard politicaDeInicializacaoExterna.permiteServicosExternos else { return }
        guard !bloqueadoParaTrocarEspaco else { return avisarGravacaoAntesDeTrocarEspaco() }
        contextoDaConta = .equipe
        equipeAtivaID = equipe.id
        garantirEspacoParaEquipe(id: equipe.id)
        atualizarEspacoDaBiblioteca()
    }

    private func atualizarEquipe(_ equipe: EquipeDisponivel) {
        guard politicaDeInicializacaoExterna.permiteServicosExternos else { return }
        guard let indice = equipes.firstIndex(where: { $0.id == equipe.id }) else { return }
        equipes[indice] = equipe
        EquipesDoUsuario.salvar(equipes)
    }

    /// Só é chamado depois de o serviço confirmar a exclusão da zona remota. Assim a interface não
    /// esconde a equipe nem apaga este Mac por uma ação que falhou no CloudKit.
    private func excluirEquipe(_ equipe: EquipeDisponivel) async throws {
        guard politicaDeInicializacaoExterna.permiteServicosExternos else { return }
        guard !bloqueadoParaTrocarEspaco else {
            avisos.erro("Finalize a gravação em andamento antes de excluir a equipe.".localized)
            return
        }
        try await servicoDeEquipesCloudKit.excluirEquipeGlobalmente(equipe)
        try await limparDadosLocais(da: equipe)
        MembrosDasEquipes.remover(equipeID: equipe.id)
        equipes.removeAll { $0.id == equipe.id }
        EquipesDoUsuario.salvar(equipes)

        if equipeAtivaID == equipe.id || equipes.isEmpty {
            tarefaDeSelecaoDeEspaco?.cancel()
            equipeAtivaID = ""
            contextoDaConta = .perfil
            await biblioteca?.usarEspaco(Biblioteca.espacoPessoal())
        }
    }

    /// A exclusão da zona remota não acorda Macs desligados.
    private func reconciliarEquipesExcluidas() async {
        guard politicaDeInicializacaoExterna.permiteServicosExternos else { return }
        let resultado = await ReconciliacaoDeEquipes.reconciliar(
            equipes: equipes,
            equipeEmUsoAtual: { contextoDaConta == .equipe ? equipeAtiva?.id : nil },
            bloqueadaParaTroca: { bloqueadoParaTrocarEspaco },
            foiExcluida: { try await servicoDeEquipesCloudKit.equipeFoiExcluida($0) },
            limparLocal: { equipe in
                try await limparDadosLocais(da: equipe)
                MembrosDasEquipes.remover(equipeID: equipe.id)
            }
        )
        guard !resultado.removidas.isEmpty else { return }
        let idsRemovidos = Set(resultado.removidas.map(\.id))
        equipes.removeAll { idsRemovidos.contains($0.id) }
        EquipesDoUsuario.salvar(equipes)
        if idsRemovidos.contains(equipeAtivaID) {
            equipeAtivaID = ""
        }
        guard let removida = resultado.equipeAtivaRemovida else { return }
        tarefaDeSelecaoDeEspaco?.cancel()
        equipeAtivaID = ""
        contextoDaConta = .perfil
        await biblioteca?.usarEspaco(Biblioteca.espacoPessoal())
        avisos.mostrar(
            "A equipe “%@” foi excluída. Você voltou para o espaço pessoal.".localized(removida.nome),
            simbolo: "person.3"
        )
    }

    /// Complementa a exclusão do SwiftData: tarefas, anexos, aparência e lixeiras vivem em stores locais
    /// separados, todos indexados pelo ID da conversa.
    private func limparDadosLocais(da equipe: EquipeDisponivel) async throws {
        try await biblioteca?.descartarOperacoesPendentes(daEquipeComID: equipe.id)
        guard let texto = equipe.espacoID, let espaco = UUID(uuidString: texto) else { return }
        let arquivos = try await biblioteca?.excluirDadosDaConta(espaco: EspacoID(rawValue: espaco)) ?? []
        for arquivo in arquivos {
            LimpezaDeArquivo.executar(arquivo)
        }
    }

    private func adicionarEquipe(nome: String) {
        guard politicaDeInicializacaoExterna.permiteServicosExternos else { return }
        let nomeLimpo = nome.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !nomeLimpo.isEmpty else { return }

        let base = nomeLimpo
            .lowercased()
            .folding(options: .diacriticInsensitive, locale: .current)
            .replacingOccurrences(of: " ", with: "-")

        let nova = EquipeDisponivel(
            id: "\(base)-\(UUID().uuidString.prefix(6))",
            nome: nomeLimpo,
            papel: "Administrador",
            quantidadeDeMembros: 1,
            espacoID: UUID().uuidString,
            codigoDeEntrada: EquipeDisponivel.novoCodigoDeEntrada()
        )
        Task { @MainActor in
            do {
                let publicada = try await servicoDeEquipesCloudKit.criarWorkspace(para: nova)
                equipes.append(publicada)
                EquipesDoUsuario.salvar(equipes)
                usarEquipe(publicada)
            } catch {
                avisos.erro("Não foi possível criar a equipe no iCloud: %@".localized(error.localizedDescription))
            }
        }
    }

    private func entrarNaEquipeComCodigo(_ codigo: String) {
        guard politicaDeInicializacaoExterna.permiteServicosExternos else { return }
        Task { @MainActor in
            do {
                let equipe = try await servicoDeEquipesCloudKit.entrarNaEquipe(com: codigo)
                guard EquipesDoUsuario.incluirOuAtualizar(equipe) else {
                    await servicoDeEquipesCloudKit.abandonarZonaCompartilhada(de: equipe)
                    throw ErroDeEquipeCloudKit.conviteConflitaComEquipeLocal
                }
                equipes = EquipesDoUsuario.carregar()
                usarEquipe(equipe)
            } catch {
                avisos.erro("Não foi possível entrar na equipe: %@".localized(error.localizedDescription))
            }
        }
    }

    private func garantirEspacoParaEquipe(id: String) {
        guard let indice = equipes.firstIndex(where: { $0.id == id }),
              UUID(uuidString: equipes[indice].espacoID ?? "") == nil
        else { return }
        equipes[indice].espacoID = UUID().uuidString
        EquipesDoUsuario.salvar(equipes)
    }

    private func atualizarEspacoDaBiblioteca() {
        tarefaDeSelecaoDeEspaco?.cancel()
        guard let biblioteca else { return }
        let espaco: EspacoID
        let equipeParaSincronizar: EquipeDisponivel?
#if OMU_PERF
        if PerfProbe.ativada {
            // O store de perf usa um espaço fixo e não consulta defaults do perfil.
            espaco = PerfProbe.espacoPadrao
            equipeParaSincronizar = nil
        } else if contextoDaConta == .equipe,
                  let equipe = equipeAtiva,
                  let texto = equipe.espacoID,
                  let id = UUID(uuidString: texto) {
            espaco = EspacoID(rawValue: id)
            equipeParaSincronizar = equipe.zonaCloudKit == nil ? nil : equipe
        } else {
            espaco = Biblioteca.espacoPessoal()
            equipeParaSincronizar = nil
        }
#else
        if contextoDaConta == .equipe,
           let equipe = equipeAtiva,
           let texto = equipe.espacoID,
           let id = UUID(uuidString: texto) {
            espaco = EspacoID(rawValue: id)
            equipeParaSincronizar = equipe.zonaCloudKit == nil ? nil : equipe
        } else {
            espaco = Biblioteca.espacoPessoal()
            equipeParaSincronizar = nil
        }
#endif
        tarefaDeSelecaoDeEspaco = Task { @MainActor in
            var equipeParaUsar = equipeParaSincronizar
            if let equipeParaSincronizar {
                do {
                    let corrigida = try await servicoDeEquipesCloudKit
                        .completarReferenciaDaZonaCompartilhada(da: equipeParaSincronizar)
                    guard !Task.isCancelled else { return }
                    equipeParaUsar = corrigida
                    if corrigida != equipeParaSincronizar,
                       let indice = equipes.firstIndex(where: { $0.id == corrigida.id }) {
                        equipes[indice] = corrigida
                        EquipesDoUsuario.salvar(equipes)
                    }
                } catch {
                    // A fila ainda tenta recuperar a referência antiga por conta própria; o estado de
                    // sincronização exibirá uma falha acionável se a zona não estiver disponível.
                }
            }
            guard !Task.isCancelled else { return }
            await biblioteca.usarEspaco(espaco, equipeCloudKit: equipeParaUsar)
        }
    }

    private func sairDoPerfil() {
        guard !bloqueadoParaTrocarEspaco else { return avisarGravacaoAntesDeTrocarEspaco() }
        perfil.sair()
        contextoDaConta = .perfil
        atualizarEspacoDaBiblioteca()
        navegacao.lugar = .conversas
    }

    /// Limpa apenas os dados que pertencem à conta local atual. Preferências do app e modelos baixados são
    /// preservados para que uma nova conta não precise reconfigurar a aparência nem baixar pesos novamente.
    private func excluirConta() async throws {
        tarefaDeSelecaoDeEspaco?.cancel()
        if modelo.gravando {
            await modelo.cancelar()
        }

        await ambiente.googleCalendar?.encerrarLocalmenteParaExclusaoDoPerfil()
        await ambiente.granola?.encerrarLocalmenteParaExclusaoDoPerfil()

        // Capture o ID do espaço pessoal antes de remover sua chave para preservar os dados da equipe ativa.
        let espacoPessoalExcluido = Biblioteca.espacoPessoal()
        let arquivosExcluidos = try await biblioteca?.excluirDadosDaConta(
            espaco: espacoPessoalExcluido
        ) ?? []

        LimpezaDeConta.executar(arquivos: arquivosExcluidos)
        LimpezaDeCredenciaisDaConta.executar()
        LimpezaDeVinculosDeEquipe.executar(equipes: equipes)

        perfil.excluirDadosDaConta()
        notificacoes.limpar()
        equipes.removeAll()
        equipeAtivaID = ""
        contextoDaConta = .perfil
        navegacao.busca.texto = ""
        navegacao.selecao = []
        navegacao.lugar = .conversas
        ambiente.pastas?.reler()

        // A chave do espaço pessoal foi removida pela cascata. Abrir um novo espaço vazio impede que a
        // interface continue exibindo a equipe que estava ativa e simula o próximo relançamento do app.
        await biblioteca?.usarEspaco(Biblioteca.espacoPessoal())
        // Os outros aparelhos da conta passam a usar o espaço novo.
        if politicaDeInicializacaoExterna.permiteServicosExternos {
            EspacoPessoalNoICloud.publicar(Biblioteca.espacoPessoal())
        }
    }
}

enum ReconciliacaoDeEquipes {
    struct Resultado: Equatable {
        let equipesRestantes: [EquipeDisponivel]
        let removidas: [EquipeDisponivel]
        let equipeAtivaRemovida: EquipeDisponivel?
    }

    @MainActor
    static func reconciliar(
        equipes: [EquipeDisponivel],
        equipeEmUsoAtual: @MainActor () -> String?,
        bloqueadaParaTroca: @MainActor () -> Bool,
        foiExcluida: (EquipeDisponivel) async throws -> Bool,
        limparLocal: @MainActor (EquipeDisponivel) async throws -> Void
    ) async -> Resultado {
        var restantes = equipes
        var removidas: [EquipeDisponivel] = []
        var ativaRemovida: EquipeDisponivel?
        let candidatas = equipes.filter { $0.zonaCloudKit != nil }
        for equipe in candidatas {
            if bloqueadaParaTroca(), equipe.id == equipeEmUsoAtual() { continue }
            do {
                guard try await foiExcluida(equipe) else { continue }
                try await limparLocal(equipe)
                restantes.removeAll { $0.id == equipe.id }
                removidas.append(equipe)
                if equipe.id == equipeEmUsoAtual() {
                    ativaRemovida = equipe
                }
            } catch {
                // Uma falha transitória não autoriza apagar conteúdo local.
                // A próxima abertura ou troca de equipe tenta de novo.
            }
        }
        return Resultado(
            equipesRestantes: restantes,
            removidas: removidas,
            equipeAtivaRemovida: ativaRemovida
        )
    }
}

#Preview {
    ContentView(ambiente: AmbienteDoMac(gravador: GravadorViewModel()))
}
