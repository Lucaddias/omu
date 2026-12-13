import Foundation
import PapagaioCore
import Testing
@testable import Papagaio

@MainActor
@Test("Ignorar, restaurar e apagar reunião sobrevivem ao relançamento")
func estadoDasPendenciasDoCalendarPersiste() throws {
    let suite = "EstadoCalendarTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let agora = Date()
    let evento = eventoCalendar(id: "planejamento", data: agora.addingTimeInterval(3_600))

    let primeiraExecucao = GoogleCalendarViewModel(defaults: defaults)
    primeiraExecucao.aplicar(eventos: [evento], biblioteca: nil, agora: agora)
    let pendente = try #require(primeiraExecucao.reunioesPendentes.first)
    primeiraExecucao.ignorarPendente(pendente)

    let segundaExecucao = GoogleCalendarViewModel(defaults: defaults)
    segundaExecucao.aplicar(eventos: [evento], biblioteca: nil, agora: agora)
    #expect(segundaExecucao.reunioesPendentes.isEmpty)
    #expect(segundaExecucao.reunioesIgnoradas.map(\.id) == ["planejamento"])

    segundaExecucao.restaurarPendente(pendente)
    #expect(segundaExecucao.reunioesPendentes.map(\.id) == ["planejamento"])
    #expect(segundaExecucao.reunioesIgnoradas.isEmpty)

    let terceiraExecucao = GoogleCalendarViewModel(defaults: defaults)
    terceiraExecucao.aplicar(eventos: [evento], biblioteca: nil, agora: agora)
    #expect(terceiraExecucao.reunioesPendentes.map(\.id) == ["planejamento"])
    terceiraExecucao.ignorarPendente(pendente)
    terceiraExecucao.apagarPendenteDefinitivamente(pendente)

    let quartaExecucao = GoogleCalendarViewModel(defaults: defaults)
    quartaExecucao.aplicar(eventos: [evento], biblioteca: nil, agora: agora)
    #expect(quartaExecucao.reunioesPendentes.isEmpty)
    #expect(quartaExecucao.reunioesIgnoradas.isEmpty)
}

@MainActor
@Test("Conversão preserva duração e notas e respeita processamento manual")
func conversaoDeReuniaoPreservaCaptura() async throws {
    let suite = "ConversaoCalendarTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defer { defaults.removePersistentDomain(forName: suite) }
    let raiz = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: raiz) }

    let armazenamento = Armazenamento(raiz: raiz)
    let repositorio = SwiftDataRepository(
        modelContainer: try SwiftDataRepository.containerLocal(
            nome: UUID().uuidString,
            emMemoria: true
        )
    )
    let biblioteca = Biblioteca(
        armazenamento: armazenamento,
        repositorio: repositorio,
        espaco: EspacoID()
    )
    biblioteca.processamentoAutomatico = false

    let agora = Date()
    let evento = eventoCalendar(
        id: "retrospectiva",
        data: agora.addingTimeInterval(1_800),
        descricao: "Pauta trazida do evento"
    )
    let google = GoogleCalendarViewModel(defaults: defaults)
    google.aplicar(eventos: [evento], biblioteca: biblioteca, agora: agora)
    let pendente = try #require(google.reunioesPendentes.first)

    let pastaRelativa = Armazenamento.caminhoRelativo(id: UUID())
    let audio = armazenamento.resolver(relativo: pastaRelativa)
        .appendingPathComponent(Armazenamento.Nome.microfone)
    try FileManager.default.createDirectory(
        at: audio.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    try Data("audio-de-teste".utf8).write(to: audio)
    let nota = NotaDaConversa(texto: "Decisão anotada ao vivo", start: 12)

    let arquivo = try #require(
        await google.importarAudioParaReuniao(
            pendente,
            audioURL: audio,
            biblioteca: biblioteca,
            duracao: 73,
            notas: [nota]
        )
    )

    #expect(arquivo.duracao == 73)
    #expect(arquivo.notas.map(\.texto) == ["Pauta trazida do evento", "Decisão anotada ao vivo"])
    #expect(arquivo.notas.last?.start == 12)
    guard case .prontoParaTranscrever = biblioteca.estado(de: arquivo) else {
        Issue.record("Processamento automático desligado ainda enfileirou a reunião")
        return
    }

    let relancado = GoogleCalendarViewModel(defaults: defaults)
    relancado.aplicar(eventos: [evento], biblioteca: biblioteca, agora: agora)
    #expect(relancado.reunioesPendentes.isEmpty)
}

@MainActor
@Test("Falha ao salvar reunião remove a pasta de áudio copiada")
func falhaDePersistenciaFazRollbackDaMidia() async throws {
    struct FalhaEsperada: Error {}

    let raiz = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: raiz) }
    let armazenamento = Armazenamento(raiz: raiz)
    let repositorio = SwiftDataRepository(
        modelContainer: try SwiftDataRepository.containerLocal(
            nome: UUID().uuidString,
            emMemoria: true
        )
    )
    let biblioteca = Biblioteca(
        armazenamento: armazenamento,
        repositorio: repositorio,
        espaco: EspacoID(),
        salvarArquivo: { _ in throw FalhaEsperada() }
    )
    let origem = raiz.appendingPathComponent("origem.m4a")
    try Data("audio".utf8).write(to: origem)
    let pendente = ReuniaoPendenteCalendar(
        id: "falha",
        titulo: "Falha",
        dataHora: Date(),
        participantes: ["ana@example.com"],
        descricao: nil,
        idExterno: "google-calendar-api:falha"
    )

    let resultado = await biblioteca.criarArquivoDeReuniaoPendente(
        pendente,
        audioURL: origem,
        duracao: 15
    )

    #expect(resultado == nil)
    let pastaDeGravacoes = armazenamento.raiz.appendingPathComponent(
        Armazenamento.pastaGravacoes,
        isDirectory: true
    )
    let pastas = try FileManager.default.contentsOfDirectory(
        at: pastaDeGravacoes,
        includingPropertiesForKeys: nil
    )
    #expect(pastas.isEmpty)
}

@Suite("Transporte do Google Calendar")
struct TransporteGoogleCalendarTests {
    private static let campos = "id,summary,description,start(date,dateTime),attendees(email,displayName,self,organizer,responseStatus)"

    @Test("Detalhes pedem gzip e apenas os campos importados, inclusive em eventos de dia inteiro")
    func detalhesCompactos() async throws {
        let evento = """
        {"id":"um","summary":"Planejamento","description":"Pauta","start":{"date":"2026-08-27"},
         "attendees":[{"email":"bia@example.com","displayName":"Bia","organizer":true,"self":true,"responseStatus":"accepted"}]}
        """
        let transporte = TransporteCalendarFake(respostas: [evento, evento])
        let fonte = FonteGoogleCalendarAPI(
            transportar: { pedido in
                #expect(pedido.value(forHTTPHeaderField: "Accept-Encoding") == "gzip")
                #expect(pedido.value(forHTTPHeaderField: "User-Agent")?.contains("gzip") == true)
                return try await transporte.enviar(pedido)
            },
            obterToken: { _ in "token-fake" }
        )
        let reuniao = try await fonte.obterReuniao(id: "um", incluirTranscricao: false)
        let detalhe = try #require(try await fonte.obterEventoDetalhado(id: "um"))
        #expect(reuniao.notas == "Pauta")
        #expect(reuniao.data == ReuniaoExterna.parseDate("2026-08-27"))
        #expect(reuniao.participantes == [ParticipanteDaReuniao(
            nome: "Bia", email: "bia@example.com", isSelf: true, isOrganizer: true, responseStatus: "accepted"
        )])
        #expect(detalhe.participantes == reuniao.participantes)
        for url in await transporte.urlsRecebidas() {
            let itens = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            #expect(itens.contains(URLQueryItem(name: "fields", value: Self.campos)))
            #expect(itens.contains(URLQueryItem(name: "prettyPrint", value: "false")))
        }
    }

    @Test("ABR mede URL e JSON sem compressão de uma agenda sintética com oito eventos")
    func orcamentoDeBytesCalendar() async throws {
        let agora = try #require(ReuniaoExterna.parseDateTime("2026-08-27T12:00:00Z"))
        let eventos = (0..<8).map { indice in
            """
            {"id":"evento\(indice)","eventType":"default","summary":"Reunião \(indice)","description":"Revisão da pauta semanal","start":{"dateTime":"2026-08-27T\(12 + indice):00:00Z"},"attendees":[{"email":"bia@example.com","responseStatus":"accepted"}]}
            """
        }
        let completos = eventos.enumerated().map { indice, evento in
            """
            \(evento.dropLast()),"kind":"calendar#event","status":"confirmed","htmlLink":"https://www.google.com/calendar/event?eid=evento\(indice)","created":"2026-08-20T12:00:00Z","updated":"2026-08-22T12:00:00Z","creator":{"email":"ana@example.com"},"organizer":{"email":"ana@example.com"},"end":{"dateTime":"2026-08-27T\(13 + indice):00:00Z"},"iCalUID":"evento\(indice)@google.com","sequence":0,"reminders":{"useDefault":true}}
            """
        }
        let antes = #"{"items":[\#(completos.joined(separator: ","))]}"#
        let depois = #"{"items":[\#(eventos.joined(separator: ","))]}"#
        let transporte = TransporteCalendarFake(respostas: [antes, depois])
        let fonte = FonteGoogleCalendarAPI(
            agora: { agora },
            transportar: { pedido in try await transporte.enviar(pedido) },
            obterToken: { _ in "token-fake" }
        )
        let original = try await fonte.listarEventos()
        let compacto = try await fonte.listarEventos()
        #expect(original.count == 8)
        #expect(original == compacto)
        let urls = await transporte.urlsRecebidas()
        let atual = try #require(urls.last)
        var anterior = try #require(URLComponents(url: atual, resolvingAgainstBaseURL: false))
        anterior.queryItems?.removeAll { ["fields", "prettyPrint", "eventTypes"].contains($0.name) }
        anterior.queryItems?.append(URLQueryItem(name: "maxResults", value: "250"))
        anterior.queryItems?.append(URLQueryItem(name: "showDeleted", value: "false"))
        let urlAnterior = try #require(anterior.url)
        // Proxy determinístico. Não inclui cabeçalhos, TLS nem a economia de gzip.
        let totalAntes = urlAnterior.absoluteString.utf8.count + antes.utf8.count
        let totalDepois = atual.absoluteString.utf8.count + depois.utf8.count
        print("ABR Calendar URL + JSON (bytes) \(totalAntes) → \(totalDepois)")
        #expect(totalDepois * 100 <= totalAntes * 60)
    }

    @Test("Lista todas as páginas dentro da mesma janela de 24 horas")
    func paginacao() async throws {
        let agora = try #require(ReuniaoExterna.parseDateTime("2026-08-27T12:00:00Z"))
        let transporte = TransporteCalendarFake(respostas: [
            """
            {"items":[{"id":"um","summary":"Um","eventType":"default","start":{"dateTime":"2026-08-27T13:00:00Z"},"attendees":[{"email":"um@example.com"}]}],"nextPageToken":"pagina-2"}
            """,
            """
            {"items":[{"id":"dois","summary":"Dois","eventType":"default","start":{"dateTime":"2026-08-27T14:00:00Z"},"attendees":[{"displayName":"Dois"}]}]}
            """,
        ])
        let fonte = FonteGoogleCalendarAPI(
            agora: { agora },
            transportar: { pedido in try await transporte.enviar(pedido) },
            obterToken: { _ in "token-fake" }
        )

        let eventos = try await fonte.listarEventos()
        let urls = await transporte.urlsRecebidas()

        #expect(eventos.map(\.id) == ["um", "dois"])
        try #require(urls.count == 2)
        for url in urls {
            let itens = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
            #expect(itens.contains(URLQueryItem(name: "eventTypes", value: "default")))
            #expect(itens.contains(URLQueryItem(name: "fields", value: "nextPageToken,items(eventType,\(Self.campos))")))
            #expect(itens.contains(URLQueryItem(name: "prettyPrint", value: "false")))
        }
        #expect(URLComponents(url: urls[0], resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "pageToken" }) == nil)
        #expect(URLComponents(url: urls[1], resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "pageToken" })?.value == "pagina-2")

        let componentes = try #require(URLComponents(url: urls[0], resolvingAgainstBaseURL: false))
        let timeMin = try #require(componentes.queryItems?.first { $0.name == "timeMin" }?.value)
        let timeMax = try #require(componentes.queryItems?.first { $0.name == "timeMax" }?.value)
        let inicio = try #require(ReuniaoExterna.parseDateTime(timeMin))
        let fim = try #require(ReuniaoExterna.parseDateTime(timeMax))
        #expect(fim.timeIntervalSince(inicio) == 24 * 3_600)
    }

    @Test("Evento com data inválida fica de fora sem esconder os outros (IN-05)")
    func dataInvalidaNaoDerrubaALista() async throws {
        let transporte = TransporteCalendarFake(respostas: [
            """
            {"items":[
              {"id":"quebrada","eventType":"default","start":{"dateTime":"nao-e-data"},"attendees":[{"email":"ana@example.com"}]},
              {"id":"boa","summary":"Boa","eventType":"default","start":{"dateTime":"2026-08-27T13:00:00Z"},"attendees":[{"email":"bia@example.com"}]}
            ]}
            """,
        ])
        let fonte = FonteGoogleCalendarAPI(
            transportar: { pedido in try await transporte.enviar(pedido) },
            obterToken: { _ in "token-fake" }
        )

        let eventos = try await fonte.listarEventos()

        // A data ruim nunca vira "agora": o evento some da lista, só ele.
        #expect(eventos.map(\.id) == ["boa"])
    }

    @Test("Data inválida no detalhe de um evento continua sendo erro observável")
    func dataInvalidaNoDetalhe() async throws {
        let transporte = TransporteCalendarFake(respostas: [
            """
            {"id":"quebrada","eventType":"default","start":{"dateTime":"nao-e-data"}}
            """,
        ])
        let fonte = FonteGoogleCalendarAPI(
            transportar: { pedido in try await transporte.enviar(pedido) },
            obterToken: { _ in "token-fake" }
        )

        do {
            _ = try await fonte.obterEventoDetalhado(id: "quebrada")
            Issue.record("A API aceitou uma data inválida")
        } catch let erro as FonteGoogleCalendarErro {
            guard case .dataInvalida("quebrada") = erro else {
                Issue.record("Erro inesperado: \(erro)")
                return
            }
        }
    }

    @Test("401 renova o token à força e repete o pedido uma vez (IN-03)")
    func naoAutorizadoRenovaERepete() async throws {
        let transporte = TransporteCalendarFake(
            respostas: ["{}", #"{"email":"ana@example.com"}"#],
            status: [401, 200]
        )
        let pedidos = PedidosDeToken()
        let fonte = FonteGoogleCalendarAPI(
            transportar: { pedido in try await transporte.enviar(pedido) },
            obterToken: { forcar in
                await pedidos.registrar(forcar)
                return forcar ? "token-novo" : "token-velho"
            }
        )

        let conta = try await fonte.conta()

        #expect(conta.email == "ana@example.com")
        #expect(await pedidos.todos == [false, true])
        #expect(await transporte.autorizacoesRecebidas() == ["Bearer token-velho", "Bearer token-novo"])
    }

    @Test("Um segundo 401 não entra em laço")
    func naoAutorizadoDuasVezesFalha() async throws {
        let transporte = TransporteCalendarFake(respostas: ["{}", "{}"], status: [401, 401])
        let fonte = FonteGoogleCalendarAPI(
            transportar: { pedido in try await transporte.enviar(pedido) },
            obterToken: { _ in "token" }
        )

        await #expect(throws: FonteGoogleCalendarErro.self) {
            _ = try await fonte.conta()
        }
        #expect(await transporte.urlsRecebidas().count == 2)
    }
}

private func eventoCalendar(
    id: String,
    data: Date,
    descricao: String? = nil
) -> FonteGoogleCalendarAPI.EventoCalendarSimples {
    FonteGoogleCalendarAPI.EventoCalendarSimples(
        id: id,
        titulo: "Reunião \(id)",
        dataHora: data,
        participantes: [ParticipanteDaReuniao(email: "ana@example.com")],
        descricao: descricao
    )
}

private actor PedidosDeToken {
    private(set) var todos: [Bool] = []
    func registrar(_ forcar: Bool) { todos.append(forcar) }
}

private actor TransporteCalendarFake {
    private let respostas: [Data]
    private let status: [Int]
    private var indice = 0
    private var urls: [URL] = []
    private var autorizacoes: [String] = []

    init(respostas: [String], status: [Int] = []) {
        self.respostas = respostas.map { Data($0.utf8) }
        self.status = status
    }

    func enviar(_ pedido: URLRequest) throws -> (Data, URLResponse) {
        let url = try #require(pedido.url)
        guard indice < respostas.count else {
            throw URLError(.badServerResponse)
        }
        urls.append(url)
        autorizacoes.append(pedido.value(forHTTPHeaderField: "Authorization") ?? "")
        let dados = respostas[indice]
        let codigo = indice < status.count ? status[indice] : 200
        indice += 1
        let resposta = try #require(
            HTTPURLResponse(url: url, statusCode: codigo, httpVersion: nil, headerFields: nil)
        )
        return (dados, resposta)
    }

    func urlsRecebidas() -> [URL] { urls }
    func autorizacoesRecebidas() -> [String] { autorizacoes }
}

// MARK: - Granola

@Test("Transcrição do Granola é dividida por fala, com falante e ordem (IN-04)")
func transcricaoDoGranolaViraFalas() throws {
    let texto = """
    Me: Bom dia, vamos começar pela agenda. Them: Claro, pode ser.
    Me: Primeiro ponto é o prazo.
    Them: Sexta-feira funciona para todos?
    """

    let segmentos = FonteGranola.segmentosDeTranscricao(texto)

    #expect(segmentos.map(\.falante) == [Speaker.eu, Speaker.interlocutor, Speaker.eu, Speaker.interlocutor])
    #expect(segmentos.map(\.texto) == [
        "Bom dia, vamos começar pela agenda.",
        "Claro, pode ser.",
        "Primeiro ponto é o prazo.",
        "Sexta-feira funciona para todos?",
    ])
    // Tempos estimados, crescentes e sem sobreposição: é o que mantém a
    // ordem ao recarregar e dá duração à conversa.
    let inicios = segmentos.compactMap(\.inicio)
    #expect(inicios == inicios.sorted())
    #expect(Set(inicios).count == segmentos.count)
    for (anterior, seguinte) in zip(segmentos, segmentos.dropFirst()) {
        #expect(try #require(anterior.fim) <= (try #require(seguinte.inicio)))
    }
    #expect(try #require(segmentos.last?.fim) > 0)
}

@Test("Transcrição do Granola sem rótulos continua sendo uma fala só, sem falante")
func transcricaoDoGranolaSemRotulos() {
    let segmentos = FonteGranola.segmentosDeTranscricao("Apenas um texto corrido, sem viradas.")

    #expect(segmentos.count == 1)
    #expect(segmentos.first?.falante == nil)
    #expect(segmentos.first?.texto == "Apenas um texto corrido, sem viradas.")
    #expect(FonteGranola.segmentosDeTranscricao("   ").isEmpty)
}

/// Transporte exclusivamente em memória. Inclui a inicialização MCP e o texto
/// serializado nos dois sentidos, sem consultar contas ou enviar credenciais.
private actor ServidorGranolaABR {
    enum Resposta { case normal, parcial, rejeitarLote, indisponivel }
    let modo: Resposta
    private(set) var pedidos: [[String]] = []
    private(set) var transcricoes: [String] = []
    private(set) var bytes = 0

    init(_ modo: Resposta = .normal) { self.modo = modo }

    nonisolated func fonte() -> Papagaio.FonteGranola {
        Papagaio.FonteGranola(cliente: Papagaio.ClienteMCP(
            url: URL(string: "https://granola.invalid/mcp")!,
            transportar: { try await self.responder($0) },
            token: { _ in "teste-local" }
        ))
    }

    func responder(_ pedido: URLRequest) throws -> (Data, URLResponse) {
        let corpo = try #require(pedido.httpBody)
        let json = try #require(try JSONSerialization.jsonObject(with: corpo) as? [String: Any])
        let params = json["params"] as? [String: Any]
        let argumentos = params?["arguments"] as? [String: Any]
        var resultado: [String: Any] = ["result": [:] as [String: String]]
        if params?["name"] as? String == "get_meetings" {
            let ids = try #require(argumentos?["meeting_ids"] as? [String])
            pedidos.append(ids)
            if modo == .indisponivel { throw URLError(.notConnectedToInternet) }
            if modo == .rejeitarLote && ids.count > 1 {
                resultado = ["error": ["code": -32602, "message": "invalid params"]]
            } else {
                var itens = ids.reversed().filter { modo != .parcial || ($0 != "ausente" && ($0 != "solo" || ids.count == 1)) }
                if modo == .parcial { itens.insert("outra-conta", at: 0) }
                let reunioes = itens.map { ["id": $0, "title": "Sessão " + $0, "manual_notes": "Notas " + $0] }
                resultado = ["result": ["meetings": reunioes]]
            }
        } else if params?["name"] as? String == "get_meeting_transcript" {
            let id = try #require(argumentos?["meeting_id"] as? String)
            transcricoes.append(id)
            resultado = ["result": ["transcript": "Me: fala " + id]]
        }
        let resposta = try JSONSerialization.data(withJSONObject: resultado)
        bytes += corpo.count + resposta.count
        return (resposta, HTTPURLResponse(url: pedido.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!)
    }
}

@MainActor
@Test("ABR Granola agrupa pedidos sem trocar notas nem transcrições de reuniões")
func granolaAgrupaDetalhes() async throws {
    let ids = (0..<20).map { "reuniao-\($0)" }
    let original = ServidorGranolaABR()
    let individual = original.fonte()
    for id in ids { _ = try await individual.obterReuniao(id: id, incluirTranscricao: true) }

    let servidor = ServidorGranolaABR()
    var recebidas: [String] = []
    try await servidor.fonte().importar(ids: ids) { id, resultado in
        guard case .success(let reuniao) = resultado else {
            Issue.record("Falha inesperada no lote")
            return
        }
        #expect(reuniao.id == id)
        #expect(reuniao.notas == "Notas " + id)
        #expect(reuniao.transcricao?.first?.texto == "fala " + id)
        recebidas.append(id)
    }
    #expect(recebidas == ids)
    #expect(await servidor.transcricoes == ids)
    #expect(await servidor.pedidos.map(\.count) == [10, 10])
    let antes = await original.bytes
    let depois = await servidor.bytes
    print("ABR Granola JSON ida e volta: \(antes) → \(depois)")
    #expect(depois < antes)
}

@MainActor
@Test("Granola recupera somente os detalhes omitidos e rejeita IDs alheios")
func granolaRecuperaOmitidas() async throws {
    let servidor = ServidorGranolaABR(.parcial)
    let ids = ["um", "solo", "ausente"]
    var falhas: [String] = []
    try await servidor.fonte().importar(ids: ids) { id, resultado in
        if case .failure = resultado { falhas.append(id) }
    }
    #expect(await servidor.pedidos == [ids, ["solo"], ["ausente"]])
    #expect(await servidor.transcricoes == ["um", "solo"])
    #expect(falhas == ["ausente"])
}

@MainActor
@Test("Granola limita a recuperação individual à rejeição de parâmetros e respeita cancelamento")
func granolaFalhasDeLote() async throws {
    let ids = ["a", "b", "c"]
    let legado = ServidorGranolaABR(.rejeitarLote)
    try await legado.fonte().importar(ids: ids) { _, _ in }
    #expect(await legado.pedidos == [ids, ["a"], ["b"], ["c"]])
    let offline = ServidorGranolaABR(.indisponivel)
    var falhas: [String] = []
    try await offline.fonte().importar(ids: ids) { id, resultado in
        if case .failure = resultado { falhas.append(id) }
    }
    #expect(falhas == ids)
    #expect(await offline.pedidos == [ids])
    let servidor = ServidorGranolaABR()
    let tarefa = Task {
        try await servidor.fonte().importar(ids: ids) { _, _ in
            withUnsafeCurrentTask { $0?.cancel() }
        }
    }
    await #expect(throws: CancellationError.self) { try await tarefa.value }
    #expect(await servidor.transcricoes == ["a"])
}

@MainActor
@Test("Granola não pede detalhes novamente para itens locais, na lixeira ou repetidos")
func granolaIgnoraJaImportadas() async throws {
    let reunioes = ["a", "b", "c", "c", "d"].map { ReuniaoExterna(id: $0, titulo: $0, data: Date()) }
    let ids: Set<String> = ["a", "b", "c"]
    let novas = GranolaViewModel.pendentes(
        reunioes, ids: ids, identificador: "granola",
        existentes: ["granola:a", "granola:b", "google-calendar-api:c"]
    )
    #expect(novas.map(\.id) == ["c"])
    let repetidas = GranolaViewModel.pendentes(
        reunioes, ids: ids, identificador: "granola", existentes: ["granola:a", "granola:b", "granola:c"]
    )
    let servidor = ServidorGranolaABR()
    try await servidor.fonte().importar(ids: repetidas.map(\.id)) { _, _ in
        Issue.record("Uma seleção já importada não deve gerar resultados")
    }
    #expect(await servidor.bytes == 0)
}
