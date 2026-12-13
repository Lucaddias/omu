import CoreData
import Foundation
import Observation
import os
import PapagaioCore
import SwiftData
import UIKit

/// Estado de processamento de uma conversa no iOS.
enum FaseDeProcessamentoIOS: Equatable, Sendable {
    case naFila
    case transcrevendo
    case diarizando
    case resolvendoFalantes
    case resumindo
    case salvando
    case concluido
    case transcritoSemResumo(motivo: String)
    case falha(String)

    var estaAtiva: Bool {
        switch self {
        case .naFila, .transcrevendo, .diarizando, .resolvendoFalantes, .resumindo, .salvando:
            true
        case .concluido, .transcritoSemResumo, .falha:
            false
        }
    }

    var rotuloCurto: String {
        switch self {
        case .naFila: "Na fila…"
        case .transcrevendo: "Transcrevendo…"
        case .diarizando: "Distinguindo falantes…"
        case .resolvendoFalantes: "Resolvendo falantes…"
        case .resumindo: "Resumindo…"
        case .salvando: "Salvando…"
        case .concluido: "Transcrito e resumido"
        case .transcritoSemResumo: "Transcrito sem resumo"
        case .falha: "Falha no processamento"
        }
    }

    var simbolo: String {
        switch self {
        case .naFila: "clock"
        case .transcrevendo: "waveform"
        case .diarizando, .resolvendoFalantes: "person.2.wave.2"
        case .resumindo: "sparkles"
        case .salvando: "externaldrive.badge.checkmark"
        case .concluido: "checkmark.circle.fill"
        case .transcritoSemResumo: "text.alignleft"
        case .falha: "exclamationmark.triangle.fill"
        }
    }

    var estilo: EstiloDeSeloIOS {
        switch self {
        case .naFila, .transcrevendo, .diarizando, .resolvendoFalantes, .resumindo, .salvando:
            .destaque
        case .concluido:
            .sucesso
        case .transcritoSemResumo:
            .aviso
        case .falha:
            .perigo
        }
    }

    static func de(_ fase: PipelineDeArquivo.Fase) -> FaseDeProcessamentoIOS {
        switch fase {
        case .transcrevendo: .transcrevendo
        case .diarizando: .diarizando
        case .resolvendoFalantes: .resolvendoFalantes
        case .traduzindo: .resumindo
        case .resumindo: .resumindo
        case .salvando: .salvando
        }
    }
}

/// Estado principal do Ōmu no iOS, reutilizando 100% do `PapagaioCore`.
@MainActor
@Observable
final class OmuIOSStore {
    // MARK: - Constantes

    var motor: MotorDeTranscricao = .escolhido() {
        didSet {
            motor.guardar()
            erroDownload = nil
            atualizarEstadoDoModelo()
        }
    }
    var modelo: ModeloWhisper = .escolhido() {
        didSet {
            modelo.guardar()
            erroDownload = nil
            atualizarEstadoDoModelo()
        }
    }
    var tamanhoWhisperTexto: String {
        ByteCountFormatter.string(fromByteCount: modelo.peso.bytes, countStyle: .file)
    }
    var identificadorTranscricao: String {
        motor == .apple ? TranscricaoApple.identificador : WhisperEngine.identificador
    }
    private(set) var previa = ""
    let identificadorResumo = NuvemPrivadaEngine.identificador

    // MARK: - Dependências do núcleo

    let armazenamento: Armazenamento
    private let downloadDeModelos: DownloadDeModelos
    private let cicloDeVida: CicloDeVidaDeModelos
    private let motoresLocais: MotoresLocais
    private let diarizador: GerenciadorDeModelosDeDiarizacao
    private var espacoPessoal: EspacoID
    private var repositorio: SwiftDataRepository?

    // MARK: - iCloud pessoal

    /// Mesmo container das equipes do Mac: a biblioteca pessoal é espelhada
    /// no banco privado e o áudio sobe à parte, baixado só ao abrir.
    static let containerDoICloud = "iCloud.com.papagaio.Papagaio"
    private static let chaveDoEspacoPessoal = "omu.ios.espacoPessoal"
    private static let logger = Logger(subsystem: "com.papagaio.Papagaio", category: "icloud")
    private let audioNoICloud: SincronizadorDeAudioNoICloud
    /// Conversas cujo áudio está vindo do iCloud agora.
    private(set) var baixandoAudioDoICloud: Set<ArquivoID> = []
    @ObservationIgnored private var tarefaDeEnvioDeAudio: Task<Void, Never>?
    @ObservationIgnored private var recargaPorMudancaRemota: Task<Void, Never>?
    @ObservationIgnored private var observadorDeMudancasRemotas: (any NSObjectProtocol)?

    // MARK: - Estado do modelo Whisper

    private(set) var whisperBaixado = false
    private(set) var baixandoModelo = false
    private(set) var progressoDownload: Double = 0
    private(set) var bytesBaixados: Int64 = 0
    private(set) var bytesTotais: Int64 = Pesos.whisper.bytes
    private(set) var erroDownload: String?
    private(set) var resultadoPreflight: ResultadoPreflight = .pesosFaltando([Pesos.whisper])

    // MARK: - Biblioteca e processamento

    private(set) var arquivos: [Arquivo] = []
    private(set) var carregandoBiblioteca = false
    private(set) var estadosDeProcessamento: [UUID: FaseDeProcessamentoIOS] = [:]
    var erroGeral: String?

    // MARK: - Gravação

    private(set) var gravando = false
    private(set) var pausado = false
    private(set) var tempoDecorrido: TimeInterval = 0
    private(set) var nivelAtualMicrofone: Float = 0
    private(set) var niveisWaveform: [Float] = Array(repeating: 0, count: 48)
    var erroGravacao: String?
    var avisoGravacao: String?

    // MARK: - Controle interno de tarefas

    @ObservationIgnored private var inicializado = false
    @ObservationIgnored private var tarefaDownload: Task<Void, Never>?
    @ObservationIgnored private var tokenDownload: UUID?
    @ObservationIgnored private var tarefasProcessamento: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var tokensProcessamento: [UUID: UUID] = [:]
    @ObservationIgnored private var sessaoGravacao: SessaoGravacao?
    @ObservationIgnored private var iniciandoGravacao = false
    @ObservationIgnored private var tarefaMedicaoGravacao: Task<Void, Never>?
    @ObservationIgnored private var observadorDeMemoria: (any NSObjectProtocol)?

    // MARK: - Inicialização

    init() {
        let baseSuporte = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        ).first ?? FileManager.default.temporaryDirectory
        let raiz = baseSuporte.appendingPathComponent(Armazenamento.pastaRaiz, isDirectory: true)
        try? FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)

        self.armazenamento = Armazenamento(raiz: raiz)
        self.downloadDeModelos = DownloadDeModelos(pastaDeModelos: armazenamento.pastaDeModelos)
        self.cicloDeVida = CicloDeVidaDeModelos()
        self.motoresLocais = MotoresLocais(
            pastaDeModelos: armazenamento.pastaDeModelos,
            ciclo: cicloDeVida
        )
        self.diarizador = GerenciadorDeModelosDeDiarizacao.embutido()
        self.espacoPessoal = Self.espacoPessoalPadrao()
        self.audioNoICloud = .padrao(
            armazenamento: armazenamento,
            identificadorDoContainer: Self.containerDoICloud
        )

        atualizarEstadoDoModelo()
        observadorDeMemoria = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.diarizador.descarregar()
                await self.motoresLocais.descarregarTudo()
            }
        }
    }

    isolated deinit {
        if let observadorDeMemoria {
            NotificationCenter.default.removeObserver(observadorDeMemoria)
        }
        if let observadorDeMudancasRemotas {
            NotificationCenter.default.removeObserver(observadorDeMudancasRemotas)
        }
    }

    func inicializar() async {
        guard !inicializado else { return }
        inicializado = true

        await cicloDeVida.iniciarMonitoramento()
        await cicloDeVida.registrar(diarizador)

        do {
            let container = try SwiftDataRepository.containerLocal(
                nome: "Papagaio",
                containerDoICloud: Self.containerDoICloud
            )
            self.repositorio = SwiftDataRepository(modelContainer: container)
        } catch {
            erroGeral = "Não foi possível abrir o banco local: \(error.localizedDescription)"
        }

        atualizarEstadoDoModelo()
        observarMudancasRemotas()
        await carregar()
        await sincronizarComICloud()
    }

    // MARK: - iCloud pessoal

    /// O espelho do iCloud grava no banco o que chegou de outro aparelho; a
    /// lista é recarregada pouco depois, uma vez por rajada.
    private func observarMudancasRemotas() {
        guard observadorDeMudancasRemotas == nil else { return }
        observadorDeMudancasRemotas = NotificationCenter.default.addObserver(
            forName: .NSPersistentStoreRemoteChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in self?.agendarRecargaPorMudancaRemota() }
        }
    }

    private func agendarRecargaPorMudancaRemota() {
        recargaPorMudancaRemota?.cancel()
        recargaPorMudancaRemota = Task { [weak self] in
            try? await Task.sleep(for: .seconds(1.5))
            guard !Task.isCancelled, let self else { return }
            await self.carregar()
        }
    }

    /// Combina com os outros aparelhos da conta qual é o espaço pessoal e
    /// sobe o áudio pendente. Roda ao abrir e ao voltar para o app.
    func sincronizarComICloud() async {
        guard let repositorio else { return }
        let local = espacoPessoal
        switch EspacoPessoalNoICloud.decidir(
            local: local,
            compartilhado: EspacoPessoalNoICloud.lerCompartilhado()
        ) {
        case .manter:
            break
        case .publicar(let espacoPublicado):
            EspacoPessoalNoICloud.publicar(espacoPublicado)
        case .adotar(let comum):
            do {
                try await repositorio.moverArquivos(doEspaco: local, para: comum)
                UserDefaults.standard.set(comum.rawValue.uuidString, forKey: Self.chaveDoEspacoPessoal)
                espacoPessoal = comum
                await carregar()
            } catch {
                Self.logger.error("espaço pessoal do iCloud não adotado: \(error.localizedDescription, privacy: .public)")
            }
        }
        agendarEnvioDeAudioNoICloud()
    }

    /// Sobe em segundo plano o áudio que ainda não está no iCloud.
    func agendarEnvioDeAudioNoICloud() {
        let candidatos = arquivos
        let audioNoICloud = audioNoICloud
        let anterior = tarefaDeEnvioDeAudio
        tarefaDeEnvioDeAudio = Task(priority: .utility) {
            await anterior?.value
            await audioNoICloud.enviarPendentes(candidatos)
        }
    }

    /// Traz do iCloud o áudio de uma conversa gravada em outro aparelho.
    /// `true` quando, ao final, o áudio está aqui.
    @discardableResult
    func baixarAudioDoICloudSeNecessario(_ arquivo: Arquivo) async -> Bool {
        guard !arquivo.semAudio else { return false }
        if SincronizadorDeAudioNoICloud.audioPresente(arquivo, em: armazenamento) { return true }
        guard !baixandoAudioDoICloud.contains(arquivo.id) else { return false }
        baixandoAudioDoICloud.insert(arquivo.id)
        defer { baixandoAudioDoICloud.remove(arquivo.id) }
        do {
            return try await audioNoICloud.baixarSeNecessario(arquivo)
        } catch {
            Self.logger.error("áudio não baixado do iCloud: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    // MARK: - Nuvem privada (Apple Private Cloud Compute)

    var disponibilidadeNuvem: DisponibilidadeDaNuvemPrivada {
        NuvemPrivada.disponibilidade
    }

    var cotaNuvem: CotaDaNuvemPrivada {
        NuvemPrivada.cota
    }

    var diarizacaoDisponivel: Bool {
        diarizador.disponivel
    }

    func abrirOpcoesDeLimiteNuvem() {
        NuvemPrivada.mostrarOpcoesDeLimite()
    }

    // MARK: - Banner de atividade

    var temProcessamentoAtivo: Bool {
        estadosDeProcessamento.values.contains(where: \.estaAtiva)
    }

    var resumoDeAtividadeAtiva: String? {
        if gravando {
            return pausado
                ? "Gravação pausada (\(FormatadorDeTempoIOS.duracao(tempoDecorrido)))"
                : "Gravando agora (\(FormatadorDeTempoIOS.duracao(tempoDecorrido)))"
        }
        if let faseAtiva = estadosDeProcessamento.values.first(where: \.estaAtiva) {
            return faseAtiva.rotuloCurto
        }
        if baixandoModelo {
            let porcentagem = Int((progressoDownload * 100).rounded())
            return "Baixando Whisper (\(porcentagem)%)"
        }
        return nil
    }

    // MARK: - Modelo Whisper opcional

    func atualizarEstadoDoModelo() {
        let preflight = Preflight(pastaDeModelos: armazenamento.pastaDeModelos)
        resultadoPreflight = motor == .apple
            ? preflight.avaliar(pesos: [], ramMinima: 0)
            : preflight.avaliar(pesos: [modelo.peso], ramMinima: Preflight.ramMinima(para: .nuvemPrivada))
        whisperBaixado = preflight.pesoValido(Pesos.whisper, verificarChecksum: false)
        if whisperBaixado {
            progressoDownload = 1
            bytesBaixados = Pesos.whisper.bytes
            bytesTotais = Pesos.whisper.bytes
        } else if !baixandoModelo {
            progressoDownload = 0
            bytesBaixados = 0
            bytesTotais = Pesos.whisper.bytes
        }
    }

    func baixarWhisper() {
        guard motor == .whisper, !baixandoModelo else { return }
        atualizarEstadoDoModelo()
        guard !whisperBaixado else { return }

        if resultadoPreflight.bloqueia {
            erroDownload = resultadoPreflight.mensagem
            return
        }

        erroDownload = nil
        baixandoModelo = true
        progressoDownload = 0
        bytesBaixados = 0
        bytesTotais = Pesos.whisper.bytes

        let peso = modelo.peso
        let baixador = downloadDeModelos
        let token = UUID()
        tokenDownload = token
        tarefaDownload = Task { [weak self] in
            defer {
                if let self, self.tokenDownload == token {
                    self.tokenDownload = nil
                    self.tarefaDownload = nil
                }
            }

            do {
                let parciais = await baixador.bytesParciais(de: peso)
                guard self?.tokenDownload == token else { return }
                if parciais > 0 {
                    self?.bytesBaixados = parciais
                    self?.progressoDownload = min(
                        1,
                        Double(parciais) / Double(peso.bytes)
                    )
                }

                _ = try await baixador.baixar(peso) { [weak self] progresso in
                    Task { @MainActor [weak self] in
                        guard let self, self.tokenDownload == token else { return }
                        self.bytesBaixados = progresso.bytesRecebidos
                        self.bytesTotais = progresso.bytesTotais
                        self.progressoDownload = progresso.fracao
                    }
                }

                guard let self, self.tokenDownload == token else { return }
                self.baixandoModelo = false
                self.erroDownload = nil
                self.atualizarEstadoDoModelo()
                self.processarPendentesSePronto()
            } catch is CancellationError {
                guard let self, self.tokenDownload == token else { return }
                self.baixandoModelo = false
                self.atualizarEstadoDoModelo()
            } catch {
                guard let self, self.tokenDownload == token else { return }
                self.baixandoModelo = false
                self.erroDownload = error.localizedDescription
                self.atualizarEstadoDoModelo()
            }
        }
    }

    func cancelarDownload() {
        tokenDownload = nil
        tarefaDownload?.cancel()
        tarefaDownload = nil
        baixandoModelo = false
        atualizarEstadoDoModelo()
    }

    func removerWhisper() async {
        guard !temProcessamentoAtivo, !gravando else { return }
        let destino = armazenamento.pastaDeModelos.appendingPathComponent(modelo.peso.nomeArquivo)
        cancelarDownload()
        await motoresLocais.descarregarTranscricao()
        let parcial = destino.appendingPathExtension("parcial")
        try? FileManager.default.removeItem(at: destino)
        try? FileManager.default.removeItem(at: parcial)
        erroDownload = nil
        atualizarEstadoDoModelo()
    }

    // MARK: - Biblioteca

    func carregar() async {
        guard let repositorio else { return }
        carregandoBiblioteca = true
        defer { carregandoBiblioteca = false }

        do {
            let lista = try await repositorio.listarParaBiblioteca(espaco: espacoPessoal)
            arquivos = lista.sorted { $0.entradaNaBiblioteca > $1.entradaNaBiblioteca }
            agendarEnvioDeAudioNoICloud()
        } catch {
            erroGeral = "Não foi possível carregar as conversas: \(error.localizedDescription)"
        }
    }

    func carregarCompleto(id: ArquivoID) async -> Arquivo? {
        guard let repositorio else { return nil }
        do {
            if let completo = try await repositorio.buscarCompleto(id: id) {
                atualizarItemEmMemoria(completo)
                return completo
            }
        } catch {
            erroGeral = "Não foi possível abrir a conversa: \(error.localizedDescription)"
        }
        return arquivos.first { $0.id == id }
    }

    func apagar(_ arquivo: Arquivo) async {
        tokensProcessamento[arquivo.id.rawValue] = nil
        tarefasProcessamento[arquivo.id.rawValue]?.cancel()
        tarefasProcessamento[arquivo.id.rawValue] = nil
        estadosDeProcessamento[arquivo.id.rawValue] = nil

        guard let repositorio else { return }
        do {
            try await repositorio.moverParaLixeira(arquivo.id)
            try await repositorio.apagar(arquivo.id, em: armazenamento)
            arquivos.removeAll { $0.id == arquivo.id }
            let audioNoICloud = audioNoICloud
            Task { await audioNoICloud.remover(arquivo.id) }
        } catch {
            erroGeral = "Não foi possível apagar a conversa: \(error.localizedDescription)"
        }
    }

    @discardableResult
    func importarAudio(de url: URL, tituloPersonalizado: String? = nil) async -> Arquivo? {
        guard let repositorio else {
            erroGeral = "Armazenamento local ainda não foi inicializado."
            return nil
        }

        do {
            let importador = ImportadorAudio(armazenamento: armazenamento)
            let resultado = try await importador.importar(de: url)
            let titulo = tituloPersonalizado ?? (resultado.tituloSugerido.isEmpty ? "Áudio importado" : resultado.tituloSugerido)
            let arquivo = Arquivo(
                id: ArquivoID(rawValue: resultado.id),
                titulo: titulo,
                criadoEm: resultado.dataOriginal,
                duracao: resultado.duracao,
                pastaRelativa: resultado.pastaRelativa,
                espaco: espacoPessoal,
                importadoEm: Date()
            )
            try await repositorio.salvar(arquivo)
            await carregar()
            iniciarProcessamento(arquivo)
            return arquivo
        } catch {
            erroGeral = "Não foi possível importar o áudio: \(error.localizedDescription)"
            return nil
        }
    }

    @discardableResult
    func importarAudioDeExemplo() async -> Arquivo? {
        guard let url = Bundle.main.url(forResource: "fala_ola_mundo", withExtension: "wav") else {
            erroGeral = "Arquivo de exemplo fala_ola_mundo.wav não encontrado no bundle do app."
            return nil
        }
        return await importarAudio(de: url, tituloPersonalizado: "Áudio de exemplo — Olá mundo")
    }

    func atualizarNotas(de arquivoID: ArquivoID, notas: [NotaDaConversa]) async {
        guard let repositorio else { return }
        do {
            guard var completo = try await repositorio.buscarCompleto(id: arquivoID) else { return }
            completo.notas = notas
            try await repositorio.salvar(completo)
            atualizarItemEmMemoria(completo)
        } catch {
            erroGeral = "Não foi possível salvar as notas: \(error.localizedDescription)"
        }
    }

    // MARK: - Gravação

    func iniciarGravacao() async {
        guard !gravando, !iniciandoGravacao else { return }
        iniciandoGravacao = true
        defer { iniciandoGravacao = false }
        erroGravacao = nil
        avisoGravacao = nil
        zerarMedicaoDeGravacao()

        let sessao = SessaoGravacao(armazenamento: armazenamento)
        previa = ""
        sessao.aoTranscreverAoVivo = { [weak self, weak sessao] texto in
            guard let self, let sessao, self.sessaoGravacao === sessao else { return }
            self.previa = texto
        }
        do {
            try await sessao.iniciar()
            sessaoGravacao = sessao
            gravando = true
            pausado = false
            tempoDecorrido = 0
            iniciarMedicaoDeGravacao(sessao)
        } catch {
            erroGravacao = error.localizedDescription
        }
    }

    func pausarGravacao() async {
        guard gravando, !pausado, let sessao = sessaoGravacao else { return }
        await sessao.pausar()
        pausado = true
        zerarMedicaoDeGravacao()
    }

    func retomarGravacao() async {
        guard gravando, pausado, let sessao = sessaoGravacao else { return }
        await sessao.continuar()
        pausado = false
    }

    @discardableResult
    func pararESalvarGravacao() async -> Arquivo? {
        guard gravando, let sessao = sessaoGravacao else { return nil }
        sessaoGravacao = nil
        previa = ""
        encerrarMedicaoDeGravacao()
        zerarMedicaoDeGravacao()
        let resultado = await sessao.parar()
        gravando = false
        pausado = false
        tempoDecorrido = 0

        guard resultado.duracao >= SessaoGravacao.duracaoMinima else {
            avisoGravacao = resultado.avisos.first ?? "Gravação curta demais — descartada."
            return nil
        }

        if !resultado.avisos.isEmpty {
            avisoGravacao = resultado.avisos.joined(separator: " ")
        }

        guard let repositorio else {
            erroGravacao = "Armazenamento local indisponível."
            return nil
        }

        let agora = Date()
        let titulo = "Gravação de \(FormatadorDeTempoIOS.dataComHora(agora))"
        let arquivo = Arquivo(
            id: ArquivoID(rawValue: resultado.id),
            titulo: titulo,
            criadoEm: agora,
            duracao: resultado.duracao,
            pastaRelativa: resultado.pastaRelativa,
            espaco: espacoPessoal,
            usavaFones: resultado.usavaFones
        )

        do {
            try await repositorio.salvar(arquivo)
            await carregar()
            iniciarProcessamento(arquivo)
            return arquivo
        } catch {
            erroGravacao = "Não foi possível salvar a gravação: \(error.localizedDescription)"
            return nil
        }
    }

    func descartarGravacao() async {
        guard gravando, let sessao = sessaoGravacao else { return }
        sessaoGravacao = nil
        previa = ""
        encerrarMedicaoDeGravacao()
        zerarMedicaoDeGravacao()
        erroGravacao = nil
        avisoGravacao = nil
        await sessao.descartar()
        gravando = false
        pausado = false
        tempoDecorrido = 0
    }

    private func iniciarMedicaoDeGravacao(_ sessao: SessaoGravacao) {
        tarefaMedicaoGravacao?.cancel()
        #if DEBUG
        let simularVoz = ProcessInfo.processInfo.environment["OMU_SIMULAR_VOZ"] == "1"
            || UserDefaults.standard.bool(forKey: "OMU_SIMULAR_VOZ")
        #endif
        tarefaMedicaoGravacao = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard let self, self.gravando else { break }
                self.tempoDecorrido = sessao.tempoDecorrido
                let bruto = self.pausado ? Float(0) : sessao.nivelMicrofone.normalizado
                #if DEBUG
                var alvo = bruto
                if !self.pausado, simularVoz, bruto < 0.04 {
                    let tempo = sessao.tempoDecorrido
                    let trecho = tempo.truncatingRemainder(dividingBy: 2.8)
                    if trecho < 2.3 {
                        let fase = (tempo * 3.8).truncatingRemainder(dividingBy: 1)
                        let silaba = pow(sin(.pi * fase), 1.35)
                        let acento = 0.55 + 0.45 * pow(sin(tempo * 4.2), 2)
                        alvo = Float(0.15 + 0.77 * acento * silaba)
                    }
                }
                #else
                let alvo = bruto
                #endif
                let anterior = self.nivelAtualMicrofone
                let fator: Float = alvo >= anterior ? 0.62 : 0.24
                let nivel = anterior + (alvo - anterior) * fator
                self.nivelAtualMicrofone = nivel
                self.niveisWaveform.removeFirst()
                self.niveisWaveform.append(nivel)
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private func zerarMedicaoDeGravacao() {
        nivelAtualMicrofone = 0
        niveisWaveform = Array(repeating: 0, count: 48)
    }

    private func encerrarMedicaoDeGravacao() {
        tarefaMedicaoGravacao?.cancel()
        tarefaMedicaoGravacao = nil
    }

    // MARK: - Pipeline de processamento

    func iniciarProcessamento(_ arquivo: Arquivo) {
        let id = arquivo.id.rawValue
        tokensProcessamento[id] = nil
        tarefasProcessamento[id]?.cancel()
        tarefasProcessamento[id] = nil

        atualizarEstadoDoModelo()
        guard motor == .apple || whisperBaixado else {
            estadosDeProcessamento[id] = .falha(
                "Baixe o modelo Whisper (\(tamanhoWhisperTexto)) para transcrever esta conversa."
            )
            return
        }

        let token = UUID()
        tokensProcessamento[id] = token
        estadosDeProcessamento[id] = .naFila
        tarefasProcessamento[id] = Task { @MainActor [weak self] in
            await self?.executarPipelineCompleto(para: arquivo.id, token: token)
        }
    }

    func tentarResumirNovamente(_ arquivo: Arquivo) {
        let id = arquivo.id.rawValue
        tarefasProcessamento[id]?.cancel()
        let token = UUID()
        tokensProcessamento[id] = token
        estadosDeProcessamento[id] = .resumindo
        tarefasProcessamento[id] = Task { @MainActor [weak self] in
            await self?.executarSomenteResumo(para: arquivo.id, token: token)
        }
    }

    private func processarPendentesSePronto() {
        guard motor == .apple || whisperBaixado else { return }
        for arquivo in arquivos where arquivo.trechos.isEmpty {
            if case .falha = estadosDeProcessamento[arquivo.id.rawValue] {
                iniciarProcessamento(arquivo)
            }
        }
    }

    private func criarPipeline(repositorio: SwiftDataRepository) -> PipelineDeArquivo {
        // O resumo usa a nuvem privada. O Whisper pode ficar residente para a próxima gravação.
        let motores = motoresLocais
        let usarApple = motor == .apple
        let diarizador = diarizador
        let diarizarClosure: PipelineDeArquivo.Diarizar? = diarizador.disponivel
            ? { @Sendable url in try await diarizador.diarizar(url) }
            : nil

        return PipelineDeArquivo(
            armazenamento: armazenamento,
            repositorio: repositorio,
            idTranscricao: identificadorTranscricao,
            idResumo: NuvemPrivadaEngine.identificador,
            transcrever: { url, speaker in
                if usarApple { return try await TranscricaoApple.transcrever(url, speaker: speaker) }
                return try await motores.transcrever(url, speaker: speaker)
            },
            resumir: { trechos in
                try await NuvemPrivadaEngine().summarize(trechos)
            },
            resumirNoIdioma: { trechos, idioma in
                try await NuvemPrivadaEngine().summarize(trechos, idiomaDeSaida: idioma)
            },
            diarizar: diarizarClosure,
            resolverFalantes: { arquivo in
                try await ResolvedorDeFalantesNoDispositivo.resolver(arquivo)
            }
        )
    }

    private func executarPipelineCompleto(para arquivoID: ArquivoID, token: UUID) async {
        let uuid = arquivoID.rawValue
        guard tokensProcessamento[uuid] == token else { return }
        defer {
            if tokensProcessamento[uuid] == token {
                tarefasProcessamento[uuid] = nil
                tokensProcessamento[uuid] = nil
            }
        }

        guard let repositorio else {
            estadosDeProcessamento[uuid] = .falha("Repositório local indisponível.")
            return
        }
        let encontrado = try? await repositorio.buscarCompleto(id: arquivoID)
        guard tokensProcessamento[uuid] == token else { return }
        guard let completo = encontrado else {
            estadosDeProcessamento[uuid] = .falha("Conversa não encontrada no armazenamento.")
            return
        }

        let pipeline = criarPipeline(repositorio: repositorio)

        do {
            let resultado = try await pipeline.processar(completo, gerarResumoAutomatico: false) { [weak self] fase in
                Task { @MainActor [weak self] in
                    guard let self, self.tokensProcessamento[uuid] == token else { return }
                    self.estadosDeProcessamento[uuid] = .de(fase)
                }
            }
            guard tokensProcessamento[uuid] == token else { return }
            atualizarItemEmMemoria(resultado)
            if resultado.resumo != nil {
                estadosDeProcessamento[uuid] = .concluido
            } else if resultado.trechos.isEmpty {
                estadosDeProcessamento[uuid] = .transcritoSemResumo(
                    motivo: "Nenhuma fala foi detectada neste áudio."
                )
            } else {
                estadosDeProcessamento[uuid] = .transcritoSemResumo(
                    motivo: "Para gerar um resumo, solicite o processamento na nuvem privada."
                )
            }
        } catch is CancellationError {
            guard tokensProcessamento[uuid] == token else { return }
            estadosDeProcessamento[uuid] = nil
        } catch {
            guard tokensProcessamento[uuid] == token else { return }
            // A transcrição é persistida pelo `PipelineDeArquivo` antes do resumo.
            // Se o Apple Private Cloud Compute não estiver disponível (ex.: Simulador
            // ou dispositivo sem Apple Intelligence), preservamos a transcrição local
            // e registramos claramente o motivo.
            let salvo = try? await repositorio.buscarCompleto(id: arquivoID)
            guard tokensProcessamento[uuid] == token else { return }
            if let salvo, !salvo.trechos.isEmpty {
                atualizarItemEmMemoria(salvo)
                let motivo: String
                if let erroNuvem = error as? ErroDaNuvemPrivada {
                    motivo = erroNuvem.description
                } else if NuvemPrivada.disponibilidade != .disponivel {
                    motivo = NuvemPrivada.disponibilidade.mensagem
                } else {
                    motivo = error.localizedDescription
                }
                estadosDeProcessamento[uuid] = .transcritoSemResumo(motivo: motivo)
            } else {
                estadosDeProcessamento[uuid] = .falha(error.localizedDescription)
            }
        }
    }

    private func executarSomenteResumo(para arquivoID: ArquivoID, token: UUID) async {
        let uuid = arquivoID.rawValue
        guard tokensProcessamento[uuid] == token else { return }
        defer {
            if tokensProcessamento[uuid] == token {
                tarefasProcessamento[uuid] = nil
                tokensProcessamento[uuid] = nil
            }
        }

        guard let repositorio else {
            estadosDeProcessamento[uuid] = .falha("Repositório local indisponível.")
            return
        }
        let encontrado = try? await repositorio.buscarCompleto(id: arquivoID)
        guard tokensProcessamento[uuid] == token else { return }
        guard let completo = encontrado else {
            estadosDeProcessamento[uuid] = .falha("Conversa não encontrada.")
            return
        }
        guard !completo.trechos.isEmpty else {
            estadosDeProcessamento[uuid] = .transcritoSemResumo(
                motivo: "Transcreva o áudio antes de gerar o resumo."
            )
            return
        }

        let pipeline = criarPipeline(repositorio: repositorio)

        do {
            let resultado = try await pipeline.resumirExistente(completo) { [weak self] fase in
                Task { @MainActor [weak self] in
                    guard let self, self.tokensProcessamento[uuid] == token else { return }
                    self.estadosDeProcessamento[uuid] = .de(fase)
                }
            }
            guard tokensProcessamento[uuid] == token else { return }
            atualizarItemEmMemoria(resultado)
            estadosDeProcessamento[uuid] = .concluido
        } catch is CancellationError {
            guard tokensProcessamento[uuid] == token else { return }
            estadosDeProcessamento[uuid] = nil
        } catch {
            guard tokensProcessamento[uuid] == token else { return }
            let motivo = (error as? ErroDaNuvemPrivada)?.description ?? error.localizedDescription
            estadosDeProcessamento[uuid] = .transcritoSemResumo(motivo: motivo)
        }
    }

    // MARK: - Helpers de áudio e status

    func estadoVisual(de arquivo: Arquivo) -> (texto: String, simbolo: String, estilo: EstiloDeSeloIOS, detalhe: String?) {
        if let fase = estadosDeProcessamento[arquivo.id.rawValue] {
            switch fase {
            case let .transcritoSemResumo(motivo):
                return (fase.rotuloCurto, fase.simbolo, fase.estilo, motivo)
            case let .falha(motivo):
                return (fase.rotuloCurto, fase.simbolo, fase.estilo, motivo)
            default:
                return (fase.rotuloCurto, fase.simbolo, fase.estilo, nil)
            }
        }

        if arquivo.resumo != nil {
            return ("Transcrito e resumido", "checkmark.circle.fill", .sucesso, nil)
        }
        if !arquivo.trechos.isEmpty {
            return (
                "Transcrito (sem resumo)",
                "text.alignleft",
                .aviso,
                disponibilidadeNuvem == .disponivel
                    ? "Toque em \"Resumir agora\" para gerar o resumo na nuvem privada."
                    : disponibilidadeNuvem.mensagem
            )
        }
        return ("Aguardando transcrição", "waveform", .neutro, nil)
    }

    func tituloExibido(de arquivo: Arquivo) -> String {
        if let tituloResumo = arquivo.resumo?.titulo.trimmingCharacters(in: .whitespacesAndNewlines),
           !tituloResumo.isEmpty,
           arquivo.tituloManual != true {
            return tituloResumo
        }
        return arquivo.titulo
    }

    func urlDeAudio(de arquivo: Arquivo) -> URL? {
        guard !arquivo.semAudio else { return nil }
        let pasta = armazenamento.resolver(relativo: arquivo.pastaRelativa)
        let microfone = pasta.appendingPathComponent(Armazenamento.Nome.microfone)
        if FileManager.default.fileExists(atPath: microfone.path) {
            return microfone
        }
        let mixagem = pasta.appendingPathComponent(Armazenamento.Nome.mixagem)
        if FileManager.default.fileExists(atPath: mixagem.path) {
            return mixagem
        }
        let conteudo = (try? FileManager.default.contentsOfDirectory(
            at: pasta,
            includingPropertiesForKeys: nil
        )) ?? []
        return conteudo.first {
            $0.lastPathComponent.hasPrefix(Armazenamento.Nome.prefixoImportado + ".")
        }
    }

    func urlDeAudioSecundario(de arquivo: Arquivo) -> URL? {
        guard !arquivo.semAudio else { return nil }
        let pasta = armazenamento.resolver(relativo: arquivo.pastaRelativa)
        guard FileManager.default.fileExists(
            atPath: pasta.appendingPathComponent(Armazenamento.Nome.microfone).path
        ) else {
            return nil
        }
        for nome in [Armazenamento.Nome.sistema, Armazenamento.Nome.sistemaM4ALegado] {
            let candidato = pasta.appendingPathComponent(nome)
            if FileManager.default.fileExists(atPath: candidato.path) {
                return candidato
            }
        }
        return nil
    }

    private func atualizarItemEmMemoria(_ atualizado: Arquivo) {
        if let indice = arquivos.firstIndex(where: { $0.id == atualizado.id }) {
            arquivos[indice] = atualizado
        } else {
            arquivos.insert(atualizado, at: 0)
            // Conversa nova (gravada ou importada): o áudio sobe ao iCloud.
            agendarEnvioDeAudioNoICloud()
        }
        arquivos.sort { $0.entradaNaBiblioteca > $1.entradaNaBiblioteca }
    }

    private static func espacoPessoalPadrao() -> EspacoID {
        let chave = chaveDoEspacoPessoal
        if let texto = UserDefaults.standard.string(forKey: chave),
           let uuid = UUID(uuidString: texto) {
            return EspacoID(rawValue: uuid)
        }
        let novo = UUID()
        UserDefaults.standard.set(novo.uuidString, forKey: chave)
        return EspacoID(rawValue: novo)
    }
}
