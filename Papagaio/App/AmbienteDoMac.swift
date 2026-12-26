import AppKit
import Observation
import PapagaioCore
import SwiftUI

/// O que vive enquanto o app vive: a biblioteca, a gravação e o que depende delas. A janela e os Ajustes leem
/// daqui, e fechar a janela com ⌘W não derruba nada: ao voltar, tudo está onde estava.
@MainActor
@Observable
final class AmbienteDoMac {
    let gravador: GravadorViewModel
    let navegacao = NavegacaoDoMac()
    let avisos = Avisos()
    let notificacoes = NotificacoesViewModel()

    private(set) var biblioteca: Biblioteca?
    /// A biblioteca vista pelas telas que são as mesmas do iPhone.
    private(set) var loja: LojaDoMac?
    private(set) var pastas: PastasDoMac?
    private(set) var modelos: ModelosViewModel?
    private(set) var granola: GranolaViewModel?
    private(set) var googleCalendar: GoogleCalendarViewModel?
    private(set) var aberturaConcluida = false
    /// A ficha aberta numa folha.
    var ficha: FichaDaConversa?

    @ObservationIgnored var aoReabrirJanelaPrincipal: (@MainActor () -> Void)?
    @ObservationIgnored var aoAceitarEquipeCloudKit: (@MainActor (EquipeDisponivel) -> Void)?

    private struct DestinoDaGravacao {
        let espaco: EspacoID
        let equipe: EquipeDisponivel?
        let pasta: String?
    }

    /// A reunião do Calendar que está sendo gravada: dela saem o título e os participantes.
    @ObservationIgnored private var reuniaoEmGravacao: ReuniaoPendenteCalendar?
    /// O espaço, a equipe e a pasta capturados no momento em que a gravação começou.
    @ObservationIgnored private var destinoDaGravacao: DestinoDaGravacao?
    /// Conversas recém-gravadas que ganham ficha quando o processamento acabar.
    @ObservationIgnored private var aguardandoFicha: Set<ArquivoID> = []

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private var permiteServicosExternos = false
    @ObservationIgnored private var tarefaDeAbertura: Task<Void, any Error>?
    @ObservationIgnored private var posAberturaConcluida = false
    @ObservationIgnored private let painelFlutuante = JanelaFlutuanteDeGravacao()
    @ObservationIgnored private var observadoresDeNotificacao: [NSObjectProtocol] = []
    @ObservationIgnored private var centroDeNotificacoes: NotificationCenter = .default
    @ObservationIgnored private var observadoresDoAppIniciados = false

    private var painelHabilitado: Bool {
        defaults.object(forKey: "painelFlutuanteDuranteGravacao") as? Bool ?? true
    }

    var processamentoAutomatico: Bool {
        didSet {
            defaults.set(processamentoAutomatico, forKey: Self.chaveDoProcessamento)
            biblioteca?.processamentoAutomatico = processamentoAutomatico
        }
    }
    private static let chaveDoProcessamento = "processamentoAutomatico"

    init(gravador: GravadorViewModel, defaults: UserDefaults = .standard) {
        self.gravador = gravador
        self.defaults = defaults
        processamentoAutomatico = defaults.object(forKey: Self.chaveDoProcessamento) as? Bool ?? true
    }

    isolated deinit {
        encerrarObservadoresDoApp()
    }

    // MARK: - Ciclo de vida do app

    func iniciarObservadoresDoApp(centro: NotificationCenter = .default, registrarEncerramento: Bool = true) {
        guard !observadoresDoAppIniciados else { return }
        observadoresDoAppIniciados = true
        centroDeNotificacoes = centro
        if registrarEncerramento { EncerramentoDoApp.registrar(gravador) }
        gravador.aoMudarEstado = { [weak self] _ in
            self?.atualizarPainel(appNaFrente: NSApp?.isActive ?? false)
        }

        observadoresDeNotificacao.append(
            centro.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.atualizarPainel(appNaFrente: false) }
            }
        )
        observadoresDeNotificacao.append(
            centro.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.atualizarPainel(appNaFrente: true)
                    // Quem volta ao Ōmu espera ver o que a equipe fez enquanto outro
                    // app estava na frente, sem aguardar a próxima consulta periódica.
                    guard self.permiteServicosExternos else { return }
                    Task { await self.biblioteca?.atualizarEquipeEmSegundoPlano() }
                    Task { await self.biblioteca?.sincronizarComICloud() }
                }
            }
        )
        observadoresDeNotificacao.append(
            centro.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { [weak self] notificacao in
                let janela = notificacao.object as? NSWindow
                Task { @MainActor in self?.atualizarPainel(appNaFrente: NSApp?.isActive ?? false, fechando: janela) }
            }
        )
        observadoresDeNotificacao.append(
            centro.addObserver(forName: NSWindow.didBecomeMainNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.atualizarPainel(appNaFrente: NSApp?.isActive ?? false) }
            }
        )
        observadoresDeNotificacao.append(
            centro.addObserver(forName: NSWindow.didMiniaturizeNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.atualizarPainel(appNaFrente: NSApp?.isActive ?? false) }
            }
        )
        observadoresDeNotificacao.append(
            centro.addObserver(forName: .abrirGravacaoNoApp, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.abrirGravacaoNoApp() }
            }
        )
        #if DEBUG
        observadoresDeNotificacao.append(
            centro.addObserver(forName: .mostrarPainelDemonstracao, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self else { return }
                    self.painelFlutuante.exibir(gravador: self.gravador, aoConcluir: self.concluirGravacao) {}
                }
            }
        )
        #endif
        observadoresDeNotificacao.append(
            centro.addObserver(forName: .equipeCloudKitAceita, object: nil, queue: .main) { [weak self] notificacao in
                guard let equipe = notificacao.object as? EquipeDisponivel else { return }
                Task { @MainActor in self?.receberEquipeCloudKitAceita(equipe) }
            }
        )
        observadoresDeNotificacao.append(
            centro.addObserver(forName: .equipeCloudKitFalhou, object: nil, queue: .main) { [weak self] notificacao in
                guard let mensagem = notificacao.object as? String else { return }
                Task { @MainActor in
                    self?.avisos.erro("Não foi possível aceitar o convite do iCloud: %@".localized(mensagem))
                }
            }
        )
    }

    func encerrarObservadoresDoApp() {
        for observador in observadoresDeNotificacao {
            centroDeNotificacoes.removeObserver(observador)
        }
        observadoresDeNotificacao.removeAll()
        observadoresDoAppIniciados = false
    }

    private static func ehJanelaPrincipal(_ janela: NSWindow) -> Bool {
        if janela is NSPanel { return false }
        if let id = janela.identifier?.rawValue,
           id.contains("Settings") || id.contains("MenuBarExtra") || id.contains("StatusBar") {
            return false
        }
        return janela.canBecomeMain
    }

    private func temJanelaPrincipalVisivel(ignorando fechando: NSWindow? = nil) -> Bool {
        guard let app = NSApp else { return false }
        return app.windows.contains { janela in
            janela !== fechando && Self.ehJanelaPrincipal(janela) && janela.isVisible && !janela.isMiniaturized
        }
    }

    private func atualizarPainel(appNaFrente: Bool, fechando: NSWindow? = nil) {
        guard gravador.gravando, painelHabilitado, !(appNaFrente && temJanelaPrincipalVisivel(ignorando: fechando)) else {
            return painelFlutuante.esconder()
        }
        painelFlutuante.exibir(gravador: gravador, aoConcluir: concluirGravacao) { [weak self] in
            self?.abrirGravacaoNoApp()
        }
    }

    func abrirGravacaoNoApp() {
        withAnimation(OmuTema.Movimento.padrao) { navegacao.abrirGravacao() }
        guard let app = NSApp else {
            aoReabrirJanelaPrincipal?()
            return
        }
        // Ativar não basta: a janela pode estar minimizada, em outro Space ou fechada com ⌘W.
        app.activate(ignoringOtherApps: true)
        let principais = app.windows.filter { Self.ehJanelaPrincipal($0) && ($0.isVisible || $0.isMiniaturized) }
        guard !principais.isEmpty else {
            aoReabrirJanelaPrincipal?()
            return
        }
        for window in principais {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
        }
    }

    func receberEquipeCloudKitAceita(_ equipe: EquipeDisponivel) {
        if let aoAceitarEquipeCloudKit {
            aoAceitarEquipeCloudKit(equipe)
            return
        }
        guard !gravador.gravando, !gravador.finalizando, !gravador.iniciando else {
            avisos.erro("Finalize a gravação em andamento antes de trocar de espaço.".localized)
            return
        }
        var atualizada = equipe
        if UUID(uuidString: atualizada.espacoID ?? "") == nil {
            atualizada.espacoID = UUID().uuidString
            _ = EquipesDoUsuario.incluirOuAtualizar(atualizada)
        }
        guard let texto = atualizada.espacoID, let id = UUID(uuidString: texto) else { return }
        defaults.set(ContextoDaConta.equipe.rawValue, forKey: "contextoDaConta")
        defaults.set(atualizada.id, forKey: "equipeAtiva")
        let equipeCloudKit = atualizada.zonaCloudKit == nil ? nil : atualizada
        guard let biblioteca else { return }
        Task { await biblioteca.usarEspaco(EspacoID(rawValue: id), equipeCloudKit: equipeCloudKit) }
    }

    // MARK: - Abertura

    func marcarAberturaConcluida() {
        aberturaConcluida = true
    }

    /// Abre o banco e liga o que depende dele. Uma vez por execução.
    func abrir(_ politica: PoliticaDeInicializacaoExterna) async throws {
        if let emCurso = tarefaDeAbertura {
            return try await emCurso.value
        }
        guard biblioteca == nil else { return }
        let tarefa = Task { @MainActor in
            let nova = try await Self.criarBiblioteca(politica)
            let agenda = politica.permiteServicosExternos ? GoogleCalendarViewModel(defaults: self.defaults) : nil
            await self.montar(biblioteca: nova, agenda: agenda, politica: politica)
        }
        tarefaDeAbertura = tarefa
        defer { tarefaDeAbertura = nil }
        try await tarefa.value
    }

    func montar(biblioteca nova: Biblioteca, agenda: GoogleCalendarViewModel?, politica: PoliticaDeInicializacaoExterna) async {
        guard biblioteca == nil else { return }
        permiteServicosExternos = politica.permiteServicosExternos
        nova.processamentoAutomatico = processamentoAutomatico
        let notificar: @MainActor (String, String, NotificacaoDoApp.Tipo) -> Void = { [notificacoes] in
            notificacoes.registrar(titulo: $0, mensagem: $1, tipo: $2)
        }
        if politica.permiteServicosExternos { nova.aoNotificar = notificar }
        nova.aoConcluirProcessamento = { [weak self, weak nova] arquivo in
#if OMU_PERF
            PerfProbe.shared.registrarPipelineFim(arquivo)
#endif
            // Só marca: se a ficha abre sozinha é escolha da pessoa, e quem a lê é a janela.
            if self?.aguardandoFicha.remove(arquivo.id) != nil { nova?.marcarFichaPendente(arquivo.id) }
        }
        biblioteca = nova
        loja = LojaDoMac(biblioteca: nova, gravador: gravador, avisos: avisos)
        pastas = PastasDoMac(biblioteca: nova, avisos: avisos)

        if politica.permiteServicosExternos {
            let conexao = GranolaViewModel()
            conexao.aoNotificar = notificar
            granola = conexao
            agenda?.aoNotificar = notificar
        }
        googleCalendar = agenda
        #if DEBUG
        if Demonstracao.ativa {
            let conexao = GranolaViewModel()
            let agenda = GoogleCalendarViewModel()
            Demonstracao.prepararConexoes(granola: conexao, agenda: agenda)
            granola = conexao
            googleCalendar = agenda
            Demonstracao.semearNotificacoes(em: notificacoes)
        }
        #endif
        ligarModelos(a: nova)
        #if DEBUG
        if Demonstracao.ativa { modelos?.escolherMotor(Demonstracao.usaWhisper ? .whisper : .apple) }
        #endif
        ligarGravador(a: nova)

        await nova.preparar()
        // A conversa mais nova já aberta: a janela não começa pela metade vazia.
        if navegacao.selecao.isEmpty, let recente = loja?.cartoes.first { navegacao.abrir(recente.id) }
    }

    /// O que não pode atrasar a primeira tela: a faxina da lixeira, as gravações que um encerramento forçado
    /// deixou sem registro e o iCloud.
    func concluirAbertura(_ politica: PoliticaDeInicializacaoExterna) async {
        guard !posAberturaConcluida, politica.permiteServicosExternos, let biblioteca else { return }
        // Anexos, pastas e tarefas. As conversas saem pela própria biblioteca, ao carregar.
        ExpurgoDaLixeira.lojasAuxiliares()
        // Nunca enquanto o gravador não souber dizer quais pastas são dele: pode haver uma importação copiando.
        if let emUso = gravador.pastasEmUso { await biblioteca.recuperarGravacoesOrfas(ignorando: emUso) }
        guard !Task.isCancelled else { return }
        posAberturaConcluida = true
        Task { await biblioteca.sincronizarComICloud() }
    }

    private static func criarBiblioteca(_ politica: PoliticaDeInicializacaoExterna) async throws -> Biblioteca {
#if DEBUG
        if Demonstracao.ativa { return try await Demonstracao.biblioteca() }
#endif
        return try Biblioteca(sincronizarComICloud: politica.permiteServicosExternos)
    }

    // MARK: - Modelos

    private func ligarModelos(a biblioteca: Biblioteca) {
#if OMU_PERF
        let gerenciador = ModelosViewModel(
            pastaDoContainer: PerfProbe.configuracao?.modelos ?? biblioteca.armazenamento.pastaDeModelos,
            ignorarPastaEscolhidaPersistida: PerfProbe.ativada
        )
#else
        let gerenciador = ModelosViewModel(pastaDoContainer: biblioteca.armazenamento.pastaDeModelos)
#endif
        gerenciador.verificar()
        biblioteca.pastaDeModelos = gerenciador.pasta
        biblioteca.modoDeResumo = gerenciador.modo
        gerenciador.aoMudarModo = { [weak biblioteca] in biblioteca?.modoDeResumo = $0 }
        // Conversas recusadas por falta de modelo voltam à fila quando o download termina, sem ninguém pedir.
        gerenciador.aoFicarPronto = { [weak biblioteca, weak gerenciador] in
            guard let biblioteca, let gerenciador else { return }
            biblioteca.pastaDeModelos = gerenciador.pasta
            biblioteca.retomarProcessamentosPendentes()
        }
        modelos = gerenciador
    }

    // Toda mudança de origem dos pesos passa por aqui: voltar para a pasta do app já deixou a biblioteca
    // apontando para a pasta de fora.

    func escolherPastaDeModelos(_ url: URL) {
        modelos?.escolher(url)
        sincronizarPastaDeModelos()
    }

    func usarPastaDoApp() {
        modelos?.usarOContainer()
        sincronizarPastaDeModelos()
    }

    private func sincronizarPastaDeModelos() {
        guard let modelos else { return }
        biblioteca?.pastaDeModelos = modelos.pasta
    }

    // MARK: - Gravação

    private func ligarGravador(a biblioteca: Biblioteca) {
        gravador.aoCancelarGravacao = { [weak self] in
            self?.reuniaoEmGravacao = nil
            self?.destinoDaGravacao = nil
            self?.navegacao.ocultarGravacao()
        }
        gravador.aoEncerrarSemAudio = { [weak self] in
            self?.reuniaoEmGravacao = nil
            self?.destinoDaGravacao = nil
        }
        gravador.aoProduzirAudio = { [weak self] titulo, pasta, duracao, notas, data, usavaFones in
            guard let self else { return }
            if data == nil {
                let destino = destinoDaGravacao
                let reuniao = reuniaoEmGravacao
                destinoDaGravacao = nil
                reuniaoEmGravacao = nil
                if let reuniao {
                    await registrar(
                        reuniao, em: biblioteca, pasta: pasta, duracao: duracao, notas: notas,
                        usavaFones: usavaFones, destino: destino
                    )
                } else if let conversa = await biblioteca.registrar(
                    titulo: titulo, pastaRelativa: pasta, duracao: duracao, notas: notas, dataDeGravacao: nil,
                    usavaFones: usavaFones, espacoDestino: destino?.espaco, equipeDestino: destino?.equipe
                ) {
                    receber(conversa, pasta: destino?.pasta)
                } else if let espaco = destino?.espaco ?? self.biblioteca?.espaco, !biblioteca.espacoFoiExcluido(espaco) {
                    avisarFalhaAoSalvarConversa()
                }
            } else {
                let espacoAtual = biblioteca.espaco
                let equipeAtual = biblioteca.equipeCloudKit
                if let conversa = await biblioteca.registrar(
                    titulo: titulo, pastaRelativa: pasta, duracao: duracao, notas: notas, dataDeGravacao: data,
                    usavaFones: usavaFones, espacoDestino: espacoAtual, equipeDestino: equipeAtual
                ) {
                    receber(conversa)
                } else if !biblioteca.espacoFoiExcluido(espacoAtual) {
                    avisarFalhaAoSalvarConversa()
                }
            }
        }
    }

    private func avisarFalhaAoSalvarConversa() {
        avisos.erro("Não foi possível salvar a conversa, mas o áudio continua guardado neste Mac.".localized)
    }

    /// Quem acabou de gravar quer ver a conversa nascer, na pasta em que estava.
    private func receber(_ conversa: Arquivo, pasta pastaCapturada: String? = nil) {
        guard conversa.espaco == biblioteca?.espaco else { return }
        if let pastaCapturada {
            PreferenciasVisuaisDoArquivo.definirPasta(pastaCapturada, para: conversa.id)
            pastas?.reler()
        } else if case let .pasta(nome) = navegacao.lugar {
            PreferenciasVisuaisDoArquivo.definirPasta(nome, para: conversa.id)
            pastas?.reler()
        }
        navegacao.abrir(conversa.id)
        if processamentoAutomatico {
            aguardandoFicha.insert(conversa.id)
            return
        }
#if OMU_PERF
        if ["i1", "s1-import", "u3"].contains(PerfProbe.configuracao?.cenario.lowercased() ?? "") {
            PerfProbe.shared.registrarNavegacaoSolicitada("detalhe")
            return
        }
#endif
        abrirFicha(de: conversa, nova: true)
    }

    /// Grava uma reunião do Calendar.
    func gravar(_ reuniao: ReuniaoPendenteCalendar) async {
        guard !gravador.gravando, !gravador.finalizando, !gravador.importando, !gravador.iniciando else { return }
        // Antes de começar: quem conclui depressa já precisa cair na reunião certa.
        reuniaoEmGravacao = reuniao
        await alternarGravacao()
        if !gravador.gravando {
            reuniaoEmGravacao = nil
            destinoDaGravacao = nil
        }
    }

    private func registrar(
        _ reuniao: ReuniaoPendenteCalendar, em biblioteca: Biblioteca, pasta: String, duracao: TimeInterval,
        notas: [NotaDaConversa], usavaFones: Bool?, destino: DestinoDaGravacao?
    ) async {
        let audio = biblioteca.armazenamento.resolver(relativo: pasta).appendingPathComponent(Armazenamento.Nome.microfone)
        let criada = await googleCalendar?.importarAudioParaReuniao(
            reuniao, audioURL: audio, biblioteca: biblioteca, duracao: duracao, notas: notas,
            usavaFones: usavaFones, espacoDestino: destino?.espaco, equipeDestino: destino?.equipe
        )
        reuniaoEmGravacao = nil
        navegacao.ocultarGravacao()
        if let criada {
            receber(criada, pasta: destino?.pasta)
            return
        }
        // O áudio não pode ficar solto no disco por isso: entra como gravação comum, com o título do evento.
        if let avulsa = await biblioteca.registrar(
            titulo: reuniao.titulo, pastaRelativa: pasta, duracao: duracao, notas: notas, usavaFones: usavaFones,
            espacoDestino: destino?.espaco, equipeDestino: destino?.equipe
        ) {
            receber(avulsa, pasta: destino?.pasta)
        } else {
            let espaco = destino?.espaco ?? biblioteca.espaco
            if !biblioteca.espacoFoiExcluido(espaco) { avisarFalhaAoSalvarConversa() }
            return
        }
        guard permiteServicosExternos else { return }
        notificacoes.registrar(
            titulo: "Gravação salva como conversa avulsa".localized,
            mensagem: "Não foi possível vinculá-la à reunião \"%@\"; o áudio está na biblioteca.".localized(reuniao.titulo),
            tipo: .aviso
        )
    }

    /// Encerra apenas se houver gravação em curso; nunca inicia uma nova.
    func concluirGravacao() async {
        guard gravador.gravando || gravador.finalizando else { return }
        await gravador.parar()
        withAnimation(OmuTema.Movimento.padrao) { navegacao.ocultarGravacao() }
    }

    /// Começa ou conclui. Ao concluir, a conversa nova abre no lugar da gravação.
    func alternarGravacao() async {
        if !gravador.gravando {
            guard !gravador.iniciando, !gravador.finalizando, !gravador.importando else { return }
            loja?.fonteDeSom?.calar()
            if let biblioteca {
                let pasta: String?
                if case let .pasta(nome) = navegacao.lugar { pasta = nome } else { pasta = nil }
                destinoDaGravacao = DestinoDaGravacao(
                    espaco: biblioteca.espaco, equipe: biblioteca.equipeCloudKit, pasta: pasta
                )
            }
        }
        await gravador.alternarGravacao()
        if !gravador.gravando && !gravador.finalizando { destinoDaGravacao = nil }
        withAnimation(OmuTema.Movimento.padrao) {
            gravador.gravando ? navegacao.abrirGravacao() : navegacao.ocultarGravacao()
        }
    }

    // MARK: - Ficha

    func abrirFicha(de conversa: Arquivo, nova: Bool = false) {
        biblioteca?.limparFichaPendente(conversa.id)
        ficha = FichaDaConversa(conversa, nova: nova)
    }

    func guardar(_ ficha: FichaDaConversa) {
        guard let biblioteca, let titulo = ficha.guardarMetadados() else { return }
        self.ficha = nil
        pastas?.reler()
        Task {
            // A duração não se edita: continua sendo a do áudio.
            await biblioteca.atualizarMetadados(
                ficha.conversa, titulo: titulo, criadoEm: ficha.data, duracao: ficha.conversa.duracao
            )
        }
    }
}
