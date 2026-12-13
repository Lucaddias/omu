import CryptoKit
import Foundation
import PapagaioCore
import Testing
@testable import Papagaio

@Test("Workspace CloudKit usa uma zona estável por equipe")
func zonaDaEquipeEhDeterministica() {
    #expect(
        ServicoDeEquipesCloudKit.nomeDaZona(para: "produto-a1b2c3")
            == "equipe.produto-a1b2c3"
    )
}

@Test("Equipe local legada continua decodificável")
func equipeLegadaNaoExigeMetadadosCloudKit() throws {
    let dados = """
    {"id":"equipe-legada","nome":"Produto","papel":"Administrador","quantidadeDeMembros":1}
    """.data(using: .utf8)!

    let equipe = try JSONDecoder().decode(EquipeDisponivel.self, from: dados)

    #expect(equipe.zonaCloudKit == nil)
    #expect(equipe.compartilhamentoCloudKit == nil)
}

@Test("Download CloudKit consome todos os lotes enquanto houver mais alterações")
func downloadCloudKitEhPaginado() async throws {
    let espaco = EspacoID()
    let equipe = equipeCloudKitDeTeste(espaco: espaco)
    let arquivos = (0..<205).map { indice in
        Arquivo(
            titulo: "Conversa \(indice)",
            pastaRelativa: "",
            espaco: espaco
        )
    }
    let codificador = JSONEncoder()
    let transporte = TransporteDeConversasFake(
        paginas: [
            try arquivos.prefix(200).map(codificador.encode),
            try arquivos.suffix(5).map(codificador.encode),
        ]
    )
    let sincronizador = SincronizadorDaBibliotecaCloudKit(transporte: transporte)

    let baixados = try await sincronizador.baixar(da: equipe)

    #expect(baixados.count == 205)
    #expect(await transporte.quantidadeDePaginasLidas() == 2)
}

@Test("Mapeamento CloudKit preserva payload e ignora outro espaço")
func mapeamentoCloudKitRespeitaEspaco() async throws {
    let espaco = EspacoID()
    let equipe = equipeCloudKitDeTeste(espaco: espaco)
    let esperado = Arquivo(
        titulo: "Produto",
        duracao: 42,
        pastaRelativa: "Gravacoes/local",
        espaco: espaco,
        notas: [NotaDaConversa(texto: "Decisão", start: 7)]
    )
    let outro = Arquivo(
        titulo: "Outro espaço",
        pastaRelativa: "",
        espaco: EspacoID()
    )
    let transporte = TransporteDeConversasFake(
        paginas: [[try JSONEncoder().encode(esperado), try JSONEncoder().encode(outro)]]
    )
    let sincronizador = SincronizadorDaBibliotecaCloudKit(transporte: transporte)

    try await sincronizador.enviar(esperado, para: equipe)
    let enviado = try #require(await transporte.ultimoArquivoSalvo())
    let baixados = try await sincronizador.baixar(da: equipe)
    let payload = try PayloadDeConversaCloudKit.decodificar(enviado)

    #expect(payload.arquivo.id == esperado.id)
    #expect(payload.arquivo.titulo == esperado.titulo)
    #expect(payload.arquivo.notas == esperado.notas)
    #expect(payload.versao == 2)
    #expect(payload.arquivo.pastaRelativa.isEmpty)
    #expect(payload.midiaDisponivelNaOrigem == true)
    var esperadoBaixado = esperado
    esperadoBaixado.pastaRelativa = ""
    #expect(baixados == [esperadoBaixado])
}

@Test("Metadados remotos não carregam caminho local e preservam mídia deste Mac")
func fronteiraDeMidiaCloudKitEhExplicita() {
    let espaco = EspacoID()
    let local = Arquivo(
        titulo: "Entrevista",
        pastaRelativa: "Gravacoes/entrevista",
        espaco: espaco
    )
    let remoto = PoliticaDeMidiaCloudKit.prepararParaEnvio(local)

    #expect(remoto.semAudio)
    #expect(
        PoliticaDeMidiaCloudKit.mesclar(
            remoto: remoto,
            local: nil,
            midiaLocalExiste: false
        ).semAudio
    )
    #expect(
        PoliticaDeMidiaCloudKit.mesclar(
            remoto: remoto,
            local: local,
            midiaLocalExiste: true
        ).pastaRelativa == local.pastaRelativa
    )
    #expect(
        PoliticaDeMidiaCloudKit.mesclar(
            remoto: remoto,
            local: local,
            midiaLocalExiste: false
        ).semAudio
    )
}

@MainActor
@Test("Falha de download CloudKit chega ao estado observável e à notificação")
func falhaCloudKitEhObservavel() async throws {
    let raiz = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: raiz) }
    let espaco = EspacoID()
    let transporte = TransporteDeConversasFake(paginas: [], falharAoPaginar: true)
    let sincronizador = SincronizadorDaBibliotecaCloudKit(transporte: transporte)
    let biblioteca = Biblioteca(
        armazenamento: Armazenamento(raiz: raiz),
        repositorio: SwiftDataRepository(
            modelContainer: try SwiftDataRepository.containerLocal(
                nome: UUID().uuidString,
                emMemoria: true
            )
        ),
        espaco: espaco,
        sincronizadorCloudKit: sincronizador
    )
    var notificacao: String?
    biblioteca.aoNotificar = { _, mensagem, _ in notificacao = mensagem }

    await biblioteca.usarEspaco(espaco, equipeCloudKit: equipeCloudKitDeTeste(espaco: espaco))

    guard case let .falhou(mensagem) = biblioteca.estadoDaSincronizacaoCloudKit else {
        Issue.record("A falha do transporte não chegou ao estado da biblioteca")
        return
    }
    #expect(mensagem.contains("Falha simulada"))
    #expect(notificacao?.contains("Falha simulada") == true)
}

@Test("Código libera entrada na equipe com permissão de escrita")
func codigoDaEquipeLiberaEscrita() {
    #expect(ServicoDeEquipesCloudKit.permissaoDaEntradaPorCodigo == .readWrite)
}

@Test("Somente equipe legada do proprietário pede reconfiguração do código")
func reconfiguracaoDaEntradaPorCodigoSoEhExibidaParaEquipeLegada() {
    let equipeNova = EquipeDisponivel(
        id: "nova",
        nome: "Nova",
        papel: "Administrador",
        quantidadeDeMembros: 1,
        bancoCloudKit: BancoCloudKitDaEquipe.privado.rawValue,
        codigoDeEntrada: "K8CE9H"
    )
    let equipeLegada = EquipeDisponivel(
        id: "legada",
        nome: "Legada",
        papel: "Administrador",
        quantidadeDeMembros: 1,
        bancoCloudKit: BancoCloudKitDaEquipe.privado.rawValue
    )

    #expect(!equipeNova.precisaReconfigurarEntradaPorCodigo)
    #expect(equipeLegada.precisaReconfigurarEntradaPorCodigo)
}

@Test("Equipe participante preserva o dono da zona compartilhada")
func equipeParticipantePreservaDonoDaZonaCloudKit() throws {
    let original = EquipeDisponivel(
        id: "produto",
        nome: "Produto",
        papel: "Membro",
        quantidadeDeMembros: 1,
        espacoID: UUID().uuidString,
        zonaCloudKit: "equipe.produto",
        donoDaZonaCloudKit: "_dono-real_",
        bancoCloudKit: BancoCloudKitDaEquipe.compartilhado.rawValue
    )

    let dados = try JSONEncoder().encode(original)
    let restaurada = try JSONDecoder().decode(EquipeDisponivel.self, from: dados)

    #expect(restaurada.donoDaZonaCloudKit == "_dono-real_")
}

@Test("Contagem desconhecida não é apresentada como equipe vazia")
func equipeComParticipantesAindaNaoCarregadosTemRotuloHonesto() {
    let equipe = EquipeDisponivel(
        id: "produto",
        nome: "Produto",
        papel: "Membro",
        quantidadeDeMembros: 0
    )

    #expect(equipe.resumoDeMembros == "participantes ainda não carregados")
}

@Test("Falhas de esquema e zona orientam o participante sem tentar mascará-las")
func diagnosticoCloudKitExplicaDependenciaDoProprietario() {
    let esquema = DiagnosticoDaSincronizacaoCloudKit.mensagem(
        paraTexto: "Cannot create new type Conversa in production schema"
    )
    let zona = DiagnosticoDaSincronizacaoCloudKit.mensagem(
        paraTexto: "Zone does not exist"
    )

    #expect(esquema.contains("proprietário"))
    #expect(esquema.contains("CloudKit Dashboard"))
    #expect(zona.contains("entre novamente"))
    #expect(DiagnosticoDaSincronizacaoCloudKit.exigeAcaoDoProprietario("Zone does not exist"))
}

@Test("Erro de índice orienta a atualizar uma versão anterior do app")
func diagnosticoCloudKitExplicaErroDeIndiceDeConversa() {
    let mensagem = DiagnosticoDaSincronizacaoCloudKit.mensagem(
        paraTexto: "Type is not marked indexable: Conversa"
    )

    #expect(mensagem.contains("Atualize o Ōmu"))
    #expect(mensagem.contains("zona compartilhada"))
}

@Test("Falha transitória sobrevive ao relançamento e respeita backoff limitado")
func filaCloudKitEhPersistente() async throws {
    let raiz = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: raiz) }
    let url = raiz.appendingPathComponent("fila.json")
    let agora = Date(timeIntervalSince1970: 1_000)
    let espaco = EspacoID()
    let equipe = equipeCloudKitDeTeste(espaco: espaco)
    let arquivo = Arquivo(titulo: "Local", pastaRelativa: "", espaco: espaco)
    let transporte = TransporteDeConversasFake(
        paginas: [],
        falharAoSalvar: true
    )
    let sincronizador = SincronizadorDaBibliotecaCloudKit(transporte: transporte)
    let primeiraExecucao = FilaPersistenteCloudKit(url: url)

    try await primeiraExecucao.agendarEnvio(
        arquivo,
        para: equipe,
        revisao: agora
    )
    let falha = try await primeiraExecucao.processar(
        com: sincronizador,
        agora: agora
    )

    #expect(falha.pendentes == 1)
    #expect(falha.proximaTentativa == agora.addingTimeInterval(5))

    let aposRelancamento = FilaPersistenteCloudKit(url: url)
    #expect(try await aposRelancamento.operacoesPendentes().first?.tentativas == 1)
    await transporte.definirFalhaAoSalvar(false)

    let cedo = try await aposRelancamento.processar(
        com: sincronizador,
        agora: agora.addingTimeInterval(4)
    )
    #expect(cedo.concluidas == 0)
    #expect(cedo.pendentes == 1)

    let retomada = try await aposRelancamento.processar(
        com: sincronizador,
        agora: agora.addingTimeInterval(5)
    )
    #expect(retomada.concluidas == 1)
    #expect(retomada.pendentes == 0)
    #expect(FilaPersistenteCloudKit.atraso(para: 20) == 15 * 60)
}

@Test("Excluir equipe descarta apenas as retentativas daquela equipe")
func exclusaoDaEquipeDescartaOutboxCorreta() async throws {
    let raiz = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    let fila = FilaPersistenteCloudKit(url: raiz.appendingPathComponent("fila.json"))
    let espaco = EspacoID()
    let equipeA = equipeCloudKitDeTeste(espaco: espaco)
    let equipeB = EquipeDisponivel(
        id: "outra-equipe",
        nome: "Outra",
        papel: "Administrador",
        quantidadeDeMembros: 1,
        espacoID: EspacoID().rawValue.uuidString,
        zonaCloudKit: "equipe.outra",
        compartilhamentoCloudKit: "share-outra",
        bancoCloudKit: BancoCloudKitDaEquipe.privado.rawValue
    )
    try await fila.agendarEnvio(Arquivo(titulo: "A", pastaRelativa: "", espaco: espaco), para: equipeA)
    try await fila.agendarEnvio(
        Arquivo(titulo: "B", pastaRelativa: "", espaco: EspacoID(rawValue: UUID(uuidString: equipeB.espacoID!)!)),
        para: equipeB
    )

    try await fila.descartarOperacoes(daEquipeComID: equipeA.id)

    let pendentes = try await fila.operacoesPendentes()
    #expect(pendentes.count == 1)
    #expect(pendentes.first?.equipe.id == equipeB.id)
}

@Test("Download antigo não sobrescreve uma edição local pendente")
func conflitoCloudKitPreservaEdicaoLocal() {
    let revisaoRemota = Date(timeIntervalSince1970: 1_000)
    let revisaoLocal = Date(timeIntervalSince1970: 2_000)

    #expect(
        PoliticaDeConflitoCloudKit.decidir(
            revisaoRemota: revisaoRemota,
            revisaoLocalPendente: revisaoLocal
        ) == .preservarLocalPendente
    )
    #expect(
        PoliticaDeConflitoCloudKit.decidir(
            revisaoRemota: revisaoRemota,
            revisaoLocalPendente: nil
        ) == .aplicarRemoto
    )
    // O servidor já tem exatamente a revisão que ainda consta como pendente:
    // é o próprio envio voltando, não há nada a aplicar por cima do local.
    #expect(
        PoliticaDeConflitoCloudKit.decidir(
            revisaoRemota: revisaoRemota,
            revisaoLocalPendente: revisaoRemota
        ) == .ignorarEco
    )
}

private func equipeCloudKitDeTeste(espaco: EspacoID) -> EquipeDisponivel {
    EquipeDisponivel(
        id: "produto",
        nome: "Produto",
        papel: "Administrador",
        quantidadeDeMembros: 1,
        espacoID: espaco.rawValue.uuidString,
        zonaCloudKit: "equipe.produto",
        compartilhamentoCloudKit: "share",
        bancoCloudKit: BancoCloudKitDaEquipe.privado.rawValue
    )
}

private struct FalhaCloudKitFake: LocalizedError {
    var errorDescription: String? { "Falha simulada do CloudKit" }
}

private actor TransporteDeConversasFake: TransporteDeConversasCloudKit {
    private var paginas: [[Data]]
    private var removidos: [String]
    private let falharAoPaginar: Bool
    private var falharAoSalvar: Bool
    private var indiceDaPagina = 0
    private var arquivoSalvo: Data?
    private(set) var tamanhosEnviados: [Int] = []
    private(set) var enviados: [Data] = []
    private(set) var marcadoresRecebidos: [Data?] = []
    /// Soma dos conteúdos devolvidos pelas baixas (anexos baixados).
    private(set) var bytesBaixados = 0
    private(set) var puladosNasBaixas: [String] = []
    /// Emula a5bd6b2, que pedia o registro inteiro sem olhar a revisão.
    var ignorarRevisoesConhecidas = false
    /// Emula a5bd6b2, que buscava o registro com `record(for:)` antes de
    /// salvar e recebia o anexo anterior junto.
    var baixarAnexoAntesDeSalvar = false
    /// Último conteúdo de cada registro na zona simulada, com a etiqueta
    /// (`recordChangeTag`) que o servidor atribuiu a essa versão.
    private var zona: [ChaveDeRegistroCloudKit: (etiqueta: String, dados: Data)] = [:]
    private var proximaEtiqueta = 0
    /// Mesmo registro de provas do transporte real.
    private var versoes = VersoesComprovadasCloudKit()
    /// Primeiras leituras sem conteúdo e segundas leituras com conteúdo.
    private(set) var leiturasSemConteudo = 0
    private(set) var leiturasDeConteudo = 0
    /// Entre a primeira e a segunda leitura: registros apagados, regravados
    /// por outro dispositivo ou com falha individual.
    var apagarEntreLeituras: Set<String> = []
    var regravarEntreLeituras: [String: Data] = [:]
    var falharNaSegundaLeitura: Set<String> = []

    init(
        paginas: [[Data]],
        removidos: [String] = [],
        falharAoPaginar: Bool = false,
        falharAoSalvar: Bool = false
    ) {
        self.paginas = paginas
        self.removidos = removidos
        self.falharAoPaginar = falharAoPaginar
        self.falharAoSalvar = falharAoSalvar
    }

    /// Prepara a próxima baixa, como se a zona tivesse mudado no servidor.
    func preparar(paginas: [[Data]], removidos: [String] = []) {
        self.paginas = paginas
        self.removidos = removidos
        indiceDaPagina = 0
    }

    private func chave(_ nome: String, _ equipe: EquipeDisponivel) -> ChaveDeRegistroCloudKit {
        ChaveDeRegistroCloudKit(
            banco: equipe.bancoCloudKit ?? "",
            dono: equipe.donoDaZonaCloudKit ?? "",
            zona: equipe.zonaCloudKit ?? "",
            registro: nome
        )
    }

    private func novaEtiqueta() -> String {
        proximaEtiqueta += 1
        return "etiqueta-\(proximaEtiqueta)"
    }

    /// Grava uma versão na zona simulada. Conteúdo idêntico ao último mantém
    /// a etiqueta; qualquer outro (outro dispositivo) recebe uma nova.
    @discardableResult
    private func gravarNaZona(_ dados: Data, _ equipe: EquipeDisponivel) -> (ChaveDeRegistroCloudKit, String)? {
        guard let payload = try? PayloadDeConversaCloudKit.decodificar(dados) else { return nil }
        let chave = chave(payload.arquivo.id.rawValue.uuidString, equipe)
        if let atual = zona[chave], atual.dados == dados { return (chave, atual.etiqueta) }
        let etiqueta = novaEtiqueta()
        zona[chave] = (etiqueta, dados)
        return (chave, etiqueta)
    }

    func gravarDeOutroDispositivo(_ dados: Data, equipe: EquipeDisponivel) {
        guard let payload = try? PayloadDeConversaCloudKit.decodificar(dados) else { return }
        zona[chave(payload.arquivo.id.rawValue.uuidString, equipe)] = (novaEtiqueta(), dados)
    }

    func salvar(_ dados: Data, id: String, equipe: EquipeDisponivel) throws {
        let chave = chave(id, equipe)
        versoes.esquecer(chave)
        if falharAoSalvar { throw FalhaCloudKitFake() }
        tamanhosEnviados.append(dados.count)
        enviados.append(dados)
        arquivoSalvo = dados
        if baixarAnexoAntesDeSalvar, let anterior = zona[chave] { bytesBaixados += anterior.dados.count }
        let etiqueta = novaEtiqueta()
        zona[chave] = (etiqueta, dados)
        versoes.registrar(chave, etiqueta: etiqueta, revisao: VersoesComprovadasCloudKit.revisaoDoPayload(dados))
    }

    func alteracoes(
        da equipe: EquipeDisponivel,
        desde marcador: Data?
    ) throws -> AlteracoesDeConversasCloudKit {
        if falharAoPaginar { throw FalhaCloudKitFake() }
        marcadoresRecebidos.append(marcador)
        guard indiceDaPagina < paginas.count else {
            return AlteracoesDeConversasCloudKit(
                registros: [], removidos: removidos, marcador: Data("fim".utf8), haMais: false
            )
        }
        let atual = indiceDaPagina
        indiceDaPagina += 1
        let ultima = indiceDaPagina == paginas.count
        bytesBaixados += paginas[atual].map(\.count).reduce(0, +)
        for dados in paginas[atual] {
            if let (chave, etiqueta) = gravarNaZona(dados, equipe) {
                versoes.registrar(chave, etiqueta: etiqueta, revisao: VersoesComprovadasCloudKit.revisaoDoPayload(dados))
            }
        }
        if ultima { for nome in removidos { versoes.esquecer(chave(nome, equipe)) } }
        return AlteracoesDeConversasCloudKit(
            registros: paginas[atual],
            removidos: ultima ? removidos : [],
            marcador: Data("pagina-\(indiceDaPagina)".utf8),
            haMais: !ultima
        )
    }

    /// Segue o transporte real: só com versão comprovada na zona a primeira
    /// leitura vem sem conteúdo. O campo `atualizadoEm` chega truncado em
    /// milissegundos, como uma data guardada no servidor.
    func alteracoes(
        da equipe: EquipeDisponivel,
        desde marcador: Data?,
        pular: @escaping @Sendable (String, Date) -> Bool
    ) throws -> AlteracoesDeConversasCloudKit {
        guard !ignorarRevisoesConhecidas, !falharAoPaginar, indiceDaPagina < paginas.count,
              versoes.temAlguma(banco: equipe.bancoCloudKit ?? "", dono: equipe.donoDaZonaCloudKit ?? "",
                                zona: equipe.zonaCloudKit ?? "") else {
            return try alteracoes(da: equipe, desde: marcador)
        }
        marcadoresRecebidos.append(marcador)
        leiturasSemConteudo += 1
        let atual = indiceDaPagina
        indiceDaPagina += 1
        let ultima = indiceDaPagina == paginas.count
        var registros: [Data] = []
        var pulados: [String] = []
        var pendentes: [(ChaveDeRegistroCloudKit, Data)] = []
        for dados in paginas[atual] {
            guard let payload = try? PayloadDeConversaCloudKit.decodificar(dados),
                  let (chave, etiqueta) = gravarNaZona(dados, equipe) else { continue }
            let ms = (payload.atualizadoEm.timeIntervalSinceReferenceDate * 1000).rounded(.down)
            if let revisao = versoes.revisao(
                de: chave, etiqueta: etiqueta,
                dataDoRegistro: Date(timeIntervalSinceReferenceDate: ms / 1000)
            ), pular(chave.registro, revisao) {
                pulados.append(chave.registro)
            } else {
                pendentes.append((chave, dados))
            }
        }
        var ignorados = 0
        if !pendentes.isEmpty { leiturasDeConteudo += 1 }
        for (chave, _) in pendentes {
            if apagarEntreLeituras.contains(chave.registro) {
                zona[chave] = nil
                versoes.esquecer(chave)
                continue
            }
            if falharNaSegundaLeitura.contains(chave.registro) {
                versoes.esquecer(chave)
                ignorados += 1
                continue
            }
            if let nova = regravarEntreLeituras[chave.registro] { gravarDeOutroDispositivo(nova, equipe: equipe) }
            guard let (etiqueta, dados) = zona[chave] else { continue }
            bytesBaixados += dados.count
            registros.append(dados)
            versoes.registrar(chave, etiqueta: etiqueta, revisao: VersoesComprovadasCloudKit.revisaoDoPayload(dados))
        }
        if ultima { for nome in removidos { versoes.esquecer(chave(nome, equipe)) } }
        puladosNasBaixas += pulados
        return AlteracoesDeConversasCloudKit(
            registros: registros,
            removidos: ultima ? removidos : [],
            marcador: Data("pagina-\(indiceDaPagina)".utf8),
            haMais: !ultima,
            ignorados: ignorados,
            pulados: pulados
        )
    }

    func definirEntreLeituras(
        apagar: Set<String> = [],
        regravar: [String: Data] = [:],
        falhar: Set<String> = []
    ) {
        apagarEntreLeituras = apagar
        regravarEntreLeituras = regravar
        falharNaSegundaLeitura = falhar
    }

    func emularReferencia(_ valor: Bool) {
        ignorarRevisoesConhecidas = valor
        baixarAnexoAntesDeSalvar = valor
    }

    func remover(id: String, equipe: EquipeDisponivel) {}

    func quantidadeDePaginasLidas() -> Int { indiceDaPagina }
    func ultimoArquivoSalvo() -> Data? { arquivoSalvo }
    func definirFalhaAoSalvar(_ falhar: Bool) { falharAoSalvar = falhar }
}

@Test("Consumidores concorrentes não reenviam operação; snapshot pula revisão substituída")
func filaCloudKitSerializaConsumidoresERevalidaSnapshot() async throws {
    let raiz = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: raiz) }
    let fila = FilaPersistenteCloudKit(url: raiz.appendingPathComponent("fila.json"))
    let espaco = EspacoID()
    let equipe = equipeCloudKitDeTeste(espaco: espaco)
    let primeiro = Arquivo(titulo: "Primeiro", pastaRelativa: "", espaco: espaco)
    var segundo = Arquivo(titulo: "Antigo", pastaRelativa: "", espaco: espaco)
    let transporte = TransporteCloudKitSuspenso()
    let sincronizador = SincronizadorDaBibliotecaCloudKit(transporte: transporte)
    try await fila.agendarEnvio(primeiro, para: equipe)
    try await fila.agendarEnvio(segundo, para: equipe)
    let consumidorA = Task { try await fila.processar(com: sincronizador, ignorarBackoff: true) }
    await transporte.aguardarPrimeiroEnvio()
    let consumidorB = Task { try await fila.processar(com: sincronizador, ignorarBackoff: true) }
    segundo.titulo = "Novo"
    try await fila.agendarEnvio(segundo, para: equipe)
    await transporte.liberar()
    _ = try await consumidorA.value
    _ = try await consumidorB.value
    #expect(await transporte.idsEnviados == [primeiro.id.rawValue.uuidString, segundo.id.rawValue.uuidString])
    #expect(try await fila.operacoesPendentes().isEmpty)
}

private actor TransporteCloudKitSuspenso: TransporteDeConversasCloudKit {
    private(set) var idsEnviados: [String] = []
    private var liberacao: CheckedContinuation<Void, Never>?
    private var inicio: CheckedContinuation<Void, Never>?

    func aguardarPrimeiroEnvio() async {
        if !idsEnviados.isEmpty { return }
        await withCheckedContinuation { inicio = $0 }
    }

    func liberar() { liberacao?.resume(); liberacao = nil }

    func salvar(_ dados: Data, id: String, equipe: EquipeDisponivel) async throws {
        idsEnviados.append(id)
        if idsEnviados.count == 1 {
            await withCheckedContinuation {
                liberacao = $0
                inicio?.resume()
                inicio = nil
            }
        }
    }

    func alteracoes(da equipe: EquipeDisponivel, desde marcador: Data?) -> AlteracoesDeConversasCloudKit {
        AlteracoesDeConversasCloudKit(registros: [], removidos: [], marcador: nil, haMais: false)
    }

    func remover(id: String, equipe: EquipeDisponivel) {}
}

// MARK: - Autenticidade de marcadores, códigos e convites

@Test("Marcador de exclusão só autoriza a limpeza se concluído e criado pelo dono da zona")
func marcadorDeExclusaoExigeDonoDaZona() {
    // O caso legítimo: o dono publicou "concluída".
    #expect(ServicoDeEquipesCloudKit.marcadorAutorizaLimpeza(
        estado: "concluida", criador: "_dono_", donoDaZona: "_dono_"
    ))
    // Qualquer conta cria registros no banco público: um participante (ou
    // ex-participante) não pode mandar os Macs da equipe se limparem.
    #expect(!ServicoDeEquipesCloudKit.marcadorAutorizaLimpeza(
        estado: "concluida", criador: "_outra-conta_", donoDaZona: "_dono_"
    ))
    #expect(!ServicoDeEquipesCloudKit.marcadorAutorizaLimpeza(
        estado: "preparando", criador: "_dono_", donoDaZona: "_dono_"
    ))
    // Sem criador ou sem o dono guardado não há o que conferir: nada é apagado.
    #expect(!ServicoDeEquipesCloudKit.marcadorAutorizaLimpeza(
        estado: "concluida", criador: nil, donoDaZona: "_dono_"
    ))
    #expect(!ServicoDeEquipesCloudKit.marcadorAutorizaLimpeza(
        estado: "concluida", criador: "_dono_", donoDaZona: nil
    ))
}

@Test("Registro de código só vale quando criado pelo dono do compartilhamento")
func registroDeCodigoExigeDonoDoCompartilhamento() {
    #expect(ServicoDeEquipesCloudKit.registroDeCodigoEhDoDono(
        criador: "_dono_", donoDoCompartilhamento: "_dono_"
    ))
    #expect(!ServicoDeEquipesCloudKit.registroDeCodigoEhDoDono(
        criador: "_terceiro_", donoDoCompartilhamento: "_dono_"
    ))
    #expect(!ServicoDeEquipesCloudKit.registroDeCodigoEhDoDono(
        criador: nil, donoDoCompartilhamento: "_dono_"
    ))
    #expect(!ServicoDeEquipesCloudKit.registroDeCodigoEhDoDono(
        criador: "_dono_", donoDoCompartilhamento: nil
    ))
}

private func equipeDeTeste(
    id: String = "produto-a1b2c3",
    espaco: UUID = UUID(),
    dono: String? = "_dono_",
    banco: BancoCloudKitDaEquipe = .compartilhado
) -> EquipeDisponivel {
    EquipeDisponivel(
        id: id,
        nome: "Produto",
        papel: "Membro",
        quantidadeDeMembros: 2,
        espacoID: espaco.uuidString,
        zonaCloudKit: "equipe.\(id)",
        donoDaZonaCloudKit: dono,
        bancoCloudKit: banco.rawValue
    )
}

@Test("Convite não toma o id nem o espaço de uma equipe já conhecida")
func conviteNaoSubstituiEquipeExistente() {
    let pessoal = EspacoID()
    let minha = equipeDeTeste(dono: "__defaultOwner__", banco: .privado)
    let espacoDaMinha = UUID(uuidString: minha.espacoID ?? "") ?? UUID()

    // Mesma equipe, mesma zona e dono: é atualização, não conflito.
    #expect(!EquipesDoUsuario.conflita(minha, com: [minha], espacoPessoal: pessoal))
    // Equipe nova, sem relação com as existentes.
    #expect(!EquipesDoUsuario.conflita(
        equipeDeTeste(id: "vendas-ffffff"), com: [minha], espacoPessoal: pessoal
    ))
    // Convite de outra conta reivindicando o `id` da minha equipe.
    #expect(EquipesDoUsuario.conflita(
        equipeDeTeste(dono: "_atacante_"), com: [minha], espacoPessoal: pessoal
    ))
    // Convite com outro `id`, mas apontando para o espaço da minha equipe:
    // as conversas dela passariam a sincronizar com a zona do remetente.
    #expect(EquipesDoUsuario.conflita(
        equipeDeTeste(id: "outra-000000", espaco: espacoDaMinha, dono: "_atacante_"),
        com: [minha],
        espacoPessoal: pessoal
    ))
    // Nem o espaço pessoal pode ser reivindicado por um convite.
    #expect(EquipesDoUsuario.conflita(
        equipeDeTeste(id: "outra-111111", espaco: pessoal.rawValue, dono: "_atacante_"),
        com: [],
        espacoPessoal: pessoal
    ))
    // Entrada antiga, sem o dono guardado: reentrar na mesma zona atualiza.
    let legada = equipeDeTeste(dono: nil)
    #expect(!EquipesDoUsuario.conflita(equipeDeTeste(), com: [legada], espacoPessoal: pessoal))
}

@Test("Lista de equipes ilegível não é sobrescrita por uma lista vazia")
func listaDeEquipesIlegivelFicaEmQuarentena() throws {
    let nome = "teste-equipes-\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: nome))
    defer { defaults.removePersistentDomain(forName: nome) }
    let ilegivel = Data("{ isto não é uma lista de equipes".utf8)
    defaults.set(ilegivel, forKey: "equipesDoUsuario")

    #expect(EquipesDoUsuario.carregar(em: defaults).isEmpty)
    EquipesDoUsuario.salvar([], em: defaults)

    #expect(defaults.data(forKey: "equipesDoUsuario.ilegivel") == ilegivel)
}

// MARK: - Fila e download tolerantes a falhas

@Test("Fila do iCloud ilegível vai para a quarentena e volta a funcionar")
func filaIlegivelNaoTravaParaSempre() async throws {
    let raiz = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: raiz) }
    let url = raiz.appendingPathComponent("fila.json")
    let espaco = EspacoID()
    let equipe = equipeCloudKitDeTeste(espaco: espaco)

    // Uma operação válida gravada por uma execução anterior…
    let anterior = FilaPersistenteCloudKit(url: url)
    try await anterior.agendarEnvio(Arquivo(titulo: "Boa", pastaRelativa: "", espaco: espaco), para: equipe)
    // …e ao lado dela um item que esta versão não sabe ler.
    let valida = try #require(
        try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [[String: Any]]
    )
    let misturado = valida + [["id": "não é uma operação"]]
    try JSONSerialization.data(withJSONObject: misturado).write(to: url)

    let fila = FilaPersistenteCloudKit(url: url)

    // A legível continua; a fila aceita operações novas em vez de lançar.
    #expect(try await fila.operacoesPendentes().map(\.arquivo?.titulo) == ["Boa"])
    try await fila.agendarEnvio(Arquivo(titulo: "Nova", pastaRelativa: "", espaco: espaco), para: equipe)
    #expect(try await fila.operacoesPendentes().count == 2)
    let quarentena = try #require(fila.quarentena)
    #expect(FileManager.default.fileExists(atPath: quarentena.path))

    // Arquivo que nem JSON é: fila vazia, original preservado.
    let outro = raiz.appendingPathComponent("truncada.json")
    try Data("[{\"id\": \"".utf8).write(to: outro)
    let truncada = FilaPersistenteCloudKit(url: outro)
    #expect(try await truncada.operacoesPendentes().isEmpty)
    #expect(truncada.quarentena != nil)
}

@Test("Falhas do iCloud que repetir não resolve saem das tentativas automáticas")
func classificacaoDeFalhasDaFila() {
    // Remover o que já não existe é o resultado desejado.
    #expect(DestinoDaFalhaCloudKit.classificar(codigos: [.unknownItem], acao: .remover) == .jaConcluida)
    #expect(DestinoDaFalhaCloudKit.classificar(codigos: [.zoneNotFound], acao: .remover) == .jaConcluida)
    // No envio, registro ausente não é sucesso.
    #expect(DestinoDaFalhaCloudKit.classificar(codigos: [.unknownItem], acao: .enviar) == .tentarDeNovo)
    // Sem permissão de escrita ou sem cota: parar e avisar.
    #expect(DestinoDaFalhaCloudKit.classificar(codigos: [.permissionFailure], acao: .enviar) == .bloqueada)
    #expect(DestinoDaFalhaCloudKit.classificar(codigos: [.quotaExceeded], acao: .enviar) == .bloqueada)
    #expect(DestinoDaFalhaCloudKit.classificar(codigos: [.permissionFailure], acao: .remover) == .bloqueada)
    // Rede e servidor: repetir com espera.
    #expect(DestinoDaFalhaCloudKit.classificar(codigos: [.networkUnavailable], acao: .enviar) == .tentarDeNovo)
    #expect(DestinoDaFalhaCloudKit.classificar(FalhaCloudKitFake(), acao: .enviar) == .tentarDeNovo)
}

@Test("Uma conversa ilegível não derruba o download das outras")
func downloadPulaRegistroIlegivel() async throws {
    let espaco = EspacoID()
    let boa = Arquivo(titulo: "Legível", pastaRelativa: "", espaco: espaco)
    let payload = try JSONEncoder().encode(
        PayloadDeConversaCloudKit(arquivo: boa, atualizadoEm: Date(timeIntervalSince1970: 10))
    )
    let transporte = TransporteDeConversasFake(
        paginas: [[Data("{\"versao\": 99, \"campoNovo\": true}".utf8), payload]]
    )
    let sincronizador = SincronizadorDaBibliotecaCloudKit(transporte: transporte)

    let recebidas = try await sincronizador.baixarComVersoes(da: equipeCloudKitDeTeste(espaco: espaco))

    #expect(recebidas.map(\.arquivo.titulo) == ["Legível"])
    #expect(await sincronizador.ignoradasNoUltimoDownload == 1)
}

@Test("Remoto mais novo que a edição local pendente é conflito; mais antigo é só eco")
func conflitoCloudKitDistingueEcoDeEdicaoAlheia() {
    let pendente = Date(timeIntervalSince1970: 2_000)

    #expect(
        PoliticaDeConflitoCloudKit.decidir(
            revisaoRemota: pendente.addingTimeInterval(60),
            revisaoLocalPendente: pendente
        ) == .conflito
    )
    #expect(
        PoliticaDeConflitoCloudKit.decidir(
            revisaoRemota: pendente.addingTimeInterval(-60),
            revisaoLocalPendente: pendente
        ) == .preservarLocalPendente
    )
    #expect(
        PoliticaDeConflitoCloudKit.decidir(
            revisaoRemota: pendente,
            revisaoLocalPendente: nil,
            revisoesEntreguesDaqui: [pendente]
        ) == .ignorarEco
    )
}

@Test("Baixa incremental repassa o marcador entre lotes e relata as conversas apagadas")
func baixaIncrementalRelataRemocoes() async throws {
    let espaco = EspacoID()
    let equipe = equipeCloudKitDeTeste(espaco: espaco)
    let mantida = Arquivo(titulo: "Mantida", pastaRelativa: "", espaco: espaco)
    let apagada = ArquivoID()
    let codificador = JSONEncoder()
    let transporte = TransporteDeConversasFake(
        paginas: [[try codificador.encode(mantida)], []],
        removidos: [apagada.rawValue.uuidString, mantida.id.rawValue.uuidString, "nao-e-uuid"]
    )
    let sincronizador = SincronizadorDaBibliotecaCloudKit(transporte: transporte)
    let anterior = Data("anterior".utf8)

    let baixado = try await sincronizador.baixarAlteracoes(da: equipe, desde: anterior)

    #expect(baixado.conversas.map(\.arquivo.id) == [mantida.id])
    // Alterada e removida na mesma baixa: prevalece a versão que preserva dados.
    #expect(baixado.removidas == [apagada])
    #expect(baixado.marcador == Data("pagina-2".utf8))
    #expect(await transporte.marcadoresRecebidos == [anterior, Data("pagina-1".utf8)])
}

@Test("Marcador de sincronização sobrevive ao relançamento e não vale para outra zona")
func marcadorDeSincronizacaoEhPersistente() async throws {
    let raiz = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    defer { try? FileManager.default.removeItem(at: raiz) }
    let url = raiz.appendingPathComponent("marcadores.json")
    let equipe = equipeCloudKitDeTeste(espaco: EspacoID())
    let marcador = Data("ponto".utf8)

    try await MarcadoresDeSincronizacaoCloudKit(url: url).guardar(marcador, para: equipe)

    let aposRelancamento = MarcadoresDeSincronizacaoCloudKit(url: url)
    #expect(await aposRelancamento.marcador(para: equipe) == marcador)

    var emOutraZona = equipe
    emOutraZona.zonaCloudKit = "equipe.outra"
    #expect(await aposRelancamento.marcador(para: emOutraZona) == nil)

    try await aposRelancamento.descartar(daEquipeComID: equipe.id)
    #expect(await MarcadoresDeSincronizacaoCloudKit(url: url).marcador(para: equipe) == nil)
}

@MainActor
@Test("Conversa apagada por um colega vai para a lixeira local; edição pendente a mantém ativa")
func remocaoRemotaRecolheConversaSemDestruirDados() async throws {
    let raiz = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: raiz) }
    let espaco = EspacoID()
    let equipe = equipeCloudKitDeTeste(espaco: espaco)
    let apagada = Arquivo(titulo: "Apagada pelo colega", pastaRelativa: "", espaco: espaco)
    let emEdicao = Arquivo(titulo: "Com edição local", pastaRelativa: "", espaco: espaco)
    let codificador = JSONEncoder()
    let transporte = TransporteDeConversasFake(
        paginas: [[try codificador.encode(apagada), try codificador.encode(emEdicao)]]
    )
    let fila = FilaPersistenteCloudKit(url: raiz.appendingPathComponent("fila.json"))
    let biblioteca = Biblioteca(
        armazenamento: Armazenamento(raiz: raiz),
        repositorio: SwiftDataRepository(
            modelContainer: try SwiftDataRepository.containerLocal(
                nome: UUID().uuidString,
                emMemoria: true
            )
        ),
        espaco: espaco,
        sincronizadorCloudKit: SincronizadorDaBibliotecaCloudKit(transporte: transporte),
        filaCloudKit: fila
    )
    biblioteca.intervaloDeAtualizacaoDaEquipe = .seconds(3_600)

    await biblioteca.usarEspaco(espaco, equipeCloudKit: equipe)
    #expect(Set(biblioteca.arquivos.map(\.id)) == [apagada.id, emEdicao.id])

    try await fila.agendarEnvio(emEdicao, para: equipe)
    await transporte.preparar(
        paginas: [],
        removidos: [apagada.id.rawValue.uuidString, emEdicao.id.rawValue.uuidString]
    )
    await biblioteca.atualizarEquipeEmSegundoPlano()

    #expect(biblioteca.arquivos.map(\.id) == [emEdicao.id])
    #expect(biblioteca.arquivosNaLixeira.map(\.id) == [apagada.id])
    // A primeira baixa parte do zero; a segunda continua do marcador guardado.
    #expect(await transporte.marcadoresRecebidos == [nil, Data("pagina-1".utf8)])
}

@MainActor
@Test("Biblioteca da equipe vazia ignora marcador herdado e baixa a zona inteira")
func bibliotecaVaziaBaixaZonaInteira() async throws {
    let raiz = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: raiz) }
    let espaco = EspacoID()
    let equipe = equipeCloudKitDeTeste(espaco: espaco)
    try await MarcadoresDeSincronizacaoCloudKit(
        url: raiz
            .appendingPathComponent("CloudKit", isDirectory: true)
            .appendingPathComponent("marcadores-de-sincronizacao.json")
    ).guardar(Data("herdado".utf8), para: equipe)
    let transporte = TransporteDeConversasFake(
        paginas: [[try JSONEncoder().encode(Arquivo(titulo: "Da equipe", pastaRelativa: "", espaco: espaco))]]
    )
    let biblioteca = Biblioteca(
        armazenamento: Armazenamento(raiz: raiz),
        repositorio: SwiftDataRepository(
            modelContainer: try SwiftDataRepository.containerLocal(
                nome: UUID().uuidString,
                emMemoria: true
            )
        ),
        espaco: espaco,
        sincronizadorCloudKit: SincronizadorDaBibliotecaCloudKit(transporte: transporte)
    )
    biblioteca.intervaloDeAtualizacaoDaEquipe = .seconds(3_600)

    await biblioteca.usarEspaco(espaco, equipeCloudKit: equipe)

    #expect(await transporte.marcadoresRecebidos == [nil])
    #expect(biblioteca.arquivos.map(\.titulo) == ["Da equipe"])
}

@MainActor
@Test("Eco do próprio envio não volta por cima do que avançou neste Mac")
func ecoDoProprioEnvioNaoSobrescreveLocal() async throws {
    let raiz = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: raiz) }
    let espaco = EspacoID()
    let equipe = equipeCloudKitDeTeste(espaco: espaco)
    let original = Arquivo(titulo: "Original", pastaRelativa: "", espaco: espaco)
    let transporte = TransporteDeConversasFake(paginas: [[try JSONEncoder().encode(original)]])
    let repositorio = SwiftDataRepository(
        modelContainer: try SwiftDataRepository.containerLocal(
            nome: UUID().uuidString,
            emMemoria: true
        )
    )
    let biblioteca = Biblioteca(
        armazenamento: Armazenamento(raiz: raiz),
        repositorio: repositorio,
        espaco: espaco,
        sincronizadorCloudKit: SincronizadorDaBibliotecaCloudKit(transporte: transporte),
        filaCloudKit: FilaPersistenteCloudKit(url: raiz.appendingPathComponent("fila.json"))
    )
    biblioteca.intervaloDeAtualizacaoDaEquipe = .seconds(3_600)
    await biblioteca.usarEspaco(espaco, equipeCloudKit: equipe)
    let local = try #require(biblioteca.arquivos.first)

    await biblioteca.renomear(local, para: "Enviado daqui")
    // Salvar só agenda o envio; a rede roda numa tarefa à parte.
    await biblioteca.aguardarEnvioCloudKit()
    let enviado = try #require(await transporte.ultimoArquivoSalvo())
    // O pipeline grava progresso no banco local sem passar pela fila.
    var avancado = try #require(try await repositorio.buscarCompleto(id: original.id))
    avancado.titulo = "Avanço local"
    try await repositorio.salvar(avancado)

    await transporte.preparar(paginas: [[enviado]])
    await biblioteca.atualizarEquipeEmSegundoPlano()

    #expect(try await repositorio.buscarCompleto(id: original.id)?.titulo == "Avanço local")
}

@MainActor
@Test("Edições rápidas enviam apenas a revisão final e salvar sem mudanças não envia")
func agruparEdicoesDaMesmaConversa() async throws {
    let raiz = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: raiz) }
    let espaco = EspacoID()
    let equipe = equipeCloudKitDeTeste(espaco: espaco)
    let original = Arquivo(titulo: "Original", pastaRelativa: "", espaco: espaco)
    let transporte = TransporteDeConversasFake(paginas: [[try JSONEncoder().encode(original)]])
    let repositorio = SwiftDataRepository(
        modelContainer: try SwiftDataRepository.containerLocal(
            nome: UUID().uuidString,
            emMemoria: true
        )
    )
    let biblioteca = Biblioteca(
        armazenamento: Armazenamento(raiz: raiz),
        repositorio: repositorio,
        espaco: espaco,
        sincronizadorCloudKit: SincronizadorDaBibliotecaCloudKit(transporte: transporte),
        filaCloudKit: FilaPersistenteCloudKit(url: raiz.appendingPathComponent("fila.json"))
    )
    biblioteca.intervaloDeAtualizacaoDaEquipe = .seconds(3_600)
    await biblioteca.usarEspaco(espaco, equipeCloudKit: equipe)
    let local = try #require(biblioteca.arquivos.first)

    for indice in 0..<10 {
        await biblioteca.renomear(local, para: "Revisão \(indice)")
    }
    await biblioteca.aguardarEnvioCloudKit()
    let dados = try #require(await transporte.ultimoArquivoSalvo())
    let recebido = try PayloadDeConversaCloudKit.decodificar(dados)
    #expect(recebido.arquivo.titulo == "Revisão 9")
    #expect(try await repositorio.buscarCompleto(id: local.id)?.titulo == "Revisão 9")
    #expect(await transporte.tamanhosEnviados == [dados.count])

    await biblioteca.renomear(local, para: "Revisão 9")
    await biblioteca.atualizarTrechos(recebido.arquivo.trechos, de: local)
    await biblioteca.atualizarMetadados(
        local, titulo: "Revisão 9", criadoEm: recebido.arquivo.criadoEm, duracao: recebido.arquivo.duracao
    )
    await biblioteca.aguardarEnvioCloudKit()
    #expect(await transporte.tamanhosEnviados == [dados.count])
}

/// Conversa de 60 s com 12 trechos e 132 palavras temporizadas, a mesma em
/// todas as simulações de equipe do ABR.
private func trechosDeSimulacaoABR() -> [Trecho] {
    let texto = "A equipe vai apresentar os resultados do projeto na próxima reunião"
    let palavras = texto.split(separator: " ").map(String.init)
    return (0..<12).map { indice -> Trecho in
        let inicio = Double(indice) * 5
        let marcas = palavras.enumerated().map { posicao, palavra in
            let instante = inicio + Double(posicao) * 0.4
            return Palavra(start: instante, end: instante + 0.35, texto: palavra)
        }
        return Trecho(start: inicio, end: inicio + 5, texto: texto, speaker: "eu", palavras: marcas)
    }
}

/// Simulação local com três versões e a mesma conversa:
/// - referência (a5bd6b2): JSON, cada revisão enviada antes da edição seguinte,
///   `record(for:)` com o anexo anterior antes de cada envio, e o registro
///   inteiro nas baixas, inclusive o eco do próprio envio;
/// - produção: JSON compatível, revisões agrupadas, eco reconhecido pela etiqueta e pela revisão;
/// - laboratório: como a produção, com o conteúdo `OMZ1`, que clientes
///   anteriores não leem. Não é o padrão do app.
/// Todas usam a fila persistente real e terminam com uma consulta periódica.
@MainActor
@Test("ABR compara o envio individual e agrupado de uma conversa com marcas de palavras")
func simularTrafegoDeEdicoesABR() async throws {
    let espaco = EspacoID()
    let equipe = equipeCloudKitDeTeste(espaco: espaco)
    let trechos = trechosDeSimulacaoABR()
    let conversa = Arquivo(titulo: "Original", criadoEm: Date(timeIntervalSince1970: 1_800_000_000),
                           duracao: 60, pastaRelativa: "", espaco: espaco, trechos: trechos)
    let payload = PayloadDeConversaCloudKit(arquivo: conversa, atualizadoEm: conversa.criadoEm,
                                            midiaDisponivelNaOrigem: false)

    enum Versao: String { case referencia, producao, laboratorio }

    /// Devolve (rx, tx) em bytes de conteúdo.
    func executar(_ versao: Versao, edicoes: Int) async throws -> (Int, Int) {
        let raiz = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: raiz) }
        let formato: PayloadDeConversaCloudKit.Formato = versao == .laboratorio ? .compactadoOMZ1 : .json
        let entrada = try payload.codificar(formato: formato)
        let transporte = TransporteDeConversasFake(paginas: [[entrada]])
        await transporte.emularReferencia(versao == .referencia)
        let biblioteca = Biblioteca(
            armazenamento: Armazenamento(raiz: raiz),
            repositorio: SwiftDataRepository(
                modelContainer: try SwiftDataRepository.containerLocal(nome: UUID().uuidString, emMemoria: true)
            ),
            espaco: espaco,
            sincronizadorCloudKit: SincronizadorDaBibliotecaCloudKit(transporte: transporte, formato: formato),
            filaCloudKit: FilaPersistenteCloudKit(url: raiz.appendingPathComponent("fila.json"))
        )
        biblioteca.intervaloDeAtualizacaoDaEquipe = .seconds(3600)
        await biblioteca.usarEspaco(espaco, equipeCloudKit: equipe)
        let local = try #require(biblioteca.arquivos.first)
        for indice in 1...edicoes {
            await biblioteca.renomear(local, para: "Revisão \(indice)")
            if versao == .referencia { await biblioteca.aguardarEnvioCloudKit() }
        }
        await biblioteca.aguardarEnvioCloudKit()
        let enviado = try #require(await transporte.ultimoArquivoSalvo())
        let final = try PayloadDeConversaCloudKit.decodificar(enviado).arquivo
        #expect(final.titulo == "Revisão \(edicoes)")
        #expect(final.trechos == trechos)
        let enviados = await transporte.enviados
        #expect(enviados.count == (versao == .referencia ? edicoes : 1))
        // Produção grava o JSON que clientes anteriores decodificam diretamente.
        if versao != .laboratorio {
            #expect(enviados.allSatisfy { $0.first == UInt8(ascii: "{") })
            #expect(try JSONDecoder().decode(PayloadDeConversaCloudKit.self, from: enviado).arquivo == final)
        }

        // Consulta periódica: a zona devolve a última versão enviada daqui.
        await transporte.preparar(paginas: [[enviado]])
        await biblioteca.atualizarEquipeEmSegundoPlano()
        #expect(biblioteca.arquivos.first?.titulo == "Revisão \(edicoes)")
        #expect(await transporte.puladosNasBaixas.count == (versao == .referencia ? 0 : 1))
        return (await transporte.bytesBaixados, enviados.map(\.count).reduce(0, +))
    }

    /// Laboratório incremental (`ClienteIncrementalABR`): a mesma biblioteca,
    /// fila e sincronizador; só o que trafega muda para snapshot `OMZ1` com
    /// versão e deltas por campo. Na leitura fria o cache começa vazio; na
    /// quente o cliente já tem a versão inicial de uma sessão anterior.
    func executarIncremental(edicoes: Int, quente: Bool) async throws -> (Int, Int) {
        let raiz = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: raiz) }
        let servidor = ServidorIncrementalABR()
        // Outro dispositivo criou a conversa; os bytes dele não entram na conta.
        let origem = ClienteIncrementalABR(servidor: servidor)
        try await origem.salvar(try payload.codificar(), id: conversa.id.rawValue.uuidString, equipe: equipe)
        let cliente = ClienteIncrementalABR(servidor: servidor)
        if quente { await cliente.copiarCache(de: origem) }
        let biblioteca = Biblioteca(
            armazenamento: Armazenamento(raiz: raiz),
            repositorio: SwiftDataRepository(
                modelContainer: try SwiftDataRepository.containerLocal(nome: UUID().uuidString, emMemoria: true)
            ),
            espaco: espaco,
            sincronizadorCloudKit: SincronizadorDaBibliotecaCloudKit(transporte: cliente),
            filaCloudKit: FilaPersistenteCloudKit(url: raiz.appendingPathComponent("fila.json"))
        )
        biblioteca.intervaloDeAtualizacaoDaEquipe = .seconds(3600)
        await biblioteca.usarEspaco(espaco, equipeCloudKit: equipe)
        let local = try #require(biblioteca.arquivos.first)
        for indice in 1...edicoes {
            await biblioteca.renomear(local, para: "Revisão \(indice)")
        }
        await biblioteca.aguardarEnvioCloudKit()
        #expect(await cliente.deltasAceitos == 1)
        #expect(await cliente.snapshotsEnviados == 0)

        // Um terceiro cliente, sem cache, reconstitui exatamente o último JSON entregue.
        let verificador = ClienteIncrementalABR(servidor: servidor)
        let lidos = try await verificador.alteracoes(da: equipe, desde: nil).registros
        #expect(lidos.count == 1)
        #expect(lidos.first == (await cliente.ultimoJSONRecebido))
        let final = try PayloadDeConversaCloudKit.decodificar(try #require(lidos.first)).arquivo
        #expect(final.titulo == "Revisão \(edicoes)")
        #expect(final.trechos == trechos)

        // Consulta periódica: só a própria versão volta, reconhecida sem conteúdo.
        await biblioteca.atualizarEquipeEmSegundoPlano()
        #expect(biblioteca.arquivos.first?.titulo == "Revisão \(edicoes)")
        #expect(await cliente.pulados.count == 1)
        return (await cliente.rx, await cliente.tx)
    }

    for edicoes in [1, 3, 10] {
        let (rxAntes, txAntes) = try await executar(.referencia, edicoes: edicoes)
        for versao in [Versao.producao, .laboratorio] {
            let (rx, tx) = try await executar(versao, edicoes: edicoes)
            print("ABR equipe versao=\(versao.rawValue) edicoes=\(edicoes) rxAntes=\(rxAntes) txAntes=\(txAntes) rxDepois=\(rx) txDepois=\(tx)")
            #expect(rx + tx < rxAntes + txAntes)
        }
        let (rx, tx) = try await executarIncremental(edicoes: edicoes, quente: false)
        print("ABR equipe versao=incremental edicoes=\(edicoes) rxAntes=\(rxAntes) txAntes=\(txAntes) rxDepois=\(rx) txDepois=\(tx)")
        #expect(rx + tx < rxAntes + txAntes)
        let (rxQuente, txQuente) = try await executarIncremental(edicoes: edicoes, quente: true)
        print("ABR incremental caso=leitura_quente_\(edicoes) rx=\(rxQuente) tx=\(txQuente)")
        #expect(rxQuente + txQuente < rx + tx)
    }
}

@Test("Produção grava JSON legível por clientes anteriores; OMZ1 só quando injetado")
func payloadPadraoEhJSONCompativel() async throws {
    let espaco = EspacoID()
    let equipe = equipeCloudKitDeTeste(espaco: espaco)
    let arquivo = Arquivo(titulo: String(repeating: "Reunião semanal ", count: 40), pastaRelativa: "", espaco: espaco)
    let padrao = TransporteDeConversasFake(paginas: [])
    try await SincronizadorDaBibliotecaCloudKit(transporte: padrao).enviar(arquivo, para: equipe)
    let json = try #require(await padrao.ultimoArquivoSalvo())
    // Decodificação de a5bd6b2: JSONDecoder direto sobre o conteúdo do anexo.
    #expect(try JSONDecoder().decode(PayloadDeConversaCloudKit.self, from: json).arquivo.titulo == arquivo.titulo)

    let laboratorio = TransporteDeConversasFake(paginas: [])
    try await SincronizadorDaBibliotecaCloudKit(transporte: laboratorio, formato: .compactadoOMZ1)
        .enviar(arquivo, para: equipe)
    let compactado = try #require(await laboratorio.ultimoArquivoSalvo())
    #expect(compactado.starts(with: PayloadDeConversaCloudKit.marcaCompactada))
    #expect(compactado.count < json.count)
    #expect(throws: (any Error).self) { try JSONDecoder().decode(PayloadDeConversaCloudKit.self, from: compactado) }

    // O cliente atual lê os dois formatos na mesma baixa.
    let outro = Arquivo(titulo: "Outra", pastaRelativa: "", espaco: espaco)
    let outroJSON = try PayloadDeConversaCloudKit(arquivo: outro, atualizadoEm: Date()).codificar()
    let misto = TransporteDeConversasFake(paginas: [[compactado, outroJSON]])
    let baixadas = try await SincronizadorDaBibliotecaCloudKit(transporte: misto).baixar(da: equipe)
    #expect(Set(baixadas.map(\.titulo)) == [arquivo.titulo, "Outra"])
}

@Test("Eco do próprio envio não baixa o conteúdo; revisão alheia baixa")
func ecoReconhecidoPelaRevisao() async throws {
    let espaco = EspacoID()
    let equipe = equipeCloudKitDeTeste(espaco: espaco)
    let revisao = Date(timeIntervalSinceReferenceDate: 800_000_000.123_456_7)
    let meu = Arquivo(titulo: "Meu", pastaRelativa: "", espaco: espaco)
    let alheio = Arquivo(titulo: "Alheio", pastaRelativa: "", espaco: espaco)
    let dadosAlheio = try PayloadDeConversaCloudKit(arquivo: alheio, atualizadoEm: revisao).codificar()
    let transporte = TransporteDeConversasFake(paginas: [])
    let sincronizador = SincronizadorDaBibliotecaCloudKit(transporte: transporte)
    try await sincronizador.enviar(meu, para: equipe, revisao: revisao)
    let dadosMeu = try #require(await transporte.ultimoArquivoSalvo())
    await transporte.preparar(paginas: [[dadosMeu, dadosAlheio]], removidos: [meu.id.rawValue.uuidString])
    let baixado = try await sincronizador
        .baixarAlteracoes(da: equipe, desde: nil, revisoesConhecidas: [meu.id: [revisao], alheio.id: [revisao]])
    #expect(baixado.conversas.map(\.arquivo.titulo) == ["Alheio"])
    #expect(await transporte.bytesBaixados == dadosAlheio.count)
    #expect(await transporte.puladosNasBaixas == [meu.id.rawValue.uuidString])
    #expect(await transporte.leiturasSemConteudo == 1)
    #expect(await transporte.leiturasDeConteudo == 1)
    // Alterado e removido no mesmo lote: o registro pulado continua ativo.
    #expect(baixado.removidas.isEmpty)
    #expect(baixado.marcador == Data("pagina-1".utf8))

    // Mesma versão, revisão que a biblioteca não tem: baixa.
    await transporte.preparar(paginas: [[dadosMeu]])
    let completo = try await sincronizador
        .baixarAlteracoes(da: equipe, desde: nil, revisoesConhecidas: [meu.id: [revisao.addingTimeInterval(0.0004)]])
    #expect(completo.conversas.map(\.arquivo.titulo) == ["Meu"])
}

@Test("Escrita de outro dispositivo com a mesma revisão não passa por eco")
func escritaConcorrenteNaoEhEco() async throws {
    let espaco = EspacoID()
    let equipe = equipeCloudKitDeTeste(espaco: espaco)
    let revisao = Date(timeIntervalSinceReferenceDate: 800_000_000.123_456_7)
    let meu = Arquivo(titulo: "Meu", pastaRelativa: "", espaco: espaco)
    // A revisão é o relógio de cada dispositivo. As duas datas abaixo caíam
    // na tolerância de 1 ms do filtro anterior, que pulava o conteúdo e
    // avançava o marcador: a edição do colega nunca chegava.
    for desvio in [0, 0.0004] {
        let transporte = TransporteDeConversasFake(paginas: [])
        let sincronizador = SincronizadorDaBibliotecaCloudKit(transporte: transporte)
        try await sincronizador.enviar(meu, para: equipe, revisao: revisao)
        var deOutro = meu
        deOutro.titulo = "Do colega"
        let dadosOutro = try PayloadDeConversaCloudKit(
            arquivo: deOutro, atualizadoEm: revisao.addingTimeInterval(desvio)
        ).codificar()
        await transporte.preparar(paginas: [[dadosOutro]])
        let baixado = try await sincronizador.baixarAlteracoes(
            da: equipe, desde: Data("antes".utf8), revisoesConhecidas: [meu.id: [revisao]]
        )
        #expect(baixado.conversas.map(\.arquivo.titulo) == ["Do colega"])
        #expect(await transporte.puladosNasBaixas.isEmpty)
        #expect(baixado.marcador == Data("pagina-1".utf8))
    }

    // Mesmo nome de registro em outra zona: a prova não vale lá.
    var outraEquipe = equipeCloudKitDeTeste(espaco: espaco)
    outraEquipe.zonaCloudKit = "equipe.outra"
    let transporte = TransporteDeConversasFake(paginas: [])
    let sincronizador = SincronizadorDaBibliotecaCloudKit(transporte: transporte)
    try await sincronizador.enviar(meu, para: equipe, revisao: revisao)
    let dadosMeu = try #require(await transporte.ultimoArquivoSalvo())
    await transporte.preparar(paginas: [[dadosMeu]])
    let outraZona = try await sincronizador.baixarAlteracoes(
        da: outraEquipe, desde: nil, revisoesConhecidas: [meu.id: [revisao]]
    )
    #expect(outraZona.conversas.count == 1)
    #expect(await transporte.leiturasSemConteudo == 0)
}

@Test("Segunda leitura: exclusão, nova versão e falha parcial entre as leituras")
func segundaLeituraDoConteudo() async throws {
    let espaco = EspacoID()
    let equipe = equipeCloudKitDeTeste(espaco: espaco)
    let revisao = Date(timeIntervalSinceReferenceDate: 800_000_000.5)
    let meu = Arquivo(titulo: "Meu", pastaRelativa: "", espaco: espaco)
    let alheio = Arquivo(titulo: "Alheio", pastaRelativa: "", espaco: espaco)
    let nomeAlheio = alheio.id.rawValue.uuidString
    let dadosAlheio = try PayloadDeConversaCloudKit(arquivo: alheio, atualizadoEm: revisao).codificar()
    var alheioNovo = alheio
    alheioNovo.titulo = "Alheio 2"
    let revisaoNova = revisao.addingTimeInterval(1)
    let dadosAlheioNovo = try PayloadDeConversaCloudKit(arquivo: alheioNovo, atualizadoEm: revisaoNova).codificar()

    func preparado() async throws -> (TransporteDeConversasFake, SincronizadorDaBibliotecaCloudKit, Data) {
        let transporte = TransporteDeConversasFake(paginas: [])
        let sincronizador = SincronizadorDaBibliotecaCloudKit(transporte: transporte)
        try await sincronizador.enviar(meu, para: equipe, revisao: revisao)
        let dadosMeu = try #require(await transporte.ultimoArquivoSalvo())
        await transporte.preparar(paginas: [[dadosMeu, dadosAlheio]])
        return (transporte, sincronizador, dadosMeu)
    }
    let conhecidas: [ArquivoID: Set<Date>] = [meu.id: [revisao]]

    // Apagado entre as leituras: não conta como ilegível, o marcador avança
    // e a remoção, posterior a ele, chega na baixa seguinte.
    do {
        let (transporte, sincronizador, _) = try await preparado()
        await transporte.definirEntreLeituras(apagar: [nomeAlheio])
        let baixado = try await sincronizador.baixarAlteracoes(da: equipe, desde: Data("antes".utf8), revisoesConhecidas: conhecidas)
        #expect(baixado.conversas.isEmpty)
        #expect(baixado.marcador == Data("pagina-1".utf8))
        #expect(await sincronizador.ignoradasNoUltimoDownload == 0)
        await transporte.preparar(paginas: [], removidos: [nomeAlheio])
        let seguinte = try await sincronizador.baixarAlteracoes(da: equipe, desde: baixado.marcador, revisoesConhecidas: conhecidas)
        #expect(seguinte.removidas == [alheio.id])
    }

    // Regravado entre as leituras: segue a versão nova; quando ela volta na
    // baixa seguinte e já foi aplicada, a etiqueta lida a comprova.
    do {
        let (transporte, sincronizador, _) = try await preparado()
        await transporte.definirEntreLeituras(regravar: [nomeAlheio: dadosAlheioNovo])
        let baixado = try await sincronizador.baixarAlteracoes(da: equipe, desde: nil, revisoesConhecidas: conhecidas)
        #expect(baixado.conversas.map(\.arquivo.titulo) == ["Alheio 2"])
        await transporte.definirEntreLeituras()
        await transporte.preparar(paginas: [[dadosAlheioNovo]])
        let seguinte = try await sincronizador.baixarAlteracoes(
            da: equipe, desde: baixado.marcador, revisoesConhecidas: [alheio.id: [revisaoNova]]
        )
        #expect(seguinte.conversas.isEmpty)
        #expect(await transporte.puladosNasBaixas.contains(nomeAlheio))
    }

    // Falha de um registro na segunda leitura: o marcador fica onde estava.
    do {
        let (transporte, sincronizador, _) = try await preparado()
        await transporte.definirEntreLeituras(falhar: [nomeAlheio])
        let baixado = try await sincronizador.baixarAlteracoes(da: equipe, desde: Data("antes".utf8), revisoesConhecidas: conhecidas)
        #expect(baixado.conversas.isEmpty)
        #expect(baixado.marcador == Data("antes".utf8))
        #expect(await sincronizador.ignoradasNoUltimoDownload == 1)
    }

    // Sem versão comprovada nesta zona (app reiniciado, cliente anterior):
    // uma leitura só, com conteúdo, como antes.
    let semProva = TransporteDeConversasFake(paginas: [[dadosAlheio]])
    let baixado = try await SincronizadorDaBibliotecaCloudKit(transporte: semProva)
        .baixarAlteracoes(da: equipe, desde: nil, revisoesConhecidas: [alheio.id: [revisao]])
    #expect(baixado.conversas.count == 1)
    #expect(await semProva.leiturasSemConteudo == 0)
}

@Test("OMZ1 respeita o limite, cai para JSON e rejeita conteúdo inconsistente")
func payloadCompactadoLimitesEIntegridade() throws {
    let arquivo = Arquivo(titulo: String(repeating: "Reunião semanal ", count: 40), criadoEm: Date(timeIntervalSince1970: 0),
                          pastaRelativa: "", espaco: EspacoID())
    let payload = PayloadDeConversaCloudKit(arquivo: arquivo, atualizadoEm: Date(timeIntervalSince1970: 0))
    let json = try payload.codificar()
    // Acima do limite segue JSON sem cabeçalho.
    #expect(try payload.codificar(formato: .compactadoOMZ1, limite: json.count - 1) == json)
    // Conteúdo sem ganho de compressão segue JSON.
    let curto = PayloadDeConversaCloudKit(arquivo: Arquivo(titulo: "x", pastaRelativa: "", espaco: EspacoID()),
                                          atualizadoEm: Date(timeIntervalSince1970: 0))
    let curtoCodificado = try curto.codificar(formato: .compactadoOMZ1)
    #expect(curtoCodificado.first == UInt8(ascii: "{") || curtoCodificado.starts(with: PayloadDeConversaCloudKit.marcaCompactada))
    #expect(try PayloadDeConversaCloudKit.decodificar(curtoCodificado) == curto)

    let compactado = try payload.codificar(formato: .compactadoOMZ1)
    #expect(try PayloadDeConversaCloudKit.json(de: compactado) == json)
    // Tamanho declarado acima do limite de leitura.
    #expect(throws: (any Error).self) { try PayloadDeConversaCloudKit.json(de: compactado, limite: json.count - 1) }
    var acimaDe64MiB = PayloadDeConversaCloudKit.marcaCompactada
    withUnsafeBytes(of: UInt32((64 << 20) + 1).littleEndian) { acimaDe64MiB.append(contentsOf: $0) }
    acimaDe64MiB.append(compactado.dropFirst(8))
    #expect(throws: (any Error).self) { try PayloadDeConversaCloudKit.json(de: acimaDe64MiB) }
    // Tamanho declarado menor que o real: a descompressão não passa do declarado.
    var menor = compactado
    menor[4] &-= 1
    #expect(throws: (any Error).self) { try PayloadDeConversaCloudKit.json(de: menor) }
    // Fluxo truncado.
    #expect(throws: (any Error).self) { try PayloadDeConversaCloudKit.json(de: compactado.dropLast(8)) }
}

@Test("Payload compactado rejeita tamanho divergente e aceita JSON antigo")
func payloadCompactadoValidaCabecalho() throws {
    let arquivo = Arquivo(titulo: String(repeating: "Reunião semanal ", count: 40), criadoEm: Date(timeIntervalSince1970: 0),
                          pastaRelativa: "", espaco: EspacoID())
    let payload = PayloadDeConversaCloudKit(arquivo: arquivo, atualizadoEm: Date(timeIntervalSince1970: 0))
    let compactado = try payload.codificar(formato: .compactadoOMZ1)
    #expect(compactado.starts(with: PayloadDeConversaCloudKit.marcaCompactada))
    #expect(try PayloadDeConversaCloudKit.decodificar(compactado) == payload)
    #expect(try PayloadDeConversaCloudKit.decodificar(JSONEncoder().encode(payload)) == payload)
    var adulterado = compactado
    adulterado[PayloadDeConversaCloudKit.marcaCompactada.count] &+= 1
    #expect(throws: (any Error).self) { try PayloadDeConversaCloudKit.decodificar(adulterado) }
    #expect(throws: (any Error).self) {
        try PayloadDeConversaCloudKit.decodificar(PayloadDeConversaCloudKit.marcaCompactada + Data([1, 0, 0, 0]))
    }
}

// MARK: - ABR laboratório: snapshot compactado e deltas versionados

/// Protocolo experimental, só no alvo de testes. Cada conversa tem um snapshot
/// `OMZ1` com número de versão e resumo do JSON, seguido de deltas por campo
/// do JSON. Nada disso existe no app, no esquema do CloudKit nem no formato de
/// produção. Todos os bytes que o protocolo define entram na conta, inclusive
/// nomes de registro, versões, confirmações e pedidos, que a referência e a
/// produção não contam.
enum ProtocoloIncrementalABR {
    static let marcaSnapshot = Data("OMS1".utf8)
    static let marcaDelta = Data("OMD1".utf8)
    /// Nome de um registro de conversa: UUID em texto.
    static let nome = 36
    /// Marca, versão e resumo de 16 bytes.
    static let cabecalhoDoSnapshot = 24
    /// Marca, versão base, versão nova, resumo e indicador de compressão.
    static let cabecalhoDoDelta = 29

    enum Erro: Error { case formato, resumo }

    /// JSON canônico: o mesmo `codificar()` do app, com chaves ordenadas.
    static func canonico(_ dados: Data) throws -> Data {
        try PayloadDeConversaCloudKit.decodificar(dados).codificar()
    }

    static func resumo(_ json: Data) -> Data { Data(SHA256.hash(data: json).prefix(16)) }

    static func inteiro(_ valor: Int) -> Data {
        withUnsafeBytes(of: UInt32(valor).littleEndian) { Data($0) }
    }

    static func inteiro(em dados: Data, _ posicao: Int) -> Int {
        dados[posicao..<posicao + 4].enumerated().reduce(0) { $0 | Int($1.element) << ($1.offset * 8) }
    }

    static func snapshot(_ json: Data, versao: Int) throws -> Data {
        let payload = try PayloadDeConversaCloudKit.decodificar(json)
        let canonico = try payload.codificar()
        return marcaSnapshot + inteiro(versao) + resumo(canonico)
            + (try payload.codificar(formato: .compactadoOMZ1))
    }

    static func lerSnapshot(_ bruto: Data) throws -> (versao: Int, json: Data) {
        let dados = Data(bruto)
        guard dados.starts(with: marcaSnapshot), dados.count > cabecalhoDoSnapshot else { throw Erro.formato }
        let json = try canonico(Data(dados.dropFirst(cabecalhoDoSnapshot)))
        guard resumo(json) == dados[8..<24] else { throw Erro.resumo }
        return (inteiro(em: dados, 4), json)
    }

    static func versoes(doDelta dados: Data) -> (base: Int, nova: Int) {
        let dados = Data(dados)
        return (inteiro(em: dados, 4), inteiro(em: dados, 8))
    }

    /// Operações `[caminho, valor]` (troca) ou `[caminho]` (remoção) que
    /// levam `base` a `novo`. Listas de tamanhos diferentes vão inteiras.
    static func operacoes(de base: Data, para novo: Data) throws -> [[Any]] {
        var operacoes: [[Any]] = []
        diferenca(try JSONSerialization.jsonObject(with: base), try JSONSerialization.jsonObject(with: novo),
                  [], &operacoes)
        return operacoes
    }

    private static func diferenca(_ a: Any, _ b: Any, _ caminho: [Any], _ operacoes: inout [[Any]]) {
        if let da = a as? [String: Any], let db = b as? [String: Any] {
            for chave in Set(da.keys).union(db.keys).sorted() {
                switch (da[chave], db[chave]) {
                case let (x?, y?): diferenca(x, y, caminho + [chave], &operacoes)
                case (_?, nil): operacoes.append([caminho + [chave]])
                case let (nil, y?): operacoes.append([caminho + [chave], y])
                case (nil, nil): break
                }
            }
        } else if let la = a as? [Any], let lb = b as? [Any], la.count == lb.count {
            for indice in la.indices { diferenca(la[indice], lb[indice], caminho + [indice], &operacoes) }
        } else if !(a as AnyObject).isEqual(b) {
            operacoes.append([caminho, b])
        }
    }

    static func aplicar(_ operacoes: [[Any]], em json: Data) throws -> Data {
        var raiz = try JSONSerialization.jsonObject(with: json)
        for operacao in operacoes {
            guard let caminho = operacao.first as? [Any] else { throw Erro.formato }
            raiz = try definir(raiz, caminho[...], operacao.count > 1 ? operacao[1] : nil)
        }
        return try canonico(try JSONSerialization.data(withJSONObject: raiz))
    }

    private static func definir(_ no: Any, _ caminho: ArraySlice<Any>, _ valor: Any?) throws -> Any {
        guard let passo = caminho.first else {
            guard let valor else { throw Erro.formato }
            return valor
        }
        let resto = caminho.dropFirst()
        if let chave = passo as? String, var objeto = no as? [String: Any] {
            if resto.isEmpty, valor == nil {
                objeto[chave] = nil
            } else if resto.isEmpty {
                objeto[chave] = valor
            } else {
                guard let filho = objeto[chave] else { throw Erro.formato }
                objeto[chave] = try definir(filho, resto, valor)
            }
            return objeto
        }
        if let indice = passo as? Int, var lista = no as? [Any], lista.indices.contains(indice) {
            lista[indice] = try definir(lista[indice], resto, valor)
            return lista
        }
        throw Erro.formato
    }

    static func delta(de base: Data, para novo: Data, versaoBase: Int) throws -> Data {
        let corpo = try JSONSerialization.data(withJSONObject: try operacoes(de: base, para: novo), options: [.sortedKeys])
        let compactado = (try? (corpo as NSData).compressed(using: .lzfse) as Data).flatMap { $0.count < corpo.count ? $0 : nil }
        return marcaDelta + inteiro(versaoBase) + inteiro(versaoBase + 1) + resumo(novo)
            + Data([compactado == nil ? 0 : 1]) + (compactado ?? corpo)
    }

    /// Aplica um delta e confere o resumo do resultado.
    static func aplicar(delta bruto: Data, em json: Data) throws -> Data {
        let dados = Data(bruto)
        guard dados.starts(with: marcaDelta), dados.count > cabecalhoDoDelta else { throw Erro.formato }
        var corpo = Data(dados.dropFirst(cabecalhoDoDelta))
        if dados[28] == 1 { corpo = try (corpo as NSData).decompressed(using: .lzfse) as Data }
        guard let operacoes = try JSONSerialization.jsonObject(with: corpo) as? [[Any]] else { throw Erro.formato }
        let resultado = try aplicar(operacoes, em: json)
        guard resumo(resultado) == dados[12..<28] else { throw Erro.resumo }
        return resultado
    }

    /// Mescla em três vias: as operações locais entram sobre o remoto. Num
    /// caminho alterado dos dois lados vence a revisão (`atualizadoEm`) mais
    /// nova, a mesma regra de `PoliticaDeConflitoCloudKit`.
    static func mesclar(base: Data, remoto: Data, local: Data) throws -> (json: Data, conflitos: Int) {
        let remotas = try operacoes(de: base, para: remoto).map { ($0[0] as? [Any] ?? []).map { "\($0)" } }
        let locais = try operacoes(de: base, para: local)
        let localMaisNovo = try PayloadDeConversaCloudKit.decodificar(local).atualizadoEm
            >= PayloadDeConversaCloudKit.decodificar(remoto).atualizadoEm
        var aceitas: [[Any]] = []
        var conflitos = 0
        for operacao in locais {
            let caminho = (operacao[0] as? [Any] ?? []).map { "\($0)" }
            let disputado = remotas.contains { outro in
                outro.starts(with: caminho) || caminho.starts(with: outro)
            }
            if disputado, caminho != ["atualizadoEm"] { conflitos += 1 }
            if !disputado || localMaisNovo { aceitas.append(operacao) }
        }
        return (try aplicar(aceitas, em: remoto), conflitos)
    }
}

/// Zona simulada do protocolo incremental. Como o CloudKit, guarda bytes e
/// não interpreta o conteúdo; só confere a versão base de cada delta.
actor ServidorIncrementalABR {
    struct Entrada: Sendable {
        let nome: String
        let versao: Int
        let versaoDoSnapshot: Int
        /// Gravações do campo JSON por um cliente antigo ou em modo JSON; 0 sem JSON.
        let versaoJSON: Int
        let apagado: Bool
        /// Nome, três versões e o indicador de exclusão.
        var bytes: Int { ProtocoloIncrementalABR.nome + 12 + 1 }
    }

    enum Envio: Sendable {
        /// Tamanho do snapshot e soma dos deltas desde ele, para a compactação.
        case aceito(snapshot: Int, deltas: Int)
        case conflito(versaoAtual: Int)
    }

    private struct Registro {
        var versao: Int
        var snapshot: Data
        var versaoDoSnapshot: Int
        var deltas: [Data] = []
        var json: Data?
        var versaoJSON = 0
        var apagado = false
        var sequencia: Int
    }

    private var registros: [String: Registro] = [:]
    private var sequencia = 0

    private func tocar(_ nome: String) {
        sequencia += 1
        registros[nome]?.sequencia = sequencia
    }

    func listar(desde: Int) -> (entradas: [Entrada], ate: Int) {
        let entradas = registros.filter { $0.value.sequencia > desde }
            .sorted { $0.value.sequencia < $1.value.sequencia }
            .map { Entrada(nome: $0.key, versao: $0.value.versao, versaoDoSnapshot: $0.value.versaoDoSnapshot,
                           versaoJSON: $0.value.versaoJSON, apagado: $0.value.apagado) }
        return (entradas, sequencia)
    }

    func existe(_ nome: String) -> Bool { registros[nome].map { !$0.apagado } ?? false }
    func snapshot(_ nome: String) -> Data? { registros[nome]?.snapshot }
    func json(_ nome: String) -> Data? { registros[nome]?.json }

    /// Deltas posteriores a `versao`, ou nulo se ela é anterior ao snapshot.
    func deltas(_ nome: String, desde versao: Int) -> [Data]? {
        guard let registro = registros[nome], versao >= registro.versaoDoSnapshot,
              versao <= registro.versao else { return nil }
        return Array(registro.deltas.dropFirst(versao - registro.versaoDoSnapshot))
    }

    func criar(_ nome: String, snapshot: Data) -> Bool {
        guard registros[nome] == nil else { return false }
        registros[nome] = Registro(versao: 1, snapshot: snapshot, versaoDoSnapshot: 1, sequencia: 0)
        tocar(nome)
        return true
    }

    /// Aceita só um delta sobre a versão atual e sem JSON mais novo na zona.
    func anexar(_ nome: String, delta: Data) -> Envio {
        guard var registro = registros[nome], !registro.apagado else { return .conflito(versaoAtual: 0) }
        let (base, nova) = ProtocoloIncrementalABR.versoes(doDelta: delta)
        guard registro.json == nil, base == registro.versao, nova == base + 1 else {
            return .conflito(versaoAtual: registro.versao)
        }
        registro.versao = nova
        registro.deltas.append(delta)
        registros[nome] = registro
        tocar(nome)
        return .aceito(snapshot: registro.snapshot.count, deltas: registro.deltas.map(\.count).reduce(0, +))
    }

    /// Troca o snapshot por um da versão atual e descarta os deltas anteriores.
    func compactar(_ nome: String, snapshot: Data) -> Bool {
        let versao = (try? ProtocoloIncrementalABR.lerSnapshot(snapshot).versao) ?? -1
        guard var registro = registros[nome], versao == registro.versao else { return false }
        registro.snapshot = snapshot
        registro.versaoDoSnapshot = versao
        registro.deltas = []
        registros[nome] = registro
        return true
    }

    /// Cliente que só conhece o JSON: grava o campo do anexo e não mexe na versão.
    func gravarJSON(_ nome: String, _ json: Data) {
        registros[nome]?.json = json
        registros[nome]?.versaoJSON += 1
        tocar(nome)
    }

    func apagar(_ nome: String) {
        registros[nome]?.apagado = true
        tocar(nome)
    }
}

/// Cliente do laboratório no lugar do transporte do app. Recebe o JSON que o
/// sincronizador real produz, transmite snapshot ou delta e devolve ao
/// sincronizador o JSON reconstituído. `rx` e `tx` somam os bytes do protocolo.
actor ClienteIncrementalABR: TransporteDeConversasCloudKit {
    struct Copia: Sendable {
        var versao: Int
        var versaoJSON: Int
        var json: Data
        /// O conteúdo é exatamente o que este cliente entregou.
        var enviadaDaqui: Bool
    }

    private let servidor: ServidorIncrementalABR
    private(set) var cache: [String: Copia] = [:]
    private(set) var rx = 0
    private(set) var tx = 0
    private(set) var deltasAceitos = 0
    private(set) var snapshotsEnviados = 0
    private(set) var conflitos = 0
    private(set) var recuperacoes = 0
    private(set) var pulados: [String] = []
    private(set) var ultimoJSONRecebido: Data?
    /// Ativado ao encontrar JSON de um cliente antigo: daí em diante envia o JSON inteiro.
    private(set) var modoJSON = false
    private var marcador: Data?

    init(servidor: ServidorIncrementalABR) { self.servidor = servidor }

    func copiarCache(de outro: ClienteIncrementalABR) async {
        cache = await outro.cache.mapValues { var copia = $0; copia.enviadaDaqui = false; return copia }
    }

    func zerarContadores() { rx = 0; tx = 0 }
    func perderCache() { cache = [:]; marcador = nil }
    func conteudo(_ nome: String) -> Data? { cache[nome]?.json }

    /// Simula um cache local corrompido sem alterar a versão registrada. A
    /// duração não é tocada pelos deltas do teste, então a divergência persiste.
    func corromperCache(_ nome: String) throws {
        guard let copia = cache[nome] else { return }
        var payload = try PayloadDeConversaCloudKit.decodificar(copia.json)
        var arquivo = payload.arquivo
        arquivo.duracao += 1
        payload = PayloadDeConversaCloudKit(arquivo: arquivo, atualizadoEm: payload.atualizadoEm,
                                            midiaDisponivelNaOrigem: payload.midiaDisponivelNaOrigem)
        cache[nome]?.json = try payload.codificar()
    }

    func salvar(_ dados: Data, id nome: String, equipe: EquipeDisponivel) async throws {
        var novo = try ProtocoloIncrementalABR.canonico(dados)
        let recebido = novo
        ultimoJSONRecebido = recebido
        for _ in 0..<5 {
            if modoJSON {
                tx += ProtocoloIncrementalABR.nome + novo.count
                await servidor.gravarJSON(nome, novo)
                rx += 4
                let entrada = await servidor.listar(desde: 0).entradas.first { $0.nome == nome }
                cache[nome] = Copia(versao: entrada?.versao ?? 0, versaoJSON: entrada?.versaoJSON ?? 0,
                                    json: novo, enviadaDaqui: novo == recebido)
                return
            }
            guard let copia = cache[nome] else {
                if await servidor.existe(nome) {
                    // Cache perdido com a conversa já na zona: lê antes de enviar.
                    rx += 1
                    try await atualizar(nome)
                    continue
                }
                let snapshot = try ProtocoloIncrementalABR.snapshot(novo, versao: 1)
                tx += ProtocoloIncrementalABR.nome + snapshot.count
                rx += 1
                guard await servidor.criar(nome, snapshot: snapshot) else { continue }
                snapshotsEnviados += 1
                cache[nome] = Copia(versao: 1, versaoJSON: 0, json: novo, enviadaDaqui: novo == recebido)
                return
            }
            if copia.json == novo { return }
            let delta = try ProtocoloIncrementalABR.delta(de: copia.json, para: novo, versaoBase: copia.versao)
            tx += ProtocoloIncrementalABR.nome + delta.count
            switch await servidor.anexar(nome, delta: delta) {
            case let .aceito(tamanhoDoSnapshot, somaDosDeltas):
                rx += 8
                deltasAceitos += 1
                cache[nome] = Copia(versao: copia.versao + 1, versaoJSON: copia.versaoJSON,
                                    json: novo, enviadaDaqui: novo == recebido)
                // Compacta quando os deltas passam de um quarto do snapshot.
                if 4 * somaDosDeltas > tamanhoDoSnapshot {
                    let snapshot = try ProtocoloIncrementalABR.snapshot(novo, versao: copia.versao + 1)
                    tx += ProtocoloIncrementalABR.nome + snapshot.count
                    rx += 1
                    if await servidor.compactar(nome, snapshot: snapshot) { snapshotsEnviados += 1 }
                }
                return
            case .conflito:
                rx += 4
                let base = copia.json
                try await atualizar(nome)
                guard let remoto = cache[nome]?.json else { return }
                let mescla = try ProtocoloIncrementalABR.mesclar(base: base, remoto: remoto, local: novo)
                conflitos += 1
                novo = mescla.json
            }
        }
        throw ProtocoloIncrementalABR.Erro.formato
    }

    /// Lê a entrada atual de um registro e traz o conteúdo para o cache.
    private func atualizar(_ nome: String) async throws {
        tx += 4
        let (entradas, _) = await servidor.listar(desde: 0)
        guard let entrada = entradas.first(where: { $0.nome == nome }) else { return }
        rx += entrada.bytes
        _ = try await sincronizar(entrada)
    }

    /// Atualiza o cache até a versão da entrada: JSON de cliente antigo,
    /// deltas sobre a cópia local ou, sem cópia utilizável, snapshot e deltas.
    private func sincronizar(_ entrada: ServidorIncrementalABR.Entrada) async throws -> Data {
        let nome = entrada.nome
        if entrada.versaoJSON > 0 {
            if let copia = cache[nome], copia.versaoJSON == entrada.versaoJSON { return copia.json }
            tx += ProtocoloIncrementalABR.nome
            let bruto = await servidor.json(nome) ?? Data()
            rx += bruto.count
            let json = try ProtocoloIncrementalABR.canonico(bruto)
            modoJSON = true
            cache[nome] = Copia(versao: entrada.versao, versaoJSON: entrada.versaoJSON, json: json, enviadaDaqui: false)
            return json
        }
        if let copia = cache[nome], copia.versao == entrada.versao { return copia.json }
        if let copia = cache[nome], copia.versao < entrada.versao, copia.versao >= entrada.versaoDoSnapshot {
            tx += ProtocoloIncrementalABR.nome + 4
            let deltas = await servidor.deltas(nome, desde: copia.versao) ?? []
            rx += deltas.map(\.count).reduce(0, +)
            do {
                let json = try deltas.reduce(copia.json) { try ProtocoloIncrementalABR.aplicar(delta: $1, em: $0) }
                cache[nome] = Copia(versao: entrada.versao, versaoJSON: 0, json: json, enviadaDaqui: false)
                return json
            } catch {
                // Resumo divergente: a cópia local não serve, recomeça do snapshot.
                recuperacoes += 1
            }
        }
        tx += ProtocoloIncrementalABR.nome
        let bruto = await servidor.snapshot(nome) ?? Data()
        rx += bruto.count
        let (versaoDoSnapshot, inicial) = try ProtocoloIncrementalABR.lerSnapshot(bruto)
        var json = inicial
        if versaoDoSnapshot < entrada.versao {
            tx += ProtocoloIncrementalABR.nome + 4
            let deltas = await servidor.deltas(nome, desde: versaoDoSnapshot) ?? []
            rx += deltas.map(\.count).reduce(0, +)
            json = try deltas.reduce(json) { try ProtocoloIncrementalABR.aplicar(delta: $1, em: $0) }
        }
        cache[nome] = Copia(versao: entrada.versao, versaoJSON: 0, json: json, enviadaDaqui: false)
        return json
    }

    private func listar(
        desde marcador: Data?,
        pular: (@Sendable (String, Date) -> Bool)?
    ) async throws -> AlteracoesDeConversasCloudKit {
        let desde = marcador.map { ProtocoloIncrementalABR.inteiro(em: Data($0), 0) } ?? 0
        tx += 4
        let (entradas, ate) = await servidor.listar(desde: desde)
        rx += 4 + entradas.map(\.bytes).reduce(0, +)
        var registros: [Data] = []
        var removidos: [String] = []
        var puladosAgora: [String] = []
        for entrada in entradas {
            if entrada.apagado {
                cache[entrada.nome] = nil
                if marcador != nil { removidos.append(entrada.nome) }
                continue
            }
            let anterior = cache[entrada.nome]
            let json = try await sincronizar(entrada)
            if let anterior, anterior.enviadaDaqui, anterior.versao == entrada.versao,
               anterior.versaoJSON == entrada.versaoJSON, let pular,
               pular(entrada.nome, try PayloadDeConversaCloudKit.decodificar(json).atualizadoEm) {
                puladosAgora.append(entrada.nome)
                continue
            }
            registros.append(json)
        }
        pulados += puladosAgora
        let proximo = ProtocoloIncrementalABR.inteiro(ate)
        self.marcador = proximo
        return AlteracoesDeConversasCloudKit(registros: registros, removidos: removidos, marcador: proximo,
                                             haMais: false, pulados: puladosAgora)
    }

    func alteracoes(da equipe: EquipeDisponivel, desde marcador: Data?) async throws -> AlteracoesDeConversasCloudKit {
        try await listar(desde: marcador, pular: nil)
    }

    func alteracoes(
        da equipe: EquipeDisponivel,
        desde marcador: Data?,
        pular: @escaping @Sendable (String, Date) -> Bool
    ) async throws -> AlteracoesDeConversasCloudKit {
        try await listar(desde: marcador, pular: pular)
    }

    /// Próxima baixa a partir do último marcador deste cliente.
    func novidades(_ equipe: EquipeDisponivel, pular: (@Sendable (String, Date) -> Bool)? = nil)
        async throws -> AlteracoesDeConversasCloudKit {
        try await listar(desde: marcador, pular: pular)
    }

    func remover(id nome: String, equipe: EquipeDisponivel) async throws {
        tx += ProtocoloIncrementalABR.nome
        await servidor.apagar(nome)
        rx += 1
        cache[nome] = nil
    }
}

@Test("ABR laboratório: deltas reconstituem o conteúdo em conflito, eco, recuperação, exclusão e cliente antigo")
func protocoloIncrementalABRCasos() async throws {
    let espaco = EspacoID()
    let equipe = equipeCloudKitDeTeste(espaco: espaco)
    let trechos = trechosDeSimulacaoABR()
    let conversa = Arquivo(titulo: "Original", criadoEm: Date(timeIntervalSince1970: 1_800_000_000),
                           duracao: 60, pastaRelativa: "", espaco: espaco, trechos: trechos)
    let nome = conversa.id.rawValue.uuidString
    func json(_ arquivo: Arquivo, _ segundos: TimeInterval) throws -> Data {
        try PayloadDeConversaCloudKit(arquivo: arquivo, atualizadoEm: conversa.criadoEm.addingTimeInterval(segundos),
                                      midiaDisponivelNaOrigem: false).codificar()
    }
    func registrar(_ caso: String, _ cliente: ClienteIncrementalABR) async {
        print("ABR incremental caso=\(caso) rx=\(await cliente.rx) tx=\(await cliente.tx)")
    }
    let jsonInicial = try json(conversa, 0)
    let servidor = ServidorIncrementalABR()
    let a = ClienteIncrementalABR(servidor: servidor)
    let b = ClienteIncrementalABR(servidor: servidor)
    try await a.salvar(jsonInicial, id: nome, equipe: equipe)
    #expect(try await b.novidades(equipe).registros == [jsonInicial])
    _ = try await a.novidades(equipe)

    // Conflito em campos diferentes: os dois partem da versão 1.
    var deA = conversa
    deA.titulo = "Título de A"
    var deB = conversa
    deB.trechos[3] = Trecho(id: trechos[3].id, start: trechos[3].start, end: trechos[3].end,
                            texto: "Texto corrigido por B", speaker: "eu", palavras: trechos[3].palavras)
    try await a.salvar(try json(deA, 10), id: nome, equipe: equipe)
    await b.zerarContadores()
    try await b.salvar(try json(deB, 20), id: nome, equipe: equipe)
    var ambos = deA
    ambos.trechos = deB.trechos
    #expect(await b.conflitos == 1)
    #expect(await b.conteudo(nome) == (try json(ambos, 20)))
    await registrar("conflito", b)
    // A recebe a mescla só com o delta e chega ao mesmo JSON.
    await a.zerarContadores()
    #expect(try await a.novidades(equipe).registros == [try json(ambos, 20)])
    #expect(await a.rx < 1_000)
    await registrar("delta_recebido", a)

    // Mesmo campo: vence a revisão mais nova; o envio mais antigo não sobrescreve.
    var tituloA = ambos
    tituloA.titulo = "A, mais nova"
    var tituloB = ambos
    tituloB.titulo = "B, mais antiga"
    try await a.salvar(try json(tituloA, 40), id: nome, equipe: equipe)
    try await b.salvar(try json(tituloB, 30), id: nome, equipe: equipe)
    #expect(await b.conflitos == 2)
    #expect(await b.conteudo(nome) == (try json(tituloA, 40)))

    // Eco: a própria versão volta na consulta e não é baixada.
    await a.zerarContadores()
    let eco = try await a.novidades(equipe) { _, _ in true }
    #expect(eco.registros.isEmpty && eco.pulados == [nome])
    #expect(await a.rx == 4 + ServidorIncrementalABR.Entrada(nome: nome, versao: 0, versaoDoSnapshot: 0,
                                                              versaoJSON: 0, apagado: false).bytes)
    await registrar("eco", a)

    // Cache corrompido: o resumo do delta não confere e o cliente volta ao snapshot.
    var outraEdicao = tituloA
    outraEdicao.titulo = "Depois da corrupção"
    try await b.salvar(try json(outraEdicao, 50), id: nome, equipe: equipe)
    try await a.corromperCache(nome)
    await a.zerarContadores()
    #expect(try await a.novidades(equipe).registros == [try json(outraEdicao, 50)])
    #expect(await a.recuperacoes == 1)
    await registrar("recuperacao", a)

    // Perda de cache: leitura fria de snapshot e deltas, com o mesmo resultado.
    await a.perderCache()
    await a.zerarContadores()
    #expect(try await a.novidades(equipe).registros == [try json(outraEdicao, 50)])
    await registrar("perda_de_cache", a)

    // Muitos envios separados: a compactação limita a leitura fria.
    for indice in 1...40 {
        var editado = outraEdicao
        editado.titulo = "Envio \(indice)"
        try await b.salvar(try json(editado, 60 + Double(indice)), id: nome, equipe: equipe)
    }
    #expect(await b.snapshotsEnviados > 0)
    let frio = ClienteIncrementalABR(servidor: servidor)
    var ultimo = outraEdicao
    ultimo.titulo = "Envio 40"
    #expect(try await frio.novidades(equipe).registros == [try json(ultimo, 100)])
    let snapshotAtual = try #require(await servidor.snapshot(nome))
    #expect(await frio.rx < snapshotAtual.count * 5 / 4 + 500)
    await registrar("leitura_fria_apos_40_envios", frio)
    await registrar("escrita_de_40_envios", b)

    // Cliente antigo grava o JSON inteiro: os clientes novos leem esse JSON,
    // passam a gravar JSON e deixam de economizar nessa zona.
    var antigo = ultimo
    antigo.titulo = "Gravado por um cliente antigo"
    let jsonAntigo = try json(antigo, 200)
    await servidor.gravarJSON(nome, jsonAntigo)
    await a.zerarContadores()
    #expect(try await a.novidades(equipe).registros == [jsonAntigo])
    #expect(await a.modoJSON)
    var depoisDoAntigo = antigo
    depoisDoAntigo.titulo = "Resposta de um cliente novo"
    try await a.salvar(try json(depoisDoAntigo, 210), id: nome, equipe: equipe)
    #expect(await servidor.json(nome) == (try json(depoisDoAntigo, 210)))
    #expect(await a.rx + a.tx > 2 * jsonAntigo.count)
    await registrar("cliente_antigo", a)
    // Um cliente novo que tentava um delta encontra o JSON, mescla e também grava JSON.
    try await b.salvar(try json(outraEdicao, 220), id: nome, equipe: equipe)
    #expect(await b.modoJSON)

    // Exclusão: chega como remoção, sem conteúdo, e limpa o cache.
    try await b.remover(id: nome, equipe: equipe)
    await a.zerarContadores()
    let remocao = try await a.novidades(equipe)
    #expect(remocao.removidos == [nome] && remocao.registros.isEmpty)
    #expect(await a.conteudo(nome) == nil)
    await registrar("exclusao", a)
}
