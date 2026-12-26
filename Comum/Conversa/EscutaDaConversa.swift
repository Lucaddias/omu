import Foundation
import Observation
import PapagaioCore

/// O áudio da conversa aberta: o player e o que a tela precisa saber dele.
///
/// O player anuncia o tempo dez vezes por segundo. Aqui isso vira o que muda
/// de verdade: a fala, a palavra, o segundo. Cada linha observa só a própria
/// `Marca`, então com o áudio correndo se redesenham o player e a fala que
/// está sendo dita, e mais nada.
@MainActor
@Observable
final class EscutaDaConversa {
    enum Audio: Equatable {
        case procurando
        case baixando
        case pronto
        /// Existe, mas não neste aparelho.
        case foraDaqui(podeBaixar: Bool)
        /// O áudio não acompanha a equipe: fica com quem gravou.
        case comQuemGravou
        case semAudio
        case ilegivel
    }

    /// O destaque de uma fala.
    @MainActor
    @Observable
    final class Marca {
        fileprivate(set) var ativa = false
        fileprivate(set) var palavra: Int?
    }

    static let velocidades: [Float] = [0.75, 1, 1.25, 1.5, 1.75, 2]
    private static let chaveDaVelocidade = "omu.ios.velocidadeDoPlayer"
    private static let chaveDoVolume = "omu.volumeDoPlayer"

    private(set) var audio: Audio = .procurando
    private(set) var reprodutor: ReprodutorDeArquivo?
    private(set) var onda: [Float]?
    private(set) var tocando = false
    private(set) var duracao: TimeInterval = 0
    /// Segundo inteiro, para o relógio e para "Anotar em 01:20".
    private(set) var segundo = 0
    /// Já tocou ou já foi posicionado. Antes disso nada aparece marcado: a
    /// primeira fala não está "sendo dita" com o áudio parado no zero.
    private(set) var comecou = false
    private(set) var falaAtiva: UUID?
    private(set) var velocidade: Float = 1
    /// Só deste player, sem mexer no som do aparelho. O Mac mostra; o iPhone tem os botões.
    private(set) var volume: Float = 1

    @ObservationIgnored private var transcricao = TranscricaoParaLer.vazia
    @ObservationIgnored private var marcas: [UUID: Marca] = [:]
    @ObservationIgnored private var acompanhamento: Task<Void, Never>?
    @ObservationIgnored private var controles: ControlesDoSistema?
    /// Onde a busca mandou parar antes de o áudio estar aqui.
    @ObservationIgnored private var pendente: TimeInterval?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let titulo: @MainActor () -> String

    /// `titulo`: o que a tela bloqueada mostra.
    init(defaults: UserDefaults, titulo: @escaping @MainActor () -> String) {
        self.defaults = defaults
        self.titulo = titulo
        let salva = defaults.float(forKey: Self.chaveDaVelocidade)
        if Self.velocidades.contains(salva) { velocidade = salva }
        if let salvo = defaults.object(forKey: Self.chaveDoVolume) as? Float { volume = min(max(salvo, 0), 1) }
    }

    /// Posição exata, para a onda. Quem lê isto no `body` se redesenha dez
    /// vezes por segundo.
    var tempo: TimeInterval { reprodutor?.tempo ?? 0 }

    func marca(de fala: UUID) -> Marca {
        if let marca = marcas[fala] { return marca }
        let nova = Marca()
        marcas[fala] = nova
        return nova
    }

    func mostrar(_ nova: TranscricaoParaLer) {
        transcricao = nova
        let vivas = Set(nova.falas.map(\.id))
        marcas = marcas.filter { vivas.contains($0.key) }
        falaAtiva = nil
        atualizar(tempo: tempo, tocando: tocando)
    }

    // MARK: - Áudio

    func definir(_ estado: Audio) {
        if audio != estado { audio = estado }
    }

    /// Abre os canais e começa a medir a onda, sem esperar por ela.
    func abrir(_ fontes: [URL], conversa: ArquivoID) async {
        guard reprodutor == nil, let principal = fontes.first else { return }
        // O player não recebe os trechos: quem sabe qual fala está sendo dita
        // é esta classe, e ele procuraria de novo a cada tique.
        let novo = ReprodutorDeArquivo(audio: principal, trechos: [], secundario: fontes.dropFirst().first)
        await novo.preparar()
        guard novo.duracao > 0 else {
            novo.encerrar()
            definir(.ilegivel)
            return
        }
        novo.velocidade = velocidade
        novo.volume = volume
        reprodutor = novo
        controles = ControlesDoSistema(reprodutor: novo)
        duracao = novo.duracao
        definir(.pronto)
        acompanhar(novo)
        if let pendente { posicionar(em: pendente) }
        Task { [weak self] in
            guard let medida = await OndaDaConversa.picos(de: fontes, conversa: conversa) else { return }
            self?.onda = medida
        }
    }

    private func acompanhar(_ reprodutor: ReprodutorDeArquivo) {
        acompanhamento?.cancel()
        acompanhamento = Task { [weak self] in
            let mudancas = Observations { (reprodutor.tempo, reprodutor.tocando, reprodutor.velocidade) }
            for await (tempo, tocando, velocidade) in mudancas {
                guard let self, !Task.isCancelled else { return }
                self.atualizar(tempo: tempo, tocando: tocando)
                // A tela bloqueada também muda a velocidade.
                if self.velocidade != velocidade { self.velocidade = velocidade }
            }
        }
    }

    /// Só escreve o que mudou: cada escrita redesenha quem lê.
    private func atualizar(tempo: TimeInterval, tocando novo: Bool) {
        let acabou = tocando && !novo && tempo < 0.05 && segundo > 0
        if tocando != novo { tocando = novo }
        if acabou { comecou = false }
        if segundo != Int(tempo) { segundo = Int(tempo) }

        let fala = comecou ? transcricao.indice(em: tempo).map { transcricao.falas[$0] } : nil
        if falaAtiva != fala?.id {
            if let anterior = falaAtiva.flatMap({ marcas[$0] }) {
                anterior.ativa = false
                anterior.palavra = nil
            }
            falaAtiva = fala?.id
            fala.map { marca(de: $0.id) }?.ativa = true
        }
        if let fala {
            // Parado, a palavra marcada só disputaria com o termo da busca.
            let palavra = novo ? fala.palavra(em: tempo) : nil
            let marca = marca(de: fala.id)
            if marca.palavra != palavra { marca.palavra = palavra }
        }
    }

    // MARK: - Comandos

    func alternar() {
        tocando ? pausar() : tocar()
    }

    func tocar() {
        guard let reprodutor else { return }
        comecou = true
        reprodutor.tocar()
        controles?.ativar(titulo: titulo())
        atualizar(tempo: reprodutor.tempo, tocando: reprodutor.tocando)
    }

    func pausar() {
        guard let reprodutor else { return }
        reprodutor.pausar()
        atualizar(tempo: reprodutor.tempo, tocando: reprodutor.tocando)
    }

    /// Vai até o instante sem mudar se está tocando: um esbarrão ao rolar não
    /// pode soltar a reunião em voz alta.
    func posicionar(em instante: TimeInterval) {
        guard let reprodutor else {
            pendente = instante
            return
        }
        pendente = nil
        comecou = true
        Task {
            await reprodutor.saltar(paraSegundo: instante)
            atualizar(tempo: reprodutor.tempo, tocando: reprodutor.tocando)
        }
    }

    func ouvir(de instante: TimeInterval) {
        guard let reprodutor else { return }
        comecou = true
        Task {
            await reprodutor.saltar(paraSegundo: instante)
            tocar()
        }
    }

    func andar(_ segundos: TimeInterval) {
        posicionar(em: min(max(0, tempo + segundos), duracao))
    }

    func definirVelocidade(_ nova: Float) {
        velocidade = nova
        reprodutor?.definirVelocidade(nova)
        defaults.set(nova, forKey: Self.chaveDaVelocidade)
    }

    func definirVolume(_ novo: Float) {
        volume = min(max(novo, 0), 1)
        reprodutor?.volume = volume
        defaults.set(volume, forKey: Self.chaveDoVolume)
    }

    func trechoFalado(em instante: TimeInterval) -> FalaParaLer? {
        transcricao.indice(em: instante).map { transcricao.falas[$0] }
    }

    /// Pausa e sai da tela bloqueada: alguém vai gravar.
    func calar() {
        pausar()
        controles?.desativar()
    }

    // MARK: - Entrar e sair

    /// A tela saiu da frente. O player para e solta o temporizador, mas guarda
    /// a posição: trocar de aba também passa por aqui.
    func suspender() {
        acompanhamento?.cancel()
        acompanhamento = nil
        controles?.desativar()
        reprodutor?.encerrar()
        if let reprodutor { atualizar(tempo: reprodutor.tempo, tocando: false) }
    }

    func retomar() async {
        guard let reprodutor, !reprodutor.observando else { return }
        await reprodutor.preparar()
        acompanhar(reprodutor)
    }

    /// Libera o player atual para recarregar do disco depois que o áudio é apagado ou restaurado.
    func encerrar() {
        suspender()
        reprodutor = nil
        onda = nil
        duracao = 0
        segundo = 0
        comecou = false
        falaAtiva = nil
        marcas.removeAll()
        pendente = nil
        audio = .procurando
    }
}
