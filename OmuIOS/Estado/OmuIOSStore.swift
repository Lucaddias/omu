import Foundation
import Observation
import PapagaioCore
import UIKit

/// Junta as peças do app e cuida do que atravessa mais de uma: abrir,
/// concluir uma gravação, trocar de espaço, voltar do segundo plano.
@MainActor
@Observable
final class OmuIOSStore {
    typealias Abertura = EstadoDaAbertura

    private(set) var abertura: Abertura = .abrindo

    let ambiente: AmbienteOmuIOS
    let armazenamento: Armazenamento
    let avisos = Avisos()
    let pastas: PastasIOS
    let equipes: EquipesIOS
    let icloud: ICloudPessoalIOS
    let modelos: ModelosIOS
    let biblioteca: BibliotecaIOS
    let processador: ProcessadorIOS
    let gravador: GravadorIOS
    let relogio: RelogioIOS

    @ObservationIgnored private var repositorio: SwiftDataRepository?
    @ObservationIgnored private var tarefaDeAbertura: Task<Void, Never>?
    @ObservationIgnored private var terminouDeAbrir = false
    @ObservationIgnored private let ciclo = CicloDeVidaDeModelos()
    @ObservationIgnored private let diarizador: GerenciadorDeModelosDeDiarizacao
    @ObservationIgnored private var observadorDeMemoria: (any NSObjectProtocol)?

    init(ambiente: AmbienteOmuIOS = .atual(), transporteDoRelogio: (any TransporteDoRelogio)? = nil) {
        self.ambiente = ambiente
        try? FileManager.default.createDirectory(at: ambiente.raiz, withIntermediateDirectories: true)
        let armazenamento = Armazenamento(raiz: ambiente.raiz)
        let modelos = ModelosIOS(armazenamento: armazenamento, defaults: ambiente.defaults, ciclo: ciclo)
        let diarizador = GerenciadorDeModelosDeDiarizacao.embutido()

        self.armazenamento = armazenamento
        self.modelos = modelos
        self.diarizador = diarizador
        pastas = PastasIOS(padroes: ambiente.defaults)
        equipes = EquipesIOS(defaults: ambiente.defaults)
        icloud = ICloudPessoalIOS(ambiente: ambiente, armazenamento: armazenamento)
        let biblioteca = BibliotecaIOS(armazenamento: armazenamento, icloud: icloud, pastas: pastas, avisos: avisos)
        let processador = ProcessadorIOS(defaults: ambiente.defaults, modelos: modelos) { repositorio in
            #if DEBUG
            if ambiente.emTeste {
                return PipelineIOS.simulado(repositorio: repositorio, armazenamento: armazenamento)
            }
            #endif
            return PipelineIOS.real(
                repositorio: repositorio, armazenamento: armazenamento,
                modelos: modelos, diarizador: diarizador
            )
        }
        self.biblioteca = biblioteca
        self.processador = processador
        relogio = RelogioIOS(
            ambiente: ambiente,
            armazenamento: armazenamento,
            icloud: icloud,
            biblioteca: biblioteca,
            processador: processador,
            transporte: transporteDoRelogio
        )
        gravador = GravadorIOS(defaults: ambiente.defaults) {
            #if DEBUG
            if ambiente.gravadorSimulado { return SessaoSimuladaIOS(armazenamento: armazenamento) }
            #endif
            return SessaoGravacao(armazenamento: armazenamento)
        }
        ligarPecas()
    }

    isolated deinit {
        if let observadorDeMemoria { NotificationCenter.default.removeObserver(observadorDeMemoria) }
    }

    private func ligarPecas() {
        biblioteca.aoChegarConversa = { [weak self] id in self?.processador.transcrever(id) }
        biblioteca.aoApagar = { [weak self] id in
            self?.processador.esquecer(id)
            self?.relogio.mudou(id)
        }
        biblioteca.aoRenomear = { [weak self] id in self?.relogio.mudou(id) }
        biblioteca.aoRestaurar = { [weak self] id in self?.relogio.restaurada(id) }
        biblioteca.gravadorCuidaDe = { [weak self] id in self?.gravador.cuidaDe(id) ?? false }
        processador.aoMudar = { [weak self] id in
            await self?.biblioteca.atualizar(id)
            self?.relogio.mudou(id)
        }
        processador.aoMudarSituacao = { [weak self] id in self?.relogio.mudou(id) }
        relogio.abrirSeNecessario = { [weak self] in
            guard let self else { return false }
            await abrir()
            return abertura == .pronta
        }
        modelos.aoFicarPronto = { [weak self] in self?.processador.retomarQuemEsperava() }
        icloud.aoMudarDeFora = { [weak self] in await self?.relerDeFora() }

        observadorDeMemoria = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                await self?.diarizador.descarregar()
                await self?.modelos.motoresLocais.descarregarTudo()
            }
        }
    }

    // MARK: - Abertura

    /// Abre o banco e lê a lista: o mínimo para a tela aparecer pronta. O
    /// resto vem em `terminarDeAbrir()`.
    func abrir() async {
        guard abertura != .pronta else { return }
        if let tarefaDeAbertura {
            await tarefaDeAbertura.value
            return
        }
        // O relógio pode pedir a biblioteca enquanto a tela a abre: é uma abertura só.
        let tarefa = Task {
            abertura = .abrindo
            do {
                let repositorio = try await abrirBanco()
                biblioteca.conectar(repositorio)
                processador.conectar(repositorio)
                relogio.conectar(repositorio)
                await biblioteca.carregar()
                self.repositorio = repositorio
                abertura = .pronta
            } catch {
                abertura = .falhou(error.localizedDescription)
            }
        }
        tarefaDeAbertura = tarefa
        await tarefa.value
        tarefaDeAbertura = nil
    }

    /// Para quem chega antes de a biblioteca estar pronta (um áudio aberto a
    /// partir de outro app). `false` se ela não abriu.
    func esperarAbertura() async -> Bool {
        while abertura == .abrindo {
            try? await Task.sleep(for: .milliseconds(50))
            if Task.isCancelled { return false }
        }
        return abertura == .pronta
    }

    private func abrirBanco() async throws -> SwiftDataRepository {
        if ambiente.atrasoDaAbertura > 0 {
            try? await Task.sleep(for: .seconds(ambiente.atrasoDaAbertura))
        }
        if ambiente.falhaAoAbrir { throw CocoaError(.fileReadCorruptFile) }
        let nome = ambiente.nomeDoBanco
        let container = ambiente.containerDoICloud
        // Abrir o banco lê o disco e pode migrar: fora da main, para a
        // animação de abertura não engasgar.
        let repositorio = try await Task.detached(priority: .userInitiated) {
            SwiftDataRepository(
                modelContainer: try SwiftDataRepository.containerLocal(nome: nome, containerDoICloud: container)
            )
        }.value
        #if DEBUG
        if let semente = ambiente.semente {
            try await SementesDeConversas.plantar(
                semente, em: repositorio, armazenamento: armazenamento,
                espaco: icloud.espaco, defaults: ambiente.defaults
            )
            pastas.recarregar()
        }
        #endif
        return repositorio
    }

    /// O que não precisa segurar a abertura: iCloud, equipes, a gravação que
    /// ficou pela metade e as transcrições pendentes. A interface chama
    /// quando a animação termina, para uma coisa não engasgar a outra.
    func terminarDeAbrir() async {
        guard let repositorio, !terminouDeAbrir else { return }
        terminouDeAbrir = true
        await ciclo.iniciarMonitoramento()
        await ciclo.registrar(diarizador)
        icloud.observar()
        if await icloud.combinarEspaco(com: repositorio) { await biblioteca.carregar() }
        await biblioteca.recuperarGravacoes(de: ambiente.defaults)
        await retomarTranscricoes()
        await biblioteca.expurgarVencidas()
        await biblioteca.removerAudiosDoICloud()
        await relogio.receber()
        relogio.conferirTodas()
        await equipes.atualizar()
    }

    /// Outro aparelho pode ter mudado, apagado ou acabado de anunciar o espaço
    /// comum.
    private func relerDeFora() async {
        guard let repositorio else { return }
        _ = await icloud.combinarEspaco(com: repositorio)
        await biblioteca.recarregarPorMudancaDeFora()
        processador.manterSomente(Set(biblioteca.cartoes.map(\.id)))
        relogio.conferirTodas()
    }

    /// Ao voltar para o app: o que mudou em outros aparelhos e o que ficou
    /// pela metade quando o iOS o suspendeu.
    func voltarAoPrimeiroPlano() async {
        gravador.emPrimeiroPlano = true
        guard terminouDeAbrir else { return }
        processador.retomarQuemEsperava()
        processador.voltarAoPrimeiroPlano()
        modelos.atualizar()
        // A pessoal primeiro, esteja a pessoa numa equipe ou não: ela também
        // andou enquanto o app dormia.
        await relerDeFora()
        if emEquipe { await equipes.atualizar() }
        await relogio.receber()
        await biblioteca.expurgarVencidas()
        await biblioteca.removerAudiosDoICloud()
    }

    func irParaSegundoPlano() {
        gravador.emPrimeiroPlano = false
    }

    /// Puxar para atualizar.
    func atualizar() async {
        modelos.atualizar()
        if equipes.espacoAtivo != nil {
            await equipes.atualizar()
        } else {
            await relerDeFora()
        }
    }

    private func retomarTranscricoes() async {
        let cartoes = biblioteca.cartoes
        let arquivos = cartoes.map { $0.semTranscricao(espaco: icloud.espaco) }
        let armazenamento = armazenamento
        let comAudio = await Task.detached {
            Set(arquivos.filter { SincronizadorDeAudioNoICloud.audioPresente($0, em: armazenamento) }.map(\.id))
        }.value
        processador.retomar(
            semTranscricao: cartoes.filter { !$0.foiTranscrita && !$0.semAudio }.map(\.id),
            comAudio: comAudio, vivas: Set(cartoes.map(\.id))
        )
    }

    // MARK: - Espaços

    var emEquipe: Bool { equipes.espacoAtivo != nil }

    /// Conversas do espaço ativo: as pessoais ou as baixadas da equipe.
    var cartoesVisiveis: [CartaoDaConversa] {
        emEquipe ? equipes.cartoes : biblioteca.cartoes
    }

    func cartao(_ id: ArquivoID) -> CartaoDaConversa? {
        biblioteca.cartao(id) ?? equipes.cartoes.first { $0.id == id }
    }

    /// Conversa da equipe é da equipe: no iPhone, só leitura.
    func podeEditar(_ id: ArquivoID) -> Bool {
        biblioteca.cartao(id) != nil
    }

    /// A conversa inteira, da biblioteca ou da equipe.
    func abrirConversa(_ id: ArquivoID) async throws -> Arquivo? {
        if let daEquipe = equipes.conversasDaEquipe.first(where: { $0.id == id }) { return daEquipe }
        return try await biblioteca.abrir(id)
    }

    func buscar(_ termo: String) async throws -> [AchadoDaBusca] {
        guard emEquipe else { return try await biblioteca.buscar(termo) }
        let conversas = equipes.conversasDaEquipe
        return await Task.detached { BuscaDeConversas.buscar(termo: termo, em: conversas) }.value
    }

    // MARK: - Situação

    /// Os modelos de separação de vozes vêm no app.
    var separaVozes: Bool { diarizador.disponivel }

    func situacao(de cartao: CartaoDaConversa) -> SituacaoDaConversa {
        if let fase = processador.fases[cartao.id] { return .trabalhando(fase) }
        if let falha = processador.falhas[cartao.id] { return .falhou(falha) }
        if cartao.temResumo { return .pronta }
        if cartao.temTranscricao { return .semResumo }
        if cartao.foiTranscrita { return .semFala }
        return .esperando
    }

    /// Transcrição ou download em andamento, para a pílula acima da barra.
    var atividade: String? {
        if let fase = processador.faseEmDestaque { return fase.texto }
        if modelos.baixando { return "Baixando o Whisper: \(Int((modelos.progresso * 100).rounded()))%" }
        return nil
    }

    // MARK: - Reprodução

    /// A conversa aberta, que pode estar tocando ou sendo lida em voz alta.
    @ObservationIgnored weak var fonteDeSom: (any FazSom)?

    /// Para quem precisa de silêncio: começar a gravar ou trocar de aba.
    func calar() {
        fonteDeSom?.calar()
    }

    // MARK: - Gravação

    /// Descartar não destrói: a gravação vai para a lixeira, com Desfazer.
    /// Só some de vez o que é curto demais para ser uma conversa.
    func descartarGravacao() async {
        gravador.marcarDescarte()
        guard let gravacao = await gravador.concluir() else {
            avisos.mostrar("Gravação descartada", simbolo: "trash.fill")
            return
        }
        var guardada = false
        if gravacao.partesPorJuntar {
            biblioteca.avisarPartesSoltas(defaults: ambiente.defaults)
        } else {
            guardada = await biblioteca.guardarNaLixeira(gravacao)
        }
        gravador.terminouDeSalvar(gravacao.id, deuCerto: guardada)
    }

    /// Fecha a gravação e a transforma em conversa. Devolve o id para a
    /// interface poder levar a pessoa até ela.
    @discardableResult
    func concluirGravacao() async -> ArquivoID? {
        guard let gravacao = await gravador.concluir() else {
            avisos.mostrar("Gravação curta demais para guardar", simbolo: "waveform.slash")
            return nil
        }
        var id: ArquivoID?
        if gravacao.partesPorJuntar {
            biblioteca.avisarPartesSoltas(defaults: ambiente.defaults)
        } else {
            id = await biblioteca.guardar(gravacao)
        }
        gravador.terminouDeSalvar(gravacao.id, deuCerto: id != nil)
        return id
    }
}
