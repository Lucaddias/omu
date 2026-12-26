import AVFoundation
import Foundation
import Observation
import WatchKit

@MainActor
@Observable
final class GravadorDoRelogio: NSObject, AVAudioRecorderDelegate {
    let arquivos: ArquivosDoRelogio
    private(set) var atual: ArquivoDoRelogio?
    private(set) var pausada = false
    private(set) var ocupado = false
    private(set) var tempo: TimeInterval = 0
    private(set) var aviso: String?
    private(set) var marcaConfirmada: UUID?

    @ObservationIgnored var aoMudar: @MainActor () -> Void = {}
    @ObservationIgnored var aoMedir: @MainActor (Float) -> Void = { _ in }
    @ObservationIgnored private var microfone: AVAudioRecorder?
    @ObservationIgnored private var pulso: Task<Void, Never>?
    @ObservationIgnored private var interrupcoes: (any NSObjectProtocol)?
    @ObservationIgnored private var podeRetomarSozinha = false
    #if DEBUG
    @ObservationIgnored private let simulada: Bool
    @ObservationIgnored private var voz: VozSimuladaDoRelogio?
    #endif

    init(arquivos: ArquivosDoRelogio, argumentos: [String] = ProcessInfo.processInfo.arguments) {
        self.arquivos = arquivos
        #if DEBUG
        simulada = argumentos.contains("-OmuGravadorSimulado")
        #endif
        super.init()
        interrupcoes = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification, object: nil, queue: nil
        ) { [weak self] notificacao in
            let tipo = notificacao.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let opcoes = notificacao.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            Task { @MainActor [weak self] in
                await self?.tratarInterrupcao(tipo, opcoes: opcoes)
            }
        }
    }

    isolated deinit {
        pulso?.cancel()
        if let interrupcoes { NotificationCenter.default.removeObserver(interrupcoes) }
    }

    func iniciar() async {
        guard atual == nil, !ocupado else { return }
        ocupado = true
        defer { ocupado = false }
        aviso = nil
        let arquivo = ArquivoDoRelogio(gravacao: .init(id: UUID(), criadaEm: .now))
        do {
            try verificarEspaco()
            try await pedirPermissao()
            try arquivos.guardar(arquivo)
            try abrirParte(em: arquivo.id)
            atual = arquivo
            tempo = 0
            pausada = false
            marcaConfirmada = nil
            WKInterfaceDevice.current().play(.start)
        } catch {
            try? arquivos.apagar(arquivo.id)
            falhar(error)
        }
    }

    func pausar() {
        guard !pausada, atual != nil, !ocupado else { return }
        fecharParte()
        marcaConfirmada = nil
    }

    func continuar() {
        guard pausada, let atual, !ocupado else { return }
        podeRetomarSozinha = false
        do {
            try verificarEspaco()
            try abrirParte(em: atual.id)
            pausada = false
            aviso = nil
            marcaConfirmada = nil
        } catch { falhar(error) }
    }

    func marcar() {
        guard var arquivo = atual, !ocupado else { return }
        let marca = MarcaDoRelogio(id: UUID(), criadaEm: .now, instante: tempoExato())
        arquivo.gravacao.marcas.append(marca)
        do {
            try arquivos.guardar(arquivo)
            atual = arquivo
            marcaConfirmada = marca.id
            WKInterfaceDevice.current().play(.click)
        } catch { falhar(error) }
    }

    func concluir() async {
        guard let atual, !ocupado else { return }
        ocupado = true
        defer { ocupado = false }
        fecharParte()
        self.atual = nil
        tempo = 0
        pausada = false
        marcaConfirmada = nil
        podeRetomarSozinha = false
        await finalizar(atual, recuperada: false)
    }

    func descartar() {
        guard pausada, let atual, !ocupado else { return }
        do {
            try arquivos.apagar(atual.id)
            self.atual = nil
            tempo = 0
            pausada = false
            marcaConfirmada = nil
            aviso = nil
            podeRetomarSozinha = false
            aoMudar()
        } catch { falhar(error) }
    }

    func dispensarAviso() { aviso = nil }

    func recuperar() async {
        guard !ocupado, atual == nil else { return }
        ocupado = true
        defer { ocupado = false }
        for arquivo in arquivos.listar() where precisaFinalizar(arquivo) {
            await finalizar(arquivo, recuperada: true)
        }
    }

    func precisaFinalizar(_ arquivo: ArquivoDoRelogio) -> Bool {
        arquivo.situacao == .gravando
            || (!arquivo.confirmadaNoIPhone && !AudioDoRelogio.partes(em: arquivos.pasta(arquivo.id)).isEmpty
                && !FileManager.default.fileExists(atPath: arquivos.audio(arquivo.gravacao).path))
    }

    private func finalizar(_ arquivo: ArquivoDoRelogio, recuperada: Bool) async {
        var arquivo = arquivo
        let pasta = arquivos.pasta(arquivo.id)
        // Quem conclui abaixa o pulso em seguida, e o sistema suspenderia o app no meio da conversão.
        let fim = DispatchSemaphore(value: 0)
        ProcessInfo.processInfo.performExpiringActivity(withReason: "Guardar a gravação") { acabouOTempo in
            if acabouOTempo { fim.signal() } else { fim.wait() }
        }
        defer { fim.signal() }
        do {
            let (formato, duracao) = try await Task.detached(priority: .userInitiated) {
                try AudioDoRelogio.finalizar(em: pasta)
            }.value
            arquivo.gravacao.formato = formato
            arquivo.gravacao.duracao = duracao
            arquivo.situacao = .esperandoIPhone
            try arquivos.guardar(arquivo)
            for parte in AudioDoRelogio.partes(em: pasta) { try? FileManager.default.removeItem(at: parte) }
            if !recuperada { WKInterfaceDevice.current().play(.success) }
            aviso = nil
        } catch ErroDeGravacaoNoRelogio.curta {
            try? arquivos.apagar(arquivo.id)
            if !recuperada { falhar(ErroDeGravacaoNoRelogio.curta) }
        } catch {
            let motivo = "O áudio foi guardado. Libere espaço e reabra o Ōmu para tentar concluir."
            arquivo.situacao = .falhou(motivo)
            try? arquivos.guardar(arquivo)
            falhar(error, mensagem: motivo)
        }
        aoMudar()
    }

    private func verificarEspaco() throws {
        try FileManager.default.createDirectory(at: arquivos.raiz, withIntermediateDirectories: true)
        var existente = arquivos.raiz
        while !FileManager.default.fileExists(atPath: existente.path), existente.pathComponents.count > 1 {
            existente.deleteLastPathComponent()
        }
        let livre = try existente.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
        if let livre, livre < 200_000_000 { throw ErroDeGravacaoNoRelogio.semEspaco }
    }

    private func pedirPermissao() async throws {
        #if DEBUG
        if simulada { return }
        #endif
        guard await AVAudioApplication.requestRecordPermission() else { throw ErroDeGravacaoNoRelogio.semPermissao }
    }

    private func abrirParte(em id: UUID) throws {
        let url = AudioDoRelogio.proximaParte(em: arquivos.pasta(id))
        #if DEBUG
        if simulada {
            voz = try VozSimuladaDoRelogio(url: url)
            medirEnquantoGrava()
            return
        }
        #endif
        let sessao = AVAudioSession.sharedInstance()
        try sessao.setCategory(.record, mode: .default)
        try sessao.setActive(true)
        do {
            let microfone = try AVAudioRecorder(url: url, settings: AudioDoRelogio.pcm)
            microfone.delegate = self
            microfone.isMeteringEnabled = true
            guard microfone.record() else { throw ErroDeGravacaoNoRelogio.microfone }
            self.microfone = microfone
            medirEnquantoGrava()
        } catch {
            try? sessao.setActive(false)
            throw error
        }
    }

    private func fecharParte() {
        let decorrido = tempoExato()
        pulso?.cancel()
        pulso = nil
        #if DEBUG
        try? voz?.atualizar()
        voz = nil
        #endif
        if let microfone {
            microfone.delegate = nil
            microfone.stop()
            self.microfone = nil
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
        atual?.gravacao.duracao = decorrido
        tempo = decorrido
        pausada = true
        aoMedir(0)
    }

    private func tempoExato() -> TimeInterval {
        #if DEBUG
        let sintetico = voz?.duracao ?? 0
        #else
        let sintetico = 0.0
        #endif
        return max(tempo, (atual?.gravacao.duracao ?? 0) + (microfone?.currentTime ?? sintetico))
    }

    private func medirEnquantoGrava() {
        pulso?.cancel()
        pulso = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(65))
                guard let self, !Task.isCancelled else { return }
                atualizarMedidor()
            }
        }
    }

    private func atualizarMedidor() {
        #if DEBUG
        do { try voz?.atualizar() } catch { interromperPorErro() }
        if let voz {
            aoMedir(Float(abs(sin(voz.duracao * 12)) * 0.8))
        }
        #endif
        if let microfone {
            microfone.updateMeters()
            aoMedir(min(1, pow(10, microfone.averagePower(forChannel: 0) / 35)))
        }
        let novo = tempoExato()
        if Int(novo) != Int(tempo) { tempo = novo }
    }

    private func tratarInterrupcao(_ tipo: UInt?, opcoes: UInt) async {
        guard atual != nil else { return }
        switch tipo {
        case AVAudioSession.InterruptionType.began.rawValue where !pausada:
            fecharParte()
            podeRetomarSozinha = true
            aviso = "Gravação pausada. Outro app ou uma ligação usou o microfone."
        case AVAudioSession.InterruptionType.ended.rawValue where podeRetomarSozinha:
            if AVAudioSession.InterruptionOptions(rawValue: opcoes).contains(.shouldResume) { continuar() }
        default: break
        }
    }

    nonisolated func audioRecorderEncodeErrorDidOccur(_ recorder: AVAudioRecorder, error: (any Error)?) {
        let url = recorder.url
        Task { @MainActor [weak self] in
            guard let self, microfone?.url == url else { return }
            interromperPorErro()
        }
    }

    private func interromperPorErro() {
        fecharParte()
        falhar(ErroDeGravacaoNoRelogio.microfone)
    }

    private func falhar(_ erro: any Error, mensagem: String? = nil) {
        aviso = mensagem ?? (erro as? ErroDeGravacaoNoRelogio)?.errorDescription
            ?? "Não foi possível gravar. Confira o espaço disponível e tente de novo."
        WKInterfaceDevice.current().play(.failure)
    }
}
