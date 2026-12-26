import AVFoundation
import Observation
import PapagaioCore

/// Tudo o que a tela de uma conversa sabe. As views só leem daqui; cada uma lê
/// a parte que desenha.
@MainActor
@Observable
final class ModeloDoDetalhe: FazSom {
    enum Carga: Equatable {
        case carregando
        case pronta
        /// Apagada em outro aparelho. Na lixeira ainda dá para trazer de volta.
        case sumiu(naLixeira: Bool)
        case falhou
    }

    /// Pedido para a tela rolar até um item. O número deixa repetir o mesmo.
    struct Rolagem: Equatable {
        enum Destino: Hashable { case fala(UUID), nota(UUID), resumo(OcorrenciaNaConversa.Lugar), topoDaSecao }
        let destino: Destino
        let animada: Bool
        let numero: Int
    }

    let id: ArquivoID
    @ObservationIgnored let loja: any LojaDeConversas

    private(set) var carga: Carga = .carregando
    private(set) var conversa: Arquivo?
    private(set) var transcricao = TranscricaoParaLer.vazia
    /// As notas de cada fala, para aparecerem no lugar em que foram feitas.
    private(set) var notasPorFala: [UUID: [NotaDaConversa]] = [:]
    private(set) var rolagem: Rolagem?

    var secao: SecaoDaConversa {
        didSet { if secao != oldValue { mudouDeSecao() } }
    }

    /// A lista segue o áudio até a pessoa rolar.
    private(set) var acompanhando = true
    /// A fala ativa está na tela: não há para onde voltar.
    private(set) var falaAtivaVisivel = true

    let escuta: EscutaDaConversa
    let notas: NotasDoDetalhe
    let vozes: NomesDasVozes
    let busca = BuscaNaConversa()
    let leitura = LeituraEmVozAlta()

    @ObservationIgnored private var foco: FocoNaConversa?
    @ObservationIgnored private var procura: Task<Void, Never>?
    @ObservationIgnored private var visiveis: Set<UUID> = []
    @ObservationIgnored private var gravacaoDeTrechos: Task<Void, Never>?
    @ObservationIgnored private var geracaoDaMontagem = 0
    @ObservationIgnored private var geracaoDosTrechos = 0
    @ObservationIgnored private var trechosConfirmados: [Trecho]?

    /// Marca as palavras de que quem transcreveu não teve certeza. Vale para todas as conversas.
    var destacaDuvidas: Bool {
        didSet { loja.defaults.set(destacaDuvidas, forKey: Self.chaveDasDuvidas) }
    }
    private static let chaveDasDuvidas = "mostrarConfiancaTranscricao"

    /// O parágrafo aberto para corrigir, e o texto como está sendo escrito.
    private(set) var emCorrecao: UUID?
    var textoEmCorrecao = ""

    /// Barato de propósito: o SwiftUI cria um a cada vez que a tela de trás se
    /// redesenha, e joga fora.
    init(loja: any LojaDeConversas, conversa id: ArquivoID, foco: FocoNaConversa? = nil) {
        self.loja = loja
        self.id = id
        self.foco = foco
        destacaDuvidas = loja.podeCorrigir && loja.defaults.bool(forKey: Self.chaveDasDuvidas)
        let escuta = EscutaDaConversa(defaults: loja.defaults) { loja.cartao(id)?.titulo ?? "Conversa".localized }
        self.escuta = escuta
        notas = NotasDoDetalhe(conversa: id, loja: loja) { escuta.tempo }
        vozes = NomesDasVozes(conversa: id, defaults: loja.defaults)
        let cartao = loja.cartao(id)
        // Sem resumo, o que há para ler é a transcrição.
        secao = foco?.secao ?? (cartao?.temResumo == false && cartao?.temTranscricao == true ? .transcricao : .resumo)
        notas.aoMudar = { [weak self] in self?.distribuirNotas() }
    }

    // MARK: - O que o cabeçalho mostra na hora

    var cartao: CartaoDaConversa? { loja.cartao(id) }
    var titulo: String { cartao?.titulo ?? conversa?.titulo ?? "Conversa".localized }
    var podeEditar: Bool { loja.podeEditar(id) }
    var situacao: SituacaoDaConversa { cartao.map(loja.situacao(de:)) ?? .pronta }

    /// Para sair do app: a cópia lida do banco pode ser de antes da última nota.
    var conversaComNotas: Arquivo? {
        guard var completa = conversa else { return nil }
        if notas.carregadas { completa.notas = notas.lista }
        return completa
    }

    // MARK: - Entrar, sair e carregar

    func entrar() {
        loja.fonteDeSom = self
        vozes.recarregar()
        notas.entrar()
        Task { await escuta.retomar() }
    }

    func sair() {
        procura?.cancel()
        leitura.parar()
        escuta.suspender()
        if loja.fonteDeSom === self { loja.fonteDeSom = nil }
        guardarCorrecao()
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
        let geracaoTrechos = geracaoDosTrechos
        let lida: Arquivo?
        do {
            lida = try await loja.abrirConversa(id)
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
        let manterTrechosEmVoo = geracaoTrechos != geracaoDosTrechos
        let proxima: Arquivo
        if manterTrechosEmVoo, let atual = anterior?.trechos {
            var copia = lida
            copia.trechos = atual
            proxima = copia
        } else {
            proxima = lida
        }
        let (mudou, montada) = await Task.detached(priority: .userInitiated) {
            (
                proxima != anterior,
                manterTrechosEmVoo || proxima.trechos == anterior?.trechos
                    ? nil : TranscricaoParaLer.montar(proxima.trechos, importada: proxima.importadoEm != nil)
            )
        }.value
        guard !Task.isCancelled else { return }

        if !manterTrechosEmVoo {
            trechosConfirmados = proxima.trechos
        }
        if mudou { conversa = proxima }
        // Quem está escrevendo não pode ver o parágrafo sumir debaixo do cursor.
        if let montada, emCorrecao == nil {
            geracaoDaMontagem += 1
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
        await abrirAudio(de: proxima)
    }

    // MARK: - Áudio

    private func abrirAudio(de arquivo: Arquivo) async {
        guard escuta.reprodutor == nil else { return }
        guard !arquivo.semAudio else { return escuta.definir(.semAudio) }
        var fontes = loja.fontesDeAudio(arquivo)
        if fontes.isEmpty {
            guard podeEditar else { return escuta.definir(.comQuemGravou) }
            let podeBaixar = loja.podeBaixarAudio(de: arquivo.id)
            if podeBaixar {
                escuta.definir(.baixando)
                await loja.baixarAudio(de: arquivo)
                fontes = loja.fontesDeAudio(arquivo)
            }
            if fontes.isEmpty {
                return escuta.definir(.foraDaqui(podeBaixar: podeBaixar))
            }
        }
        guard !Task.isCancelled else { return }
        await escuta.abrir(fontes, conversa: id)
    }

    func baixarAudio() {
        guard let conversa else { return }
        Task { await abrirAudio(de: conversa) }
    }

    func recarregarAudio() async {
        escuta.encerrar()
        guard let conversa else { return }
        await abrirAudio(de: conversa)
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

    private func fala(do foco: FocoNaConversa) -> FalaParaLer? {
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

    private func mostrar(_ ocorrencia: OcorrenciaNaConversa, animada: Bool) {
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

    private func textos(de secao: SecaoDaConversa) -> BuscaNaConversa.Textos {
        switch secao {
        case .tarefas, .midias:
            return []
        case .transcricao:
            return transcricao.falas.map { (.fala($0.id), $0.texto) }
        case .notas:
            return notas.lista.map { (.nota($0.id), $0.texto) }
        case .resumo:
            guard let resumo = conversa?.resumo else { return [] }
            var textos: BuscaNaConversa.Textos = [(.visaoGeral, resumo.visaoGeral)]
            for (indice, passo) in resumo.proximosPassos.enumerated() {
                textos.append((.passo(indice), passo.descricao))
                if let responsavel = passo.responsavel { textos.append((.responsavel(indice), responsavel)) }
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
        guardarCorrecao()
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
        guard loja.gravando else { return true }
        loja.avisar("Conclua a gravação para ouvir".localized, simbolo: "mic.fill", desfazer: nil)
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
    func posicionar(em fala: FalaParaLer, instante: TimeInterval? = nil) {
        acompanhando = true
        escuta.posicionar(em: instante ?? fala.inicio)
    }

    func ouvir(_ fala: FalaParaLer) {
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
        #if os(iOS)
        // Sem isto a leitura some com o iPhone no silencioso.
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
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

    func anotar(_ fala: FalaParaLer) {
        secao = .notas
        notas.anotar(em: fala.inicio)
    }

    // MARK: - Correção

    var podeCorrigir: Bool { loja.podeCorrigir && podeEditar && !situacao.estaTrabalhando }

    func corrigir(_ fala: FalaParaLer) {
        guardarCorrecao()
        // Ouvir de novo o que foi dito é metade da correção.
        if !escuta.tocando { escuta.posicionar(em: fala.inicio) }
        acompanhando = false
        textoEmCorrecao = fala.texto
        emCorrecao = fala.id
    }

    func desistirDaCorrecao() {
        guard emCorrecao != nil else { return }
        emCorrecao = nil
        // O que chegou do banco enquanto a pessoa escrevia ficou esperando.
        Task { await remontar() }
    }

    func guardarCorrecao() {
        guard let id = emCorrecao else { return }
        guard let conversa, let fala = transcricao.falas.first(where: { $0.id == id }),
              let corrigidos = CorrecaoDaFala.aplicar(textoEmCorrecao, a: fala, em: conversa.trechos)
        else { return desistirDaCorrecao() }
        let anteriores = conversa.trechos
        emCorrecao = nil
        trocar(por: corrigidos, anteriores: anteriores)
        loja.avisar("Texto corrigido".localized, simbolo: "pencil") { [self] in
            trocar(por: anteriores, anteriores: corrigidos)
        }
    }

    /// Para os testes: espera a gravação de correções pendente terminar.
    func esperarCorrecao() async {
        await gravacaoDeTrechos?.value
    }

    private func trocar(por trechos: [Trecho], anteriores: [Trecho]) {
        geracaoDosTrechos += 1
        let minha = geracaoDosTrechos
        self.conversa?.trechos = trechos
        let anterior = gravacaoDeTrechos
        gravacaoDeTrechos = Task { @MainActor [weak self] in
            await anterior?.value
            guard let self else { return }
            await self.remontar()
            if await self.loja.guardar(trechos, de: self.id) {
                self.trechosConfirmados = trechos
                return
            }
            if self.geracaoDosTrechos == minha {
                self.conversa?.trechos = self.trechosConfirmados ?? anteriores
                await self.remontar()
            }
            self.loja.avisar("A correção não foi guardada".localized, simbolo: "exclamationmark.triangle.fill", desfazer: nil)
        }
    }

    /// Refaz os parágrafos a partir do texto que já está aqui.
    private func remontar() async {
        guard let conversa else { return }
        geracaoDaMontagem += 1
        let minha = geracaoDaMontagem
        let trechos = conversa.trechos
        let importada = conversa.importadoEm != nil
        let montada = await Task.detached(priority: .userInitiated) {
            TranscricaoParaLer.montar(trechos, importada: importada)
        }.value
        guard minha == geracaoDaMontagem, emCorrecao == nil, montada != transcricao else { return }
        transcricao = montada
        escuta.mostrar(montada)
        distribuirNotas()
    }
}
