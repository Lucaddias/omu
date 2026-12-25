import AVFoundation
import Observation
import PapagaioCore

/// Tudo o que a tela de uma conversa sabe. As views só leem daqui; cada uma lê
/// a parte que desenha.
@MainActor
@Observable
final class ModeloDoDetalhe: FazSomIOS {
    enum Carga: Equatable {
        case carregando
        case pronta
        /// Apagada em outro aparelho. Na lixeira ainda dá para trazer de volta.
        case sumiu(naLixeira: Bool)
        case falhou
    }

    /// Pedido para a tela rolar até um item. O número deixa repetir o mesmo.
    struct Rolagem: Equatable {
        enum Destino: Hashable { case fala(UUID), nota(UUID), resumo(OcorrenciaIOS.Lugar), topoDaSecao }
        let destino: Destino
        let animada: Bool
        let numero: Int
    }

    let id: ArquivoID
    @ObservationIgnored let store: OmuIOSStore

    private(set) var carga: Carga = .carregando
    private(set) var conversa: Arquivo?
    private(set) var transcricao = TranscricaoIOS.vazia
    /// As notas de cada fala, para aparecerem no lugar em que foram feitas.
    private(set) var notasPorFala: [UUID: [NotaDaConversa]] = [:]
    private(set) var rolagem: Rolagem?

    var secao: SecaoDoDetalhe {
        didSet { if secao != oldValue { mudouDeSecao() } }
    }

    /// A lista segue o áudio até a pessoa rolar.
    private(set) var acompanhando = true
    /// A fala ativa está na tela: não há para onde voltar.
    private(set) var falaAtivaVisivel = true

    let escuta: EscutaDaConversa
    let notas: NotasDoDetalhe
    let vozes: VozesIOS
    let busca = BuscaNaConversa()
    let leitura = LeituraEmVozAlta()

    @ObservationIgnored private var foco: FocoNaConversa?
    @ObservationIgnored private var procura: Task<Void, Never>?
    @ObservationIgnored private var visiveis: Set<UUID> = []

    /// Barato de propósito: o SwiftUI cria um a cada vez que a tela de trás se
    /// redesenha, e joga fora.
    init(store: OmuIOSStore, conversa id: ArquivoID, foco: FocoNaConversa? = nil) {
        self.store = store
        self.id = id
        self.foco = foco
        let escuta = EscutaDaConversa(defaults: store.ambiente.defaults) { store.cartao(id)?.titulo ?? "Conversa" }
        self.escuta = escuta
        notas = NotasDoDetalhe(conversa: id, store: store) { escuta.tempo }
        vozes = VozesIOS(conversa: id, defaults: store.ambiente.defaults)
        let cartao = store.cartao(id)
        // Sem resumo, o que há para ler é a transcrição.
        secao = foco?.secao ?? (cartao?.temResumo == false && cartao?.temTranscricao == true ? .transcricao : .resumo)
        notas.aoMudar = { [weak self] in self?.distribuirNotas() }
    }

    // MARK: - O que o cabeçalho mostra na hora

    var cartao: CartaoDaConversa? { store.cartao(id) }
    var titulo: String { cartao?.titulo ?? conversa?.titulo ?? "Conversa" }
    var podeEditar: Bool { store.podeEditar(id) }
    var situacao: SituacaoDaConversa { cartao.map(store.situacao(de:)) ?? .pronta }

    /// O dono de um próximo passo como a tela e a busca mostram: sem rótulo de canal no lugar de nome.
    func responsavel(de passo: ProximoPasso) -> String? {
        ResponsavelIOS.nome(passo, vozes: transcricao.vozes, nomes: vozes.nomes)
    }

    /// Para sair do app: a cópia lida do banco pode ser de antes da última nota.
    var conversaComNotas: Arquivo? {
        guard var completa = conversa else { return nil }
        if notas.carregadas { completa.notas = notas.lista }
        return completa
    }

    // MARK: - Entrar, sair e carregar

    func entrar() {
        store.fonteDeSom = self
        vozes.recarregar()
        notas.entrar()
        Task { await escuta.retomar() }
    }

    func sair() {
        procura?.cancel()
        leitura.parar()
        escuta.suspender()
        if store.fonteDeSom === self { store.fonteDeSom = nil }
        notas.sair()
    }

    func calar() {
        leitura.parar()
        escuta.calar()
    }

    /// Lê a conversa do banco. Roda de novo a cada revisão, e então só troca o
    /// que mudou: quem está lendo não pode ver a tela piscar.
    func carregar() async {
        let geracao = notas.geracao
        let lida: Arquivo?
        do {
            lida = try await store.abrirConversa(id)
        } catch {
            if conversa == nil, !Task.isCancelled { carga = .falhou }
            return
        }
        guard !Task.isCancelled else { return }
        guard let lida, lida.apagadoEm == nil else {
            calar()
            carga = .sumiu(naLixeira: lida != nil)
            return
        }

        let anterior = conversa
        let (mudou, montada) = await Task.detached(priority: .userInitiated) {
            (
                lida != anterior,
                lida.trechos == anterior?.trechos
                    ? nil : TranscricaoIOS.montar(lida.trechos, importada: lida.importadoEm != nil)
            )
        }.value
        guard !Task.isCancelled else { return }

        if mudou { conversa = lida }
        if let montada {
            transcricao = montada
            escuta.mostrar(montada)
            distribuirNotas()
        }
        notas.receber(lida.notas, lidasNa: geracao)
        if carga != .pronta { carga = .pronta }

        // O texto pode ter mudado: refaz a busca aberta sem tirar a pessoa do
        // lugar.
        if !busca.termo.isEmpty { procurar(mostrando: false) }
        // Antes do áudio: ele pode estar a um download de distância.
        await aplicarFoco()
        await abrirAudio(de: lida)
    }

    // MARK: - Áudio

    private func abrirAudio(de arquivo: Arquivo) async {
        guard escuta.reprodutor == nil else { return }
        guard !arquivo.semAudio else { return escuta.definir(.semAudio) }
        var fontes = store.biblioteca.fontesDeAudio(arquivo)
        if fontes.isEmpty {
            guard podeEditar else { return escuta.definir(.comQuemGravou) }
            if store.icloud.ligado { escuta.definir(.baixando) }
            await store.icloud.baixarAudioSeNecessario(arquivo)
            fontes = store.biblioteca.fontesDeAudio(arquivo)
        }
        guard !fontes.isEmpty else {
            return escuta.definir(.foraDaqui(podeBaixar: store.icloud.ligado))
        }
        guard !Task.isCancelled else { return }
        await escuta.abrir(fontes, conversa: id)
    }

    func baixarAudio() {
        guard let conversa else { return }
        Task { await abrirAudio(de: conversa) }
    }

    // MARK: - Foco da busca

    /// Chegou pela busca: a seção certa já está aberta; falta marcar o termo,
    /// rolar até ele e deixar o áudio no ponto, sem tocar.
    private func aplicarFoco() async {
        guard let foco else { return }
        self.foco = nil
        if let termo = foco.termo, !termo.isEmpty {
            busca.termo = termo
            busca.aberta = true
            let trechos = transcricao.falas
            await busca.procurar(em: textos(de: secao)) { ocorrencia in
                guard case let .fala(id) = ocorrencia.lugar, let trecho = foco.trechoID else { return false }
                return trechos.first { $0.id == id }?.trechos.contains(trecho) == true
            }
        }
        if let ocorrencia = busca.ocorrenciaAtual {
            mostrar(ocorrencia, animada: false)
        } else if secao == .transcricao, let fala = fala(do: foco) {
            // O termo atravessa duas falas, e só o trecho inteiro o contém.
            acompanhando = false
            rolar(ate: .fala(fala.id), animada: false)
            escuta.posicionar(em: fala.inicio)
        } else if let momento = foco.momento {
            escuta.posicionar(em: momento)
        }
    }

    private func fala(do foco: FocoNaConversa) -> FalaIOS? {
        if let trecho = foco.trechoID, let fala = transcricao.falas.first(where: { $0.trechos.contains(trecho) }) {
            return fala
        }
        return foco.momento.flatMap { transcricao.indice(em: $0) }.map { transcricao.falas[$0] }
    }

    // MARK: - Busca

    func abrirBusca() {
        busca.aberta = true
    }

    func fecharBusca() {
        procura?.cancel()
        busca.fechar()
    }

    /// Procura o termo na seção aberta e mostra a primeira ocorrência.
    func procurar(esperando: Duration = .zero, mostrando: Bool = true) {
        procura?.cancel()
        let parada = mostrando ? nil : busca.ocorrenciaAtual
        procura = Task {
            if esperando > .zero { try? await Task.sleep(for: esperando) }
            guard !Task.isCancelled else { return }
            await busca.procurar(em: textos(de: secao)) { $0 == parada }
            guard !Task.isCancelled, mostrando, let ocorrencia = busca.ocorrenciaAtual else { return }
            mostrar(ocorrencia, animada: false)
        }
    }

    func irParaOcorrencia(_ passo: Int) {
        busca.andar(passo)
        if let ocorrencia = busca.ocorrenciaAtual { mostrar(ocorrencia, animada: true) }
    }

    private func mostrar(_ ocorrencia: OcorrenciaIOS, animada: Bool) {
        acompanhando = false
        switch ocorrencia.lugar {
        case let .fala(id):
            rolar(ate: .fala(id), animada: animada)
            guard let fala = transcricao.falas.first(where: { $0.id == id }) else { return }
            // Do começo da frase, não da palavra: ela sozinha não diz nada.
            if !escuta.tocando { escuta.posicionar(em: fala.inicio) }
        case let .nota(id):
            rolar(ate: .nota(id), animada: animada)
            if !escuta.tocando, let nota = notas.lista.first(where: { $0.id == id }) {
                escuta.posicionar(em: nota.start)
            }
        // Quem tem lugar na rolagem é o item inteiro, não cada texto dele.
        case let .responsavel(indice):
            rolar(ate: .resumo(.passo(indice)), animada: animada)
        case let .detalheDoTema(indice):
            rolar(ate: .resumo(.tema(indice)), animada: animada)
        case .visaoGeral, .passo, .tema, .citacao:
            rolar(ate: .resumo(ocorrencia.lugar), animada: animada)
        }
    }

    private func textos(de secao: SecaoDoDetalhe) -> BuscaNaConversa.Textos {
        switch secao {
        case .transcricao:
            return transcricao.falas.map { (.fala($0.id), $0.texto) }
        case .notas:
            return notas.lista.map { (.nota($0.id), $0.texto) }
        case .resumo:
            guard let resumo = conversa?.resumo else { return [] }
            var textos: BuscaNaConversa.Textos = [(.visaoGeral, resumo.visaoGeral)]
            for (indice, passo) in resumo.proximosPassos.enumerated() {
                textos.append((.passo(indice), passo.descricao))
                // O mesmo texto da tela: a marca da busca cai sobre o que está escrito ali.
                if let responsavel = self.responsavel(de: passo) { textos.append((.responsavel(indice), responsavel)) }
            }
            for (indice, tema) in resumo.temas.enumerated() {
                textos.append((.tema(indice), tema.titulo))
                textos.append((.detalheDoTema(indice), tema.detalhe))
            }
            for (indice, citacao) in resumo.citacoes.enumerated() { textos.append((.citacao(indice), citacao.texto)) }
            return textos
        }
    }

    // MARK: - Rolagem e acompanhamento

    func rolar(ate destino: Rolagem.Destino, animada: Bool) {
        rolagem = Rolagem(destino: destino, animada: animada, numero: (rolagem?.numero ?? 0) + 1)
    }

    /// O título já saiu da tela. Quem conta é a rolagem.
    @ObservationIgnored var longeDoAlto = false

    private func mudouDeSecao() {
        notas.confirmarEdicao()
        notas.soltarInstante()
        if !busca.termo.isEmpty { procurar(mostrando: false) }
        // A rolagem é uma só: sem isto, o resumo abriria no meio, na altura em
        // que a transcrição estava.
        if secao == .transcricao, escuta.tocando, acompanhando, let ativa = escuta.falaAtiva {
            rolar(ate: .fala(ativa), animada: false)
        } else if longeDoAlto {
            rolar(ate: .topoDaSecao, animada: false)
        }
    }

    /// O dedo mandou na lista: ela para de seguir o áudio.
    func pessoaRolou() {
        if escuta.tocando, secao == .transcricao, acompanhando { acompanhando = false }
    }

    /// O que tocasse durante uma gravação entraria nela, e tomaria o microfone.
    private var podeFazerSom: Bool {
        guard store.gravador.estado != .parado else { return true }
        store.avisos.mostrar("Conclua a gravação para ouvir", simbolo: "mic.fill")
        return false
    }

    /// Quem dá play quer ver o que ouve.
    func alternarPlayer() {
        guard escuta.tocando || podeFazerSom else { return }
        leitura.parar()
        escuta.alternar()
        if escuta.tocando, secao == .transcricao { voltarAoPonto() }
    }

    /// Tocar numa fala só leva o áudio até ela. Se já estava tocando, segue
    /// dali.
    func posicionar(em fala: FalaIOS) {
        acompanhando = true
        escuta.posicionar(em: fala.inicio)
    }

    func ouvir(_ fala: FalaIOS) {
        guard podeFazerSom else { return }
        leitura.parar()
        acompanhando = true
        escuta.ouvir(de: fala.inicio)
    }

    func ouvir(de instante: TimeInterval) {
        guard podeFazerSom else { return }
        leitura.parar()
        escuta.ouvir(de: instante)
    }

    func alternarLeitura() {
        guard !leitura.lendo else { return leitura.parar() }
        guard podeFazerSom else { return }
        escuta.pausar()
        // Sem isto a leitura some com o iPhone no silencioso.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        leitura.ler(conversa?.trechos ?? [])
    }

    func voltarAoPonto() {
        acompanhando = true
        if let ativa = escuta.falaAtiva { rolar(ate: .fala(ativa), animada: true) }
    }

    /// Chamado quando a fala ativa muda.
    func seguirAFala(comVoiceOver: Bool) {
        // Com VoiceOver, rolar sozinho arrancaria a leitura do lugar.
        if comVoiceOver { acompanhando = false }
        atualizarVisibilidade()
        guard acompanhando, escuta.tocando, secao == .transcricao, let ativa = escuta.falaAtiva else { return }
        rolar(ate: .fala(ativa), animada: true)
    }

    func falasNaTela(_ ids: [UUID]) {
        visiveis = Set(ids)
        atualizarVisibilidade()
    }

    private func atualizarVisibilidade() {
        let visivel = escuta.falaAtiva.map(visiveis.contains) ?? true
        if visivel != falaAtivaVisivel { falaAtivaVisivel = visivel }
    }

    // MARK: - Notas

    /// Refaz o mapa de notas por fala. Chamado quando uma das duas muda.
    private func distribuirNotas() {
        var mapa: [UUID: [NotaDaConversa]] = [:]
        if !transcricao.falas.isEmpty {
            for nota in notas.lista {
                mapa[transcricao.falas[transcricao.indice(em: nota.start) ?? 0].id, default: []].append(nota)
            }
        }
        if mapa != notasPorFala { notasPorFala = mapa }
    }

    func anotar(_ fala: FalaIOS) {
        secao = .notas
        notas.anotar(em: fala.inicio)
    }

}
