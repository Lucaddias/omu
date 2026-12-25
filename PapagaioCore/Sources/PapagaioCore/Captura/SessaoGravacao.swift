import AVFoundation
#if DEBUG
import OSLog
#endif
#if os(macOS)
import CoreAudio
#endif
import Foundation

/// Grava o microfone em WAV PCM mono a 16 kHz e o sistema em CAF PCM na taxa nativa. A reprodução combina
/// os canais. Se o tap falhar, mantém o microfone e registra o motivo.
@MainActor
public final class SessaoGravacao: NSObject, AVAudioRecorderDelegate {
    public struct Resultado: Sendable {
        public let id: UUID
        /// Caminho relativo ao container — é isto que vai para o modelo.
        public let pastaRelativa: String
        public let duracao: TimeInterval
        /// `true` quando o canal do sistema foi capturado (o tap subiu).
        public let capturouAudioDoSistema: Bool
        /// Tamanho em bytes do arquivo principal de áudio (`microfone.wav`).
        public let bytesMixagem: Int
        public let avisos: [String]
        /// Se o usuário estava com fones de ouvido (ou Bluetooth) no momento da gravação. Usado pelo
        /// pipeline para decidir se aplica cancelamento de eco no microfone.
        public let usavaFones: Bool
        /// Uma ligação dividiu a gravação e as partes não couberam num arquivo só (quase sempre, falta de
        /// espaço). Tudo continua na pasta, e `ContinuacoesDoMicrofone.juntar` pode ser tentada de novo.
        public let partesPorJuntar: Bool
        /// Um pedaço ficou com o cabeçalho estragado e não entrou no áudio. Está guardado na mesma pasta.
        public let faltaUmPedaco: Bool

        public init(
            id: UUID,
            pastaRelativa: String,
            duracao: TimeInterval,
            capturouAudioDoSistema: Bool,
            bytesMixagem: Int,
            avisos: [String],
            usavaFones: Bool = false,
            partesPorJuntar: Bool = false,
            faltaUmPedaco: Bool = false
        ) {
            self.id = id
            self.pastaRelativa = pastaRelativa
            self.duracao = duracao
            self.capturouAudioDoSistema = capturouAudioDoSistema
            self.bytesMixagem = bytesMixagem
            self.avisos = avisos
            self.usavaFones = usavaFones
            self.partesPorJuntar = partesPorJuntar
            self.faltaUmPedaco = faltaUmPedaco
        }
    }

    public let id: UUID
    private let armazenamento: Armazenamento
    private let aparelho: AparelhoDeCaptura

    /// Nível do microfone para a waveform ao vivo. Escrito pelo medidor do `AVAudioRecorder` a ~4 Hz e lido
    /// pela UI.
    public let nivelMicrofone = NivelAudio()
    /// Nível entregue pelo Process Tap da saída do sistema. É separado do microfone para que a interface
    /// revele imediatamente se o interlocutor está chegando ao app.
    public let nivelSistema = NivelAudio()

    /// Defina antes de iniciar para habilitar legendas locais do microfone.
    public var aoTranscreverAoVivo: (@MainActor @Sendable (String) -> Void)?
    public var idiomaDaPrevia: Locale = .current
    private var previa: Task<Void, Never>?
#if DEBUG
    private static let metricas = Logger(subsystem: "PapagaioCore", category: "TranscricaoAoVivo")
    private var ultimoFimMedido: TimeInterval = 0
#endif

    private var recorder: (any GravadorDeAudio)?
    private var timer: Timer?
    private var pasta: URL?

    #if os(iOS)
    /// O sistema calou o microfone. O que foi gravado até ali já está fechado em disco.
    public var aoInterromper: (@MainActor @Sendable (CapturaIOS.Interrupcao) -> Void)?
    /// O microfone voltou e a gravação continuou sem a pessoa tocar em nada.
    public var aoRetomarSozinha: (@MainActor @Sendable () -> Void)?

    /// A gravação em curso, mesmo pausada ou interrompida. Enquanto existe, o player não toca.
    public private(set) static weak var aberta: SessaoGravacao?

    /// Abaixo do primeiro valor não começa; chegando ao segundo, para enquanto ainda dá para salvar a conversa.
    nonisolated static let espacoParaComecar: Int64 = 100_000_000
    nonisolated static let espacoParaContinuar: Int64 = 20_000_000

    private var regra = RegraDaInterrupcao()
    private var retomada: Task<Bool, Never>?
    private var observadores: [any NSObjectProtocol] = []
    private var vigiaDoEspaco: Task<Void, Never>?
    private var medicoesParadas = 0
    private var encerrada = false
    private var desistiu = false
    #endif
    /// Duração das partes já fechadas de uma gravação interrompida: o relógio continua daqui.
    private var tempoDasPartes: TimeInterval = 0

    #if os(macOS)
    private var systemTap: SystemAudioTap?
    private var sistemaURL: URL?
    private var capturouSistema = false
    #endif
    private var estavamFonesNoInicio = false

    /// Tempo de áudio gravado até agora, em segundos (o `currentTime` do `AVAudioRecorder` — sem relógio
    /// de parede, para notas e reprodução apontarem para o mesmo instante).
    public private(set) var tempoDecorrido: TimeInterval = 0
    private var pausada = false
    private var avisos: [String] = []
    /// `true` enquanto `parar()`/`descartar()` encerram o gravador — é o que distingue, no delegate, o fim
    /// pedido pelo app do fim imposto pelo sistema.
    private var encerrandoPorPedido = false
    /// O sistema encerrou o gravador sozinho (entrada removida, disco cheio, erro de codificação). A partir
    /// daí `currentTime` volta a 0 e não serve mais como duração.
    public private(set) var interrompida = false

    /// O tap do sistema fica preso à saída de áudio do início da gravação.
    nonisolated static let avisoDeTrocaDeSaida =
        "A saída de áudio do Mac mudou durante a gravação (fones conectados ou desconectados). "
        + "A partir desse ponto o áudio do interlocutor pode não ter sido gravado."

    /// Gravação mais curta que isto é clique acidental, não gravação.
    /// É descartada do disco em vez de virar arquivo pequeno na lista.
    public nonisolated static let duracaoMinima: TimeInterval = 1.0

    public convenience init(id: UUID = UUID(), armazenamento: Armazenamento) {
        self.init(id: id, armazenamento: armazenamento, aparelho: .real)
    }

    init(id: UUID = UUID(), armazenamento: Armazenamento, aparelho: AparelhoDeCaptura) {
        self.id = id
        self.armazenamento = armazenamento
        self.aparelho = aparelho
    }

    // MARK: - Ciclo de vida

    #if os(iOS)
    /// A pessoa mudou de ideia enquanto a permissão era pedida ou o microfone abria: `iniciar()` lança
    /// `CancellationError` antes de gravar o primeiro instante.
    public func desistir() {
        desistiu = true
    }

    private func seguirAbrindo() throws {
        if desistiu { throw CancellationError() }
    }
    #endif

    public func iniciar() async throws {
        guard await aparelho.pedirPermissao() else {
            throw ErroCaptura.semPermissaoMicrofone
        }
        #if os(iOS)
        guard await temEspaco(Self.espacoParaComecar) else { throw ErroCaptura.semEspaco }
        try seguirAbrindo()
        #endif

        let pasta = try armazenamento.criarPastaDaGravacao(id: id)
        self.pasta = pasta

        // 1. Microfone — obrigatório. Se falhar, a sessão inteira falha.
        let urlMicrofone = try armazenamento.criarArquivoDeAudio(
            id: id,
            nome: Armazenamento.Nome.microfone
        )
        #if os(iOS)
        let rec: any GravadorDeAudio
        do {
            try await aparelho.ativarSessao()
            try seguirAbrindo()
            rec = try await aparelho.criarGravador(urlMicrofone)
            try seguirAbrindo()
        } catch {
            await aparelho.desativarSessao()
            try? FileManager.default.removeItem(at: pasta)
            self.pasta = nil
            throw error
        }
        #else
        let rec = try await aparelho.criarGravador(urlMicrofone)
        #endif
        rec.delegate = self
        guard rec.record() else {
            // Libere o gravador antes de propagar a falha para que a tentativa seguinte encontre o microfone
            // livre.
            rec.stop()
            #if os(iOS)
            await aparelho.desativarSessao()
            #endif
            try? FileManager.default.removeItem(at: pasta)
            self.pasta = nil
            throw ErroCaptura.arquivoInvalido("AVAudioRecorder recusou começar a gravar")
        }
        recorder = rec
        iniciarPrevia(urlMicrofone)
        estavamFonesNoInicio = Self.detectarFonesDeOuvido()

        // 2. Áudio do sistema — desejável, não obrigatório. Sem crash, com aviso.
        #if os(macOS)
        iniciarSistemaSePossivel()
        #endif

        ligarMedicao()
        tempoDecorrido = 0
        #if os(iOS)
        observarSistema()
        vigiarEspaco()
        Self.aberta = self
        #endif
    }

    private func iniciarPrevia(_ url: URL) {
        guard let aoTranscreverAoVivo else { return }
#if DEBUG
        ultimoFimMedido = 0
#endif
        previa?.cancel()
        previa = Task { [weak self, idiomaDaPrevia] in
            do {
                try await TranscricaoApple.acompanhar(url, locale: idiomaDaPrevia) { [weak self] texto, fim in
                    guard let self, !Task.isCancelled, self.previa != nil, !self.pausada else { return }
                    aoTranscreverAoVivo(texto)
#if DEBUG
                    // Atraso estimado até a publicação na UI. Jamais registra o conteúdo.
                    if let fim, fim > self.ultimoFimMedido,
                       let agora = self.recorder?.currentTime, agora >= fim {
                        self.ultimoFimMedido = fim
                        let atrasoMS = Int(((agora - fim) * 1_000).rounded())
                        Self.metricas.info("atraso_ms=\(atrasoMS, privacy: .public)")
                    }
#endif
                }
            } catch {
                guard !Task.isCancelled else { return }
                self?.avisos.append("Prévia do microfone indisponível. " + error.localizedDescription)
            }
        }
    }

    private func ligarMedicao() {
        timer?.invalidate()
        // Anexe o Timer em .common ao RunLoop principal porque scheduledTimer é indisponível em contexto
        // async. Capture a sessão fracamente para não reter o gravador e o tap em caso de falha.
        #if os(iOS)
        let intervaloDeMedicao: TimeInterval = 0.05
        #else
        let intervaloDeMedicao: TimeInterval = 0.25
        #endif
        let timer = Timer(timeInterval: intervaloDeMedicao, repeats: true) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.atualizarMedicao()
            }
        }
        self.timer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func desligarMedicao() {
        timer?.invalidate()
        timer = nil
        nivelMicrofone.definirNormalizado(0)
    }

    #if os(macOS)
    private func iniciarSistemaSePossivel() {
        // Declarado fora do `do` para o `catch` conseguir apagá-lo: o arquivo nasce antes do tap começar, e
        // é justamente quando o tap falha que ele fica para trás.
        var urlCriada: URL?
        do {
            let url = try armazenamento.criarArquivoDeAudio(
                id: id,
                nome: Armazenamento.Nome.sistema
            )
            urlCriada = url
            let tap = SystemAudioTap(nivel: nivelSistema)
            try tap.start(destinationURL: url)
            systemTap = tap
            sistemaURL = url
            capturouSistema = true
        } catch {
            // Apague o CAF que ficou só com cabeçalho para que o pipeline transcreva o microfone em vez de
            // falhar ao ler o canal do sistema.
            if let urlCriada {
                try? FileManager.default.removeItem(at: urlCriada)
            }
            systemTap = nil
            sistemaURL = nil
            capturouSistema = false
            avisos.append(
                "Áudio do sistema indisponível — gravando só o microfone. Motivo: \(error)"
            )
        }
    }
    #endif

    public func pausar() async {
        guard !pausada else { return }
        registrarTempoDoGravador()
        recorder?.pause()
        #if os(macOS)
        // O tap não pausa o stream — pausa a escrita. Sem isso o canal do
        // sistema acumula o tempo de pausa e se desalinha do microfone.
        systemTap?.pausar()
        nivelSistema.definirNormalizado(0)
        #endif
        pausada = true
        nivelMicrofone.definirNormalizado(0)
        #if os(iOS)
        regra.pausou()
        interrompida = false
        desligarMedicao()
        #endif
    }

    public func continuar() async {
        guard pausada else { return }
        #if os(macOS)
        // Retoma a escrita antes do recorder para não perder o primeiro buffer que o microfone ainda não
        // pediu.
        systemTap?.continuar()
        _ = recorder?.record()
        pausada = false
        #else
        guard await !retomarCaptura(), !encerrada, pausada else { return }
        // Outro app está com o microfone. O aviso vai no turno seguinte porque quem chamou ainda vai marcar
        // "gravando" ao voltar daqui.
        let motivo: CapturaIOS.Interrupcao = await temEspaco(Self.espacoParaContinuar)
            ? .ligacaoOuOutroApp : .semEspaco
        pausada = false
        let passos = regra.interromper(motivo)
        Task { self.executar(passos) }
        #endif
    }

    public func descartar() async {
        #if os(macOS)
        _ = encerrarCaptura()
        #else
        await encerrarCaptura()
        await aparelho.desativarSessao()
        #endif
        if let pasta {
            try? FileManager.default.removeItem(at: pasta)
        }
        self.pasta = nil
        pausada = false
        tempoDecorrido = 0
    }

    public func parar() async -> Resultado {
        // `currentTime` volta a 0 quando o gravador já parou sozinho; por isso
        // ele só pode aumentar o maior tempo já observado, nunca substituí-lo.
        registrarTempoDoGravador()
        let urlDoMicrofone = pasta?.appendingPathComponent(Armazenamento.Nome.microfone)
        #if os(macOS)
        let urlDoSistema = sistemaURL
        let estatisticasDoSistema = encerrarCaptura()
        let (partesPorJuntar, faltaUmPedaco) = (false, false)
        #else
        await encerrarCaptura()
        if let pasta {
            do {
                try await Self.juntarPartes(em: pasta)
            } catch {
                avisos.append("Uma parte do áudio não pôde ser juntada ao resto: \(error.localizedDescription)")
            }
        }
        let partesPorJuntar = pasta.map(ContinuacoesDoMicrofone.pendentes) ?? false
        let faltaUmPedaco = pasta.map(ContinuacoesDoMicrofone.temIlegivel) ?? false
        await aparelho.desativarSessao()
        #endif
        pausada = false
        // Com o gravador fechado, o cabeçalho do WAV está completo: o arquivo é a medida real do que foi
        // gravado — inclusive quando o sistema interrompeu a gravação no meio.
        let duracao = Self.duracaoFinal(
            observada: tempoDecorrido,
            doArquivo: urlDoMicrofone.flatMap(Self.duracaoDoMicrofone(em:))
        )
        tempoDecorrido = duracao

        #if os(macOS)
        var sistemaOk = capturouSistema
        if let estatisticasDoSistema, estatisticasDoSistema.callbacks == 0 {
            sistemaOk = false
            capturouSistema = false
            if let urlDoSistema { try? FileManager.default.removeItem(at: urlDoSistema) }
            avisos.append("Áudio do sistema não recebeu callbacks. Verifique a permissão de Captura de Áudio do Sistema para este Ōmu.")
        } else if let pico = estatisticasDoSistema?.peak, pico < 0.000_1 {
            sistemaOk = false
            capturouSistema = false
            if let urlDoSistema { try? FileManager.default.removeItem(at: urlDoSistema) }
            // Silêncio é normal em reuniões presenciais. Só a ausência de callbacks sugere falha de
            // acesso ou rota.
            avisos.append("Nenhum áudio do sistema durante a gravação — a conversa tem só o microfone.")
        } else if descartarSistemaSeVazio(urlDoSistema) {
            sistemaOk = false
            capturouSistema = false
            avisos.append("Áudio do sistema não capturou nada — a conversa tem só o microfone.")
        }
        if sistemaOk, estatisticasDoSistema?.saidaMudou == true {
            avisos.append(Self.avisoDeTrocaDeSaida)
        }
        #else
        let sistemaOk = false
        #endif

        let bytes = pasta
            .flatMap { $0.appendingPathComponent(Armazenamento.Nome.microfone) }
            .flatMap { (try? FileManager.default.attributesOfItem(atPath: $0.path)[.size] as? Int) ?? nil }
            ?? 0

        // Clique acidental: apaga em vez de deixar lixo na biblioteca. Com partes soltas, a duração é só a da
        // primeira.
        if duracao < Self.duracaoMinima, !partesPorJuntar, !faltaUmPedaco, let pasta {
            try? FileManager.default.removeItem(at: pasta)
            self.pasta = nil
            return Resultado(
                id: id,
                pastaRelativa: Armazenamento.caminhoRelativo(id: id),
                duracao: 0,
                capturouAudioDoSistema: false,
                bytesMixagem: 0,
                avisos: ["Gravação curta demais (\(String(format: "%.1f", duracao)) s) — descartada."]
            )
        }

        return Resultado(
            id: id,
            pastaRelativa: Armazenamento.caminhoRelativo(id: id),
            duracao: duracao,
            capturouAudioDoSistema: sistemaOk,
            bytesMixagem: bytes,
            avisos: avisos,
            usavaFones: estavamFonesNoInicio,
            partesPorJuntar: partesPorJuntar,
            faltaUmPedaco: faltaUmPedaco
        )
    }

    #if os(macOS)
    /// O tap pode iniciar e produzir só cabeçalho. Descarte arquivos abaixo de 16 KB para preservar Mídia
    /// e pipeline sem inspecionar AVAsset a cada gravação.
    private func descartarSistemaSeVazio(_ url: URL?) -> Bool {
        guard let url,
              let tamanho = try? FileManager.default
                  .attributesOfItem(atPath: url.path)[.size] as? Int,
              tamanho < 16_384
        else { return false }
        try? FileManager.default.removeItem(at: url)
        return true
    }
    #endif

    /// Detecta se o dispositivo de saída padrão é um fone de ouvido ou Bluetooth.
    private static func detectarFonesDeOuvido() -> Bool {
        #if os(macOS)
        var propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var deviceID: AudioDeviceID = 0
        var dataSize = UInt32(MemoryLayout<AudioDeviceID>.size)
        AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject),
            &propertyAddress,
            0, nil,
            &dataSize, &deviceID
        )

        guard deviceID != kAudioDeviceUnknown else { return false }

        propertyAddress = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyTransportType,
            mScope: kAudioDevicePropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var transportType: UInt32 = 0
        dataSize = UInt32(MemoryLayout<UInt32>.size)
        let status = AudioObjectGetPropertyData(
            deviceID,
            &propertyAddress,
            0, nil,
            &dataSize, &transportType
        )
        guard status == noErr else { return false }

        switch transportType {
        case kAudioDeviceTransportTypeBluetooth,
             kAudioDeviceTransportTypeBluetoothLE,
             kAudioDeviceTransportTypeUSB:
            return true
        default:
            return false
        }
        #else
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { saida in
            switch saida.portType {
            case .headphones, .bluetoothHFP, .bluetoothA2DP, .bluetoothLE: true
            default: false
            }
        }
        #endif
    }

    /// Usa a maior duração entre gravador e arquivo para preservar áudio quando uma interrupção zera o
    /// gravador.
    nonisolated static func duracaoFinal(
        observada: TimeInterval,
        doArquivo: TimeInterval?
    ) -> TimeInterval {
        let candidatos = [observada, doArquivo ?? 0].filter { $0.isFinite && $0 > 0 }
        return candidatos.max() ?? 0
    }

    /// Duração real do `microfone.wav`, lida do próprio arquivo. Se o cabeçalho não puder ser lido
    /// (gravador encerrado à força antes de fechá-lo), estima pelo tamanho: PCM 16 bits mono a 16 kHz são
    /// 32.000 bytes por segundo depois dos 44 bytes de cabeçalho.
    public nonisolated static func duracaoDoMicrofone(em url: URL) -> TimeInterval? {
        if let arquivo = try? AVAudioFile(forReading: url),
           arquivo.fileFormat.sampleRate > 0,
           arquivo.length > 0 {
            return Double(arquivo.length) / arquivo.fileFormat.sampleRate
        }
        guard let tamanho = try? FileManager.default
            .attributesOfItem(atPath: url.path)[.size] as? Int
        else { return nil }
        let cabecalhoWAV = 44
        let bytesPorSegundo = FormatoAudio.taxaCanonica * 2
        let conteudo = tamanho - cabecalhoWAV
        return conteudo > 0 ? Double(conteudo) / bytesPorSegundo : nil
    }

    private func registrarTempoDoGravador() {
        guard let recorder else { return }
        tempoDecorrido = max(tempoDecorrido, tempoDasPartes + recorder.currentTime)
    }

    private func encerrarGravador() {
        previa?.cancel()
        previa = nil
        timer?.invalidate()
        timer = nil
        encerrandoPorPedido = true
        recorder?.stop()
        recorder = nil
    }

    #if os(macOS)
    private func encerrarCaptura() -> SystemAudioTap.Statistics? {
        encerrarGravador()
        let estatisticas = systemTap?.stop()
        systemTap = nil
        sistemaURL = nil
        return estatisticas
    }
    #else
    private func encerrarCaptura() async {
        encerrada = true
        observadores.forEach(NotificationCenter.default.removeObserver)
        observadores = []
        vigiaDoEspaco?.cancel()
        vigiaDoEspaco = nil
        encerrarGravador()
        // Uma retomada a caminho desiste ao ver `encerrada`, mas pode ainda estar criando o arquivo dela.
        _ = await retomada?.value
        if Self.aberta === self { Self.aberta = nil }
    }

    private nonisolated static func juntarPartes(em pasta: URL) async throws {
        try ContinuacoesDoMicrofone.juntar(em: pasta)
    }
    #endif

    // MARK: - Medição

    private func atualizarMedicao() {
        guard let recorder, !pausada, !interrompida else { return }
        registrarTempoDoGravador()
        recorder.updateMeters()
        #if os(iOS)
        conferirGravador(recorder)
        let mediaDecibeis = recorder.averagePower(forChannel: 0)
        let picoDecibeis = recorder.peakPower(forChannel: 0)
        let media = max(0, min(1, (mediaDecibeis + 50) / 50))
        let pico = max(0, min(1, (picoDecibeis + 50) / 50))
        let nivel = min(1, media * 0.65 + pico * 0.35)
        nivelMicrofone.definirNormalizado(nivel)
        #else
        let decibeis = recorder.averagePower(forChannel: 0)
        let nivel = max(0, min(1, (decibeis + 50) / 50))
        nivelMicrofone.definirNormalizado(nivel)
        #endif
    }

    /// `nonisolated` é obrigatório: o protocolo é tão nonisolated, e a classe é `@MainActor` (Swift 6.2
    /// acusa `#ConformanceIsolation`). O delegate chega da thread de áudio; o trabalho volta para a main via
    /// `Task { @MainActor }`.
    public nonisolated func audioRecorderDidFinishRecording(
        _ recorder: AVAudioRecorder, successfully flag: Bool
    ) {
        let gravador = ObjectIdentifier(recorder)
        Task { @MainActor [weak self] in
            // O mesmo delegate dispara quando o próprio app chama `stop()`.
            guard let self, !self.encerrandoPorPedido else { return }
            #if os(iOS)
            self.gravadorParou(gravador)
            #else
            self.marcarInterrupcao(
                "A gravação foi interrompida pelo sistema antes do esperado. O áudio gravado até ali foi preservado."
            )
            #endif
        }
    }

    public nonisolated func audioRecorderEncodeErrorDidOccur(
        _ recorder: AVAudioRecorder, error: Error?
    ) {
        let gravador = ObjectIdentifier(recorder)
        let motivo = error?.localizedDescription ?? "erro desconhecido"
        Task { @MainActor [weak self] in
            guard let self, !self.encerrandoPorPedido else { return }
            #if os(iOS)
            self.gravadorParou(gravador)
            #else
            self.marcarInterrupcao(
                "A gravação parou por um erro ao escrever o áudio (\(motivo)). O áudio gravado até ali foi preservado."
            )
            #endif
        }
    }

    #if os(macOS)
    private func marcarInterrupcao(_ aviso: String) {
        guard !interrompida else { return }
        interrompida = true
        previa?.cancel()
        previa = nil
        nivelMicrofone.definirNormalizado(0)
        avisos.append(aviso)
    }
    #endif
}

#if os(iOS)
// MARK: - Interrupções no iPhone e no iPad

extension SessaoGravacao {
    /// O microfone está mesmo gravando neste instante.
    public var gravandoAgora: Bool {
        recorder?.isRecording == true && !pausada && !interrompida && !encerrada
    }

    /// Reativa o áudio e continua a mesma gravação. `false` quando o microfone ainda está com outro app ou
    /// falta espaço: nada muda, e dá para tentar de novo.
    @discardableResult
    public func retomarDepoisDaInterrupcao() async -> Bool {
        if case .interrompida = regra.situacao { _ = await retomarCaptura() }
        // Outra ligação pode ter chegado entre o microfone abrir e esta resposta.
        return gravandoAgora
    }

    private func observarSistema() {
        func observar(_ nome: Notification.Name, _ fato: @escaping @Sendable (Notification) -> RegraDaInterrupcao.Fato?) {
            // Na fila principal e na hora: a ordem entre "tomado" e "devolvido" importa.
            observadores.append(NotificationCenter.default.addObserver(
                forName: nome, object: nil, queue: .main
            ) { [weak self] aviso in
                guard let fato = fato(aviso) else { return }
                MainActor.assumeIsolated { self?.receber(fato) }
            })
        }
        observar(AVAudioSession.interruptionNotification) { .init(interrupcao: $0) }
        observar(AVAudioSession.routeChangeNotification) { _ in
            .rotaMudou(temEntrada: AVAudioSession.sharedInstance().isInputAvailable)
        }
        observar(AVAudioSession.mediaServicesWereResetNotification) { _ in .servicoReiniciado }
        // Os nomes do UIKit por extenso: o núcleo não depende dele.
        observar(Notification.Name("UIApplicationDidEnterBackgroundNotification")) { _ in .appSaiuDeCena }
        observar(Notification.Name("UIApplicationDidBecomeActiveNotification")) { _ in .appVoltou }
    }

    private func receber(_ fato: RegraDaInterrupcao.Fato) {
        guard !encerrada else { return }
        executar(regra.receber(fato))
    }

    private func executar(_ passos: [RegraDaInterrupcao.Passo]) {
        guard !encerrada else { return }
        for passo in passos {
            switch passo {
            case .fecharParte:
                fecharParte()
            case .avisar(let motivo):
                interrompida = true
                if !avisos.contains(motivo.avisoNoFim) { avisos.append(motivo.avisoNoFim) }
                aoInterromper?(motivo)
            case .tentarRetomar:
                Task { if await retomarCaptura(), gravandoAgora { aoRetomarSozinha?() } }
            }
        }
    }

    /// Fecha o arquivo em curso. O que foi gravado fica inteiro em disco, com o cabeçalho certo, mesmo que o app
    /// seja encerrado enquanto o microfone está com outro.
    private func fecharParte() {
        guard let recorder, let pasta else { return }
        registrarTempoDoGravador()
        // Antes do `stop()`: o aviso que ele provoca é de um gravador que já não conta.
        self.recorder = nil
        recorder.delegate = nil
        recorder.stop()
        previa?.cancel()
        previa = nil
        desligarMedicao()

        // Vale o que está em disco, que é onde a próxima parte vai emendar.
        let partes = [pasta.appendingPathComponent(Armazenamento.Nome.microfone)]
            + ContinuacoesDoMicrofone.listar(em: pasta)
        tempoDasPartes = partes.reduce(0) { total, parte in
            _ = try? ReparoDeWAV.acertarCabecalho(parte)
            return total + (Self.duracaoDoMicrofone(em: parte) ?? 0)
        }
        tempoDecorrido = max(tempoDecorrido, tempoDasPartes)
    }

    /// Uma tentativa por vez: a do sistema e a da pessoa podem chegar juntas, e as duas esperam a mesma.
    private func retomarCaptura() async -> Bool {
        if let retomada { return await retomada.value }
        let tentativa = Task { await reabrirMicrofone() }
        retomada = tentativa
        let deuCerto = await tentativa.value
        retomada = nil
        return deuCerto
    }

    private func reabrirMicrofone() async -> Bool {
        guard let pasta, !encerrada, regra.situacao != .gravando else { return false }
        let (situacao, tomadas) = (regra.situacao, regra.tomadas)
        // Depois de cada espera o mundo pode ter mudado: gravação concluída, nova pausa, outra ligação.
        func aindaVale() -> Bool { !encerrada && regra.situacao == situacao && regra.tomadas == tomadas }

        guard await temEspaco(Self.espacoParaContinuar) else {
            if aindaVale(), case .interrompida(let motivo) = situacao, motivo != .semEspaco {
                let passos = regra.interromper(.semEspaco)
                Task { self.executar(passos) }
            }
            return false
        }
        do { try await aparelho.ativarSessao() } catch {
            regra.naoRetomou()
            return false
        }
        guard aindaVale() else { return false }

        // Pausa simples: o gravador ainda é o mesmo e o arquivo também.
        if let recorder, recorder.record(), recorder.isRecording {
            voltouAGravar()
            return true
        }
        fecharParte()
        let url = ContinuacoesDoMicrofone.proxima(em: pasta)
        guard let gravador = try? await aparelho.criarGravador(url) else {
            try? FileManager.default.removeItem(at: url)
            regra.naoRetomou()
            return false
        }
        gravador.delegate = self
        guard aindaVale(), gravador.record() else {
            gravador.delegate = nil
            gravador.stop()
            try? FileManager.default.removeItem(at: url)
            if !encerrada { regra.naoRetomou() }
            return false
        }
        recorder = gravador
        iniciarPrevia(url)
        voltouAGravar()
        return true
    }

    private func voltouAGravar() {
        regra.retomou()
        pausada = false
        interrompida = false
        medicoesParadas = 0
        ligarMedicao()
    }

    // MARK: Vigias

    /// O gravador pode morrer sem avisar ninguém. Um segundo de folga: numa ligação ele para um instante antes
    /// de o sistema contar o motivo, e disputar o microfone nessa hora seria pior.
    private func conferirGravador(_ gravador: any GravadorDeAudio) {
        medicoesParadas = gravador.isRecording ? 0 : medicoesParadas + 1
        if medicoesParadas >= 20 {
            medicoesParadas = 0
            receber(.gravadorParou)
        }
    }

    func gravadorParou(_ gravador: ObjectIdentifier) {
        guard let recorder, ObjectIdentifier(recorder) == gravador else { return }
        Task {
            // Disco cheio também para o gravador, e aí tentar de novo não adianta.
            let cabe = await temEspaco(Self.espacoParaContinuar)
            guard let atual = self.recorder, ObjectIdentifier(atual) == gravador else { return }
            receber(cabe ? .gravadorParou : .espacoAcabou)
        }
    }

    private func vigiarEspaco() {
        vigiaDoEspaco = Task { [weak self, intervalo = aparelho.intervaloDaVigia] in
            while !Task.isCancelled {
                try? await Task.sleep(for: intervalo)
                guard !Task.isCancelled, let self else { return }
                guard self.recorder != nil, !self.pausada else { continue }
                if await !self.temEspaco(Self.espacoParaContinuar) { self.receber(.espacoAcabou) }
            }
        }
    }

    /// Conta também o que a junção das partes vai precisar. Sem resposta do sistema, não impede ninguém.
    private func temEspaco(_ minimo: Int64) async -> Bool {
        let pasta = armazenamento.pastaDaGravacao(id: id)
        guard let livre = await aparelho.espacoLivre(pasta) else { return true }
        return livre >= minimo + ContinuacoesDoMicrofone.bytes(em: pasta)
    }
}
#endif
