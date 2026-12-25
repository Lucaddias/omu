import AVFoundation
import Foundation
import Observation

/// Sincroniza WAV e M4A pelo deviceCurrentTime do AVAudioPlayer, sem recodificar em AAC mono de 16 kHz. Canal
/// único dispensa o secundário. O temporizador que publica a posição só vive enquanto toca. Chame encerrar() ao
/// sair da tela.
@MainActor
@Observable
public final class ReprodutorDeArquivo {
    /// ~10 Hz: rápido o bastante para o destaque não parecer travado, devagar o bastante para não acordar
    /// a main thread à toa.
    public static let intervaloDeObservacao: TimeInterval = 0.1

    /// Posição atual, em segundos. Alimentada pelo temporizador de observação; quem observa só é avisado
    /// quando ela muda.
    public private(set) var tempo: TimeInterval = 0
    /// Duração do arquivo — o maior dos dois canais quando existem dois.
    public private(set) var duracao: TimeInterval = 0
    public private(set) var tocando = false
    public var volume: Float = 1 {
        didSet {
            let nivel = min(max(volume, 0), 1)
            primario?.volume = nivel
            secundario?.volume = nivel
        }
    }
    /// - Important: o `didSet` não pode atribuir a `velocidade`. Numa classe `@Observable` a propriedade
    /// vira computada, e escrever nela de dentro do próprio observador reentra no setter: recursão infinita
    /// e estouro de pilha assim que o valor muda.
    public var velocidade: Float = 1 {
        didSet {
            aplicarVelocidade()
            aoMudarTransporte?()
        }
    }

/// Mutável de propósito: a transcrição chega **depois** de a tela abrir
    /// (o processamento leva minutos). Recriar o player nesse momento faria o áudio voltar ao começo no
    /// meio da escuta.
    public var trechos: [Trecho] {
        didSet {
            // Nova transcrição chegou: o cursor da palavra pode apontar para um
            // trecho que não existe mais. Re-sincroniza no próximo tick.
            destacar(nil, em: nil)
        }
    }

    /// O trecho e a palavra que estão tocando.
    public var indiceAtivo: Int? {
        NavegacaoPorTrecho.indiceAtivo(em: tempo, trechos: trechos)
    }

    /// Índice da palavra ativa dentro do trecho ativo — `nil` quando o trecho
    /// ainda não começou, ou é legado e não tem palavras.
    public private(set) var indiceDePalavraAtiva: Int?

    /// Só enquanto toca. Existe para o critério de aceite "parado não acorda a main, e sair da view não deixa
    /// observador vivo": é o que o teste consegue afirmar sem inspecionar o player.
    public var observando: Bool { temporizador != nil }

    /// Canal do microfone (ou o arquivo único, no caso de importado/legado).
    private let primario: AVAudioPlayer?
    /// Canal do sistema, tocado em paralelo ao microfone quando ambos existem.
    private let secundario: AVAudioPlayer?

    @ObservationIgnored private var temporizador: Timer?
    /// Tocou, pausou, terminou, saltou ou mudou de velocidade: é o que a tela bloqueada precisa saber.
    @ObservationIgnored var aoMudarTransporte: (@MainActor () -> Void)?
    #if os(iOS)
    @ObservationIgnored private var observadores: [any NSObjectProtocol] = []
    #endif
    /// Trecho de onde veio o cursor da palavra — mudou de trecho, re-sincroniza.
    @ObservationIgnored private var idDoTrechoDaPalavraAtiva: UUID?

    public init(
        audio: URL,
        trechos: [Trecho],
        secundario urlSecundario: URL? = nil,
        intervalo: TimeInterval = ReprodutorDeArquivo.intervaloDeObservacao
    ) {
        self.trechos = trechos
        let principal = try? AVAudioPlayer(contentsOf: audio)
        let outro = urlSecundario.flatMap { try? AVAudioPlayer(contentsOf: $0) }
        // Só o canal do sistema abriu (microfone truncado ou removido): ele vira o principal.
        self.primario = principal ?? outro
        self.secundario = principal == nil ? nil : outro
        self.intervaloDeObservacao = intervalo

        primario?.enableRate = true
        primario?.volume = volume
        secundario?.enableRate = true
        secundario?.volume = volume
    }

    /// Carrega a duração. No iPhone, passa também a pausar quando uma ligação toma o áudio ou o fone sai.
    public func preparar() async {
        let primaria = primario?.duration ?? 0
        let secundaria = secundario?.duration ?? 0
        duracao = max(primaria, secundaria)
        #if os(iOS)
        observarSistema()
        #endif
    }

    // MARK: - Transporte

    public func tocar() {
        guard let primario, canalAtivo?.isPlaying != true else { return }
        #if os(iOS)
        // Com uma gravação aberta, trocar a categoria da sessão calaria o microfone.
        guard SessaoGravacao.aberta == nil else { return }
        do {
            let sessaoDeAudio = AVAudioSession.sharedInstance()
            try sessaoDeAudio.setCategory(.playback, mode: .default)
            try sessaoDeAudio.setActive(true)
        } catch {
            return
        }
        #endif
        // Sincroniza os dois pelo mesmo deviceCurrentTime — evita que um comece perceptivelmente antes do
        // outro.
        aplicarVelocidade()
        soltarCanais(em: primario.deviceCurrentTime + 0.05)
        tocando = true
        ligarObservador()
        aoMudarTransporte?()
    }

    /// O canal mais curto que já acabou fica calado: tocado de novo, recomeçaria do zero por cima do outro.
    private func soltarCanais(em inicio: TimeInterval) {
        for canal in [primario, secundario].compactMap(\.self) where tempo < canal.duration {
            canal.play(atTime: inicio)
        }
    }

    public func pausar() {
        // Antes de parar: depois, não há mais como saber qual dos canais ainda tocava.
        let ativo = canalAtivo
        primario?.pause()
        secundario?.pause()
        // Sincroniza na própria ação: sem isto a tela pode ficar até um tick (100 ms) atrás do ponto
        // real em que o áudio parou.
        atualizarTempo(de: ativo, aPedido: true)
    }

    /// Os canais podem ter durações diferentes: a conversa só acaba quando os dois acabam.
    private var canalAtivo: AVAudioPlayer? {
        primario?.isPlaying != true && secundario?.isPlaying == true ? secundario : primario
    }

    public func alternar() {
        tocando ? pausar() : tocar()
    }

    public func definirVelocidade(_ novaVelocidade: Float) {
        velocidade = Self.velocidadeNormalizada(novaVelocidade)
    }

    public func voltar(_ segundos: TimeInterval = 10) async {
        await saltar(paraSegundo: tempo - segundos)
    }

    public func avancar(_ segundos: TimeInterval = 10) async {
        await saltar(paraSegundo: tempo + segundos)
    }

    // MARK: - Navegação

    public func saltar(para trecho: Trecho) async {
        await saltar(paraSegundo: trecho.start)
    }

    /// Vai ao começo do trecho e inicia a escuta.
    public func tocar(aPartirDe trecho: Trecho) async {
        await saltar(para: trecho)
        tocar()
    }

    /// Salta para um instante. O cursor da palavra re-sincroniza com binária aqui: um seek pode ir para
    /// frente ou para trás a qualquer momento, e a heurística incremental do tick não sabe disso.
    public func saltar(paraSegundo segundo: TimeInterval) async {
        // Tocando, para um instante antes do fim: a conversa acaba sozinha, pelo caminho de sempre.
        let ultimo = tocando ? max(0, duracao - 0.05) : duracao
        let alvo = min(max(0, segundo), duracao > 0 ? ultimo : .infinity)

        // Atualiza antes do tick: o destaque responde ao clique, não ao próximo tick do observador.
        if tempo != alvo { tempo = alvo }
        let canais = [primario, secundario].compactMap(\.self)
        for canal in canais {
            // Um WAV posto no próprio fim enquanto toca não para: recomeça do zero, por cima do outro canal.
            if alvo >= canal.duration { canal.pause() }
            canal.currentTime = alvo
        }
        // De volta a um ponto em que o canal que já tinha acabado ainda fala: ele precisa entrar junto.
        if tocando, let primario, canais.contains(where: { !$0.isPlaying && alvo < $0.duration }) {
            canais.forEach { $0.pause() }
            soltarCanais(em: primario.deviceCurrentTime + 0.05)
        }
        atualizarPalavraAtiva(aposSalto: true)
        aoMudarTransporte?()
    }

    // MARK: - Encerramento

    /// Para o áudio e remove os observadores. Chame no `onDisappear`.
    public func encerrar() {
        desligarObservador()
        #if os(iOS)
        observadores.forEach(NotificationCenter.default.removeObserver)
        observadores = []
        #endif
        primario?.stop()
        secundario?.stop()
        guard tocando else { return }
        tocando = false
        aoMudarTransporte?()
    }

    /// O isolated deinit permite limpar o estado MainActor quando o chamador não invoca encerrar().
    isolated deinit {
        encerrar()
    }

    // MARK: - Observação

    private func ligarObservador() {
        guard temporizador == nil else { return }
        // Anexa o Timer ao RunLoop principal em .common para funcionar durante gestos e em contexto async. O
        // bloco evita retenção do alvo e dispensa seletor Objective-C.
        let timer = Timer(timeInterval: intervaloDeObservacao, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.atualizarTempo() }
        }
        temporizador = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func desligarObservador() {
        temporizador?.invalidate()
        temporizador = nil
    }

    private func atualizarTempo() {
        atualizarTempo(de: canalAtivo, aPedido: false)
    }

    private func atualizarTempo(de ativo: AVAudioPlayer?, aPedido: Bool) {
        let parou = ativo?.isPlaying != true
        var atual = ativo?.currentTime ?? 0
        // Parou sozinho perto do fim: acabou, e o player volta ao começo. O `AVAudioPlayer` também volta, mas
        // não no mesmo instante em que para. Uma parada do sistema no meio fica onde estava.
        if parou, tocando, !aPedido, max(atual, tempo) > duracao - 0.5 {
            primario?.currentTime = 0
            secundario?.currentTime = 0
            atual = 0
        }
        if tempo != atual { tempo = atual }
        atualizarPalavraAtiva()
        guard parou else { return }
        desligarObservador()
        guard tocando else { return }
        tocando = false
        aoMudarTransporte?()
    }

    #if os(iOS)
    private func observarSistema() {
        guard observadores.isEmpty else { return }
        func observar(_ nome: Notification.Name, quando vale: @escaping @Sendable (Notification) -> Bool) {
            observadores.append(NotificationCenter.default.addObserver(
                forName: nome, object: nil, queue: .main
            ) { [weak self] aviso in
                guard vale(aviso) else { return }
                MainActor.assumeIsolated {
                    guard let self, self.tocando else { return }
                    self.pausar()
                }
            })
        }
        observar(AVAudioSession.interruptionNotification) {
            $0.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt == AVAudioSession.InterruptionType.began.rawValue
        }
        // Tirar o fone é pedir silêncio: sem isto o áudio passaria para o alto-falante, no meio da sala.
        observar(AVAudioSession.routeChangeNotification) {
            $0.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
                == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue
        }
    }
    #endif

    /// Examine apenas a próxima palavra no tick para custo O(1) amortizado. Ressincronize por busca binária
    /// após salto, mudança de trecho ou retrocesso de relógio.
    private func atualizarPalavraAtiva(aposSalto: Bool = false) {
        guard let indiceDoTrecho = NavegacaoPorTrecho.indiceAtivo(em: tempo, trechos: trechos),
              indiceDoTrecho < trechos.count
        else {
            destacar(nil, em: nil)
            return
        }

        let palavras = trechos[indiceDoTrecho].palavras
        guard let atual = indiceDePalavraAtiva,
              idDoTrechoDaPalavraAtiva == trechos[indiceDoTrecho].id
        else {
            // Primeiro tick ou trecho novo: começa com binária na nova lista.
            destacar(
                NavegacaoPorPalavra.indiceAtivo(em: tempo, palavras: palavras), em: trechos[indiceDoTrecho].id
            )
            return
        }

        // Trecho legado (sem palavras) ou índice inválido após troca de lista.
        guard palavras.indices.contains(atual) else {
            destacar(nil, em: idDoTrechoDaPalavraAtiva)
            return
        }

        if aposSalto || palavras[atual].start > tempo {
            destacar(NavegacaoPorPalavra.indiceAtivo(em: tempo, palavras: palavras), em: idDoTrechoDaPalavraAtiva)
            return
        }

        // Avanço incremental: anda até a última palavra que já começou.
        var andando = atual
        while andando + 1 < palavras.count, palavras[andando + 1].start <= tempo {
            andando += 1
        }
        destacar(andando, em: idDoTrechoDaPalavraAtiva)
    }

    /// Dez vezes por segundo a resposta costuma ser a mesma: só publica quando muda.
    private func destacar(_ palavra: Int?, em trecho: UUID?) {
        if indiceDePalavraAtiva != palavra { indiceDePalavraAtiva = palavra }
        idDoTrechoDaPalavraAtiva = trecho
    }

    private func aplicarVelocidade() {
        let taxa = Self.velocidadeNormalizada(velocidade)
        primario?.rate = taxa
        secundario?.rate = taxa
    }

    private let intervaloDeObservacao: TimeInterval

    private static func velocidadeNormalizada(_ valor: Float) -> Float {
        min(max(valor.isFinite ? valor : 1, 0.5), 2)
    }
}
