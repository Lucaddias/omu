import Foundation
import Observation
import PapagaioCore
import Speech
import Synchronization
import UIKit

/// Fila de transcrição e resumo. Uma conversa por vez: duas transcrições em
/// paralelo disputam memória e terminam depois do que terminariam em fila.
@MainActor
@Observable
final class ProcessadorIOS {
    typealias FabricaDePipeline = @MainActor (SwiftDataRepository) -> PipelineDeArquivo

    private struct Pedido: Codable {
        let id: ArquivoID
        /// Também vira `true` no meio do caminho, quando a transcrição já está
        /// salva: se o app fechar aí, só o resumo é refeito.
        var somenteResumo: Bool
    }

    /// Conversas na fila ou em andamento.
    private(set) var fases: [ArquivoID: FaseDoProcessamento] = [:]
    private(set) var falhas: [ArquivoID: FalhaDoProcessamento]
    /// O tempo que o iOS deu acabou com trabalho por fazer: só volta com o app aberto.
    private(set) var pausadoEmSegundoPlano = false

    /// Pede o resumo à nuvem privada logo depois de transcrever. Desligado
    /// por padrão: o resumo sai do aparelho e gasta um limite diário.
    var resumirSozinho: Bool {
        didSet { defaults.set(resumirSozinho, forKey: Self.chaveDoResumo) }
    }

    /// A conversa mudou no banco: a lista e o detalhe precisam reler.
    @ObservationIgnored var aoMudar: @MainActor (ArquivoID) async -> Void = { _ in }
    /// Entrou na fila, começou, parou ou falhou. O texto pode ser o mesmo.
    @ObservationIgnored var aoMudarSituacao: @MainActor (ArquivoID) -> Void = { _ in }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let modelos: ModelosIOS
    @ObservationIgnored private let criarPipeline: FabricaDePipeline
    @ObservationIgnored private var repositorio: SwiftDataRepository?
    @ObservationIgnored private var fila: [Pedido] = []
    /// Os pedidos que o app deixou pela metade quando foi fechado. Ficam no
    /// disco até `retomar`, mesmo que algo novo entre na fila antes.
    @ObservationIgnored private var daUltimaVez: [Pedido]
    @ObservationIgnored private var atual: (numero: Int, pedido: Pedido, tarefa: Task<Void, Never>)?
    @ObservationIgnored private var execucoes = 0
    @ObservationIgnored private var tentativas: [ArquivoID: Int]
    @ObservationIgnored private var folego: UIBackgroundTaskIdentifier = .invalid

    private static let chaveDoResumo = "omu.ios.resumirSozinho"
    private static let chaveDasFalhas = "omu.ios.falhasDeProcessamento"
    private static let chaveDasTentativas = "omu.ios.tentativasDeProcessamento"
    private static let chaveDaFila = "omu.ios.filaDeProcessamento"
    /// Quem começou duas vezes e não terminou provavelmente derruba o app.
    /// Insistir a cada abertura prenderia a pessoa num ciclo.
    private static let tentativasMaximas = 2

    init(defaults: UserDefaults, modelos: ModelosIOS, criarPipeline: @escaping FabricaDePipeline) {
        self.defaults = defaults
        self.modelos = modelos
        self.criarPipeline = criarPipeline
        resumirSozinho = defaults.bool(forKey: Self.chaveDoResumo)
        falhas = Self.ler(Self.chaveDasFalhas, em: defaults)
        tentativas = Self.ler(Self.chaveDasTentativas, em: defaults)
        daUltimaVez = defaults.data(forKey: Self.chaveDaFila)
            .flatMap { try? JSONDecoder().decode([Pedido].self, from: $0) } ?? []
    }

    func conectar(_ repositorio: SwiftDataRepository) {
        self.repositorio = repositorio
    }

    var ocupado: Bool { !fases.isEmpty }

    /// A etapa mais avançada em andamento, para a pílula acima da barra.
    var faseEmDestaque: FaseDoProcessamento? {
        if let atual, let fase = fases[atual.pedido.id] { return fase }
        return fases.values.first
    }

    // MARK: - Pedidos

    func transcrever(_ id: ArquivoID) {
        tentativas[id] = nil
        pedir(Pedido(id: id, somenteResumo: false))
    }

    func resumir(_ id: ArquivoID) {
        tentativas[id] = nil
        pedir(Pedido(id: id, somenteResumo: true))
    }

    private func pedir(_ pedido: Pedido) {
        definirFalha(nil, de: pedido.id)
        if atual?.pedido.id == pedido.id { cancelarAtual() }
        fila.removeAll { $0.id == pedido.id }
        daUltimaVez.removeAll { $0.id == pedido.id }

        modelos.atualizar()
        guard pedido.somenteResumo || modelos.pronto else {
            fases[pedido.id] = nil
            gravarFila()
            definirFalha(.faltaModelo, de: pedido.id)
            // Pode ter parado a que estava em andamento: a próxima não espera.
            andar()
            return
        }
        enfileirar(pedido)
        andar()
    }

    private func enfileirar(_ pedido: Pedido) {
        fila.append(pedido)
        fases[pedido.id] = .naFila
        gravarFila()
        aoMudarSituacao(pedido.id)
    }

    /// Conversa apagada: para o que estiver fazendo com ela e esquece tudo.
    func esquecer(_ id: ArquivoID) {
        fila.removeAll { $0.id == id }
        daUltimaVez.removeAll { $0.id == id }
        fases[id] = nil
        if atual?.pedido.id == id { cancelarAtual() }
        definirFalha(nil, de: id)
        tentativas[id] = nil
        gravarTentativas()
        gravarFila()
        andar()
    }

    /// Larga o que foi apagado em outro aparelho.
    func manterSomente(_ vivas: Set<ArquivoID>) {
        for id in fases.keys where !vivas.contains(id) { esquecer(id) }
    }

    /// Recomeça o que o app deixou pela metade quando foi fechado: primeiro o
    /// que já estava pedido, depois o que nunca foi transcrito.
    /// `comAudio`: conversas com o áudio neste aparelho.
    func retomar(semTranscricao: [ArquivoID], comAudio: Set<ArquivoID>, vivas: Set<ArquivoID>) {
        let pedidos = daUltimaVez.filter { vivas.contains($0.id) && ($0.somenteResumo || comAudio.contains($0.id)) }
        daUltimaVez = []
        let jaPedidas = Set(pedidos.map(\.id))
        let novos = semTranscricao
            .filter { comAudio.contains($0) && !jaPedidas.contains($0) }
            .map { Pedido(id: $0, somenteResumo: false) }
        for pedido in pedidos + novos where fases[pedido.id] == nil && falhas[pedido.id] == nil {
            guard tentativas[pedido.id, default: 0] < Self.tentativasMaximas else {
                definirFalha(
                    pedido.somenteResumo
                        ? .resumo("O app fechou antes de o resumo ficar pronto. A transcrição está salva.")
                        : .outra("O app fechou enquanto transcrevia esta conversa. O áudio está salvo."),
                    de: pedido.id
                )
                continue
            }
            enfileirar(pedido)
        }
        gravarFila()
        andar()
    }

    /// O impedimento pode ter acabado: o modelo chegou, a pessoa trocou quem
    /// transcreve ou voltou dos Ajustes com a permissão. Quem parou por isso
    /// tenta de novo sozinho.
    func retomarQuemEsperava() {
        let comWhisper = modelos.motor == .whisper && modelos.pronto
        for (id, falha) in falhas {
            let resolvido = switch falha {
            case .faltaModelo: modelos.pronto
            case .idiomaIndisponivel: comWhisper
            case .semPermissaoDeFala: comWhisper || SFSpeechRecognizer.authorizationStatus() == .authorized
            case .audioAusente, .resumo, .outra: false
            }
            if resolvido { transcrever(id) }
        }
    }

    // MARK: - Execução

    private func andar() {
        guard atual == nil, repositorio != nil else { return }
        guard !fila.isEmpty else {
            soltarFolego()
            return
        }
        let pedido = fila.removeFirst()
        pausadoEmSegundoPlano = false
        pedirFolego()
        execucoes += 1
        let numero = execucoes
        let tarefa = Task { [weak self] in
            await self?.executar(pedido, numero: numero)
            guard let self, self.atual?.numero == numero, !Task.isCancelled else { return }
            self.atual = nil
            self.gravarFila()
            self.andar()
        }
        atual = (numero, pedido, tarefa)
        gravarFila()
    }

    private func executar(_ pedido: Pedido, numero: Int) async {
        guard let repositorio else { return }
        let id = pedido.id
        // Um pedido de outra abertura não passou por `pedir`.
        guard pedido.somenteResumo || modelos.pronto else { return encerrar(id, falha: .faltaModelo) }
        fases[id] = pedido.somenteResumo ? .resumindo : .transcrevendo
        aoMudarSituacao(id)
        tentativas[id, default: 0] += 1
        gravarTentativas()
        let chegouAoResumo = Marco()
        if pedido.somenteResumo { chegouAoResumo.passar() }

        do {
            guard let arquivo = try await repositorio.buscarCompleto(id: id) else {
                throw ErroDaBiblioteca.conversaInexistente
            }
            try Task.checkCancellation()
            let pipeline = criarPipeline(repositorio)
            let anunciar = anunciar(id, numero: numero, passou: chegouAoResumo)
            if pedido.somenteResumo {
                try await pipeline.resumirExistente(arquivo, aoProgredir: anunciar)
            } else {
                try await pipeline.processar(
                    arquivo,
                    gerarResumoAutomatico: resumirSozinho && NuvemPrivada.disponibilidade == .disponivel,
                    aoProgredir: anunciar
                )
            }
            try Task.checkCancellation()
            // Antes de tirar da fila, para o cartão não passar por "ainda sem
            // transcrição" no caminho.
            await aoMudar(id)
            try Task.checkCancellation()
            encerrar(id, falha: nil)
        } catch is CancellationError where Task.isCancelled {
            // Quem cancelou já arrumou o estado.
        } catch ErroDaBiblioteca.conversaInexistente {
            // Apagada para sempre em outro aparelho: não há falha a mostrar.
            guard !Task.isCancelled else { return }
            await aoMudar(id)
            encerrar(id, falha: nil)
        } catch {
            guard !Task.isCancelled else { return }
            await tratar(error, em: id, noResumo: chegouAoResumo.passou)
        }
    }

    /// O pipeline salva a transcrição antes de resumir. Se ele chegou ao
    /// resumo, a falha é só do resumo. Ter transcrição não basta para saber:
    /// pode ser a antiga, de quem pediu para transcrever de novo.
    private func tratar(_ erro: any Error, em id: ArquivoID, noResumo: Bool) async {
        if noResumo {
            let motivo = (erro as? ErroDaNuvemPrivada)?.description ?? erro.localizedDescription
            await aoMudar(id)
            guard !Task.isCancelled else { return }
            encerrar(id, falha: .resumo(motivo))
        } else {
            encerrar(id, falha: FalhaDoProcessamento(erro))
        }
    }

    /// Escrito na hora, na thread do pipeline: a tela só sabe da etapa um
    /// instante depois, e o erro pode chegar antes dela.
    private final class Marco: Sendable {
        private let valor = Mutex(false)
        var passou: Bool { valor.withLock { $0 } }
        func passar() { valor.withLock { $0 = true } }
    }

    /// `numero`: uma execução cancelada ainda pode falar, e não é da nova.
    private func anunciar(
        _ id: ArquivoID, numero: Int, passou resumo: Marco
    ) -> @Sendable (PipelineDeArquivo.Fase) -> Void {
        { [weak self] fase in
            if fase == .resumindo { resumo.passar() }
            Task { @MainActor [weak self] in
                guard let self, self.atual?.numero == numero, self.fases[id] != nil else { return }
                self.fases[id] = FaseDoProcessamento(fase)
                self.aoMudarSituacao(id)
                if fase == .resumindo, self.atual?.pedido.somenteResumo == false {
                    self.atual?.pedido.somenteResumo = true
                    self.gravarFila()
                }
            }
        }
    }

    private func encerrar(_ id: ArquivoID, falha: FalhaDoProcessamento?) {
        fases[id] = nil
        tentativas[id] = nil
        gravarTentativas()
        definirFalha(falha, de: id)
        aoMudarSituacao(id)
    }

    private func cancelarAtual() {
        atual?.tarefa.cancel()
        atual = nil
    }

    // MARK: - Segundo plano

    /// Ao sair do app, o iOS ainda dá alguns segundos. Costumam bastar para
    /// uma conversa curta; se acabarem, o pedido volta para a fila.
    private func pedirFolego() {
        guard folego == .invalid else { return }
        folego = UIApplication.shared.beginBackgroundTask(withName: "Transcrição") { [weak self] in
            MainActor.assumeIsolated { self?.perderFolego() }
        }
    }

    /// À vista dos testes: o iOS chama isto quando o tempo acaba.
    func perderFolego() {
        if let atual {
            cancelarAtual()
            tentativas[atual.pedido.id] = nil
            gravarTentativas()
            fila.insert(atual.pedido, at: 0)
            fases[atual.pedido.id] = .naFila
        }
        pausadoEmSegundoPlano = !fila.isEmpty
        for pedido in fila { aoMudarSituacao(pedido.id) }
        soltarFolego()
    }

    private func soltarFolego() {
        guard folego != .invalid else { return }
        UIApplication.shared.endBackgroundTask(folego)
        folego = .invalid
    }

    /// De volta ao app: continua de onde o iOS interrompeu.
    func voltarAoPrimeiroPlano() {
        pausadoEmSegundoPlano = false
        andar()
    }

    // MARK: - Memória entre aberturas

    private func definirFalha(_ falha: FalhaDoProcessamento?, de id: ArquivoID) {
        guard falhas[id] != falha else { return }
        falhas[id] = falha
        Self.gravar(falhas, em: Self.chaveDasFalhas, defaults)
        aoMudarSituacao(id)
    }

    private func gravarTentativas() {
        Self.gravar(tentativas, em: Self.chaveDasTentativas, defaults)
    }

    /// O pedido em andamento vai junto: é o que mais se perderia.
    private func gravarFila() {
        let pedidos = daUltimaVez + (atual.map { [$0.pedido] } ?? []) + fila
        guard !pedidos.isEmpty else { return defaults.removeObject(forKey: Self.chaveDaFila) }
        guard let dados = try? JSONEncoder().encode(pedidos) else { return }
        defaults.set(dados, forKey: Self.chaveDaFila)
    }

    private static func ler<Valor: Decodable>(_ chave: String, em defaults: UserDefaults) -> [ArquivoID: Valor] {
        guard let dados = defaults.data(forKey: chave),
              let mapa = try? JSONDecoder().decode([String: Valor].self, from: dados)
        else { return [:] }
        return mapa.reduce(into: [:]) { resultado, par in
            guard let uuid = UUID(uuidString: par.key) else { return }
            resultado[ArquivoID(rawValue: uuid)] = par.value
        }
    }

    private static func gravar<Valor: Encodable>(
        _ mapa: [ArquivoID: Valor], em chave: String, _ defaults: UserDefaults
    ) {
        guard !mapa.isEmpty else {
            defaults.removeObject(forKey: chave)
            return
        }
        let comTexto = Dictionary(uniqueKeysWithValues: mapa.map { ($0.key.rawValue.uuidString, $0.value) })
        guard let dados = try? JSONEncoder().encode(comTexto) else { return }
        defaults.set(dados, forKey: chave)
    }
}
