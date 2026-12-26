#if DEBUG
import AppKit
import PapagaioCore

/// `-OmuTeste`: o app inteiro numa biblioteca à parte, com conversas prontas e sem iCloud, conta, Calendar
/// nem Granola. Serve para ver as telas e testar sem encostar nas conversas de verdade.
/// `-OmuSemente padrao|grande|vazia` escolhe o conteúdo; `-OmuAtrasoDaAbertura 3` segura a abertura;
/// `-OmuFalhaAoAbrir` mostra o que acontece quando o banco não abre; `-OmuSemAbertura` pula a animação.
/// Navegação: `-OmuTela`, `-OmuAbrir`, `-OmuBuscar`, `-OmuConversa`, `-OmuSecao`, `-OmuSituacao`,
/// `-OmuAbaAjustes`, `-OmuConexoes`, `-OmuAvisos`, `-OmuApagadas`, `-OmuGravacaoPausada`,
/// `-OmuBarraEscondida`, `-OmuWhisper`.
@MainActor
enum Demonstracao {
    enum TelaInicial: String {
        case conversas, favoritas, tarefas, midias, apagadas, perfil, equipe
        case equipeMembro = "equipe-membro"
        case pastaVazia = "pasta-vazia"
    }

    enum AberturaDireta: String {
        case ficha, tarefa, avisos, ajustes, gravacao, painel
    }

    enum EstadoConexoes: String {
        case desconectado, conectado, falhou
    }

    enum EstadoAvisos: String {
        case vazio, cheio
    }

    static let ativa = CommandLine.arguments.contains("-OmuTeste")
    static let semAbertura = CommandLine.arguments.contains("-OmuSemAbertura")
    static let tela = valor("-OmuTela").flatMap(TelaInicial.init(rawValue:))
    static let abrir = valor("-OmuAbrir").flatMap(AberturaDireta.init(rawValue:))
    static let busca = valor("-OmuBuscar")
    static let conversa = valor("-OmuConversa")
    static let situacao = valor("-OmuSituacao")
    static let abaDosAjustes = valor("-OmuAbaAjustes").flatMap(AbaDosAjustes.init(rawValue:)) ?? .geral
    static let conexoes = valor("-OmuConexoes").flatMap(EstadoConexoes.init(rawValue:)) ?? .desconectado
    static let avisos = valor("-OmuAvisos").flatMap(EstadoAvisos.init(rawValue:)) ?? .cheio
    static let apagadasCheia = valor("-OmuApagadas") == "cheia"
    static let gravacaoPausada = CommandLine.arguments.contains("-OmuGravacaoPausada")
    static let barraEscondida = CommandLine.arguments.contains("-OmuBarraEscondida")
    static let usaWhisper = CommandLine.arguments.contains("-OmuWhisper")

    static var secao: FocoNaConversa.Secao? {
        switch valor("-OmuSecao") {
        case "resumo": .resumo
        case "transcricao": .transcricao
        case "notas": .notas
        case "tarefas": .tarefas
        case "midias": .midias
        default: nil
        }
    }

    static let armazenamento = Armazenamento(
        raiz: URL.applicationSupportDirectory.appendingPathComponent(nome, isDirectory: true)
    )

    private static let nome = "OmuTeste"

    static func biblioteca() async throws -> Biblioteca {
        limparPreferencias()
        if let atraso = valor("-OmuAtrasoDaAbertura").flatMap(Double.init) { try? await Task.sleep(for: .seconds(atraso)) }
        if CommandLine.arguments.contains("-OmuFalhaAoAbrir") { throw CocoaError(.fileReadCorruptFile) }
        let suporte = URL.applicationSupportDirectory
        try? FileManager.default.removeItem(at: armazenamento.raiz)
        for sufixo in ["", "-shm", "-wal"] {
            try? FileManager.default.removeItem(at: suporte.appendingPathComponent("\(nome).store\(sufixo)"))
        }
        let repositorio = SwiftDataRepository(modelContainer: try SwiftDataRepository.containerLocal(nome: nome))
        let espaco = Biblioteca.espacoPessoal()
        let cenario = valor("-OmuSemente").flatMap(CenarioDeExemplo.init(rawValue:)) ?? .padrao
        try await SementesDeConversas.plantar(
            cenario, em: repositorio, armazenamento: armazenamento, espaco: espaco, defaults: .standard
        )
        if tela == .pastaVazia {
            var pastas = UserDefaults.standard.stringArray(forKey: "pastasDaBiblioteca") ?? []
            if !pastas.contains("Arquivo") { pastas.append("Arquivo") }
            UserDefaults.standard.set(pastas, forKey: "pastasDaBiblioteca")
        }
        let biblioteca = Biblioteca(armazenamento: armazenamento, repositorio: repositorio, espaco: espaco)
        if cenario == .padrao { await plantarOQueSoOMacTem(em: biblioteca) }
        return biblioteca
    }

    private static func limparPreferencias() {
        let chaves = [
            "perfil.nome", "perfil.email", "perfil.avatar", "contextoDaConta", "equipeAtiva",
            "larguraDaLista", "pastasDaBiblioteca", "pastasNaLixeira", "tarefasNaLixeira", "midiaNaLixeira",
            "tarefasOcultas",
        ]
        for chave in chaves { UserDefaults.standard.removeObject(forKey: chave) }
        for coluna in ColunaDoQuadro.allCases { UserDefaults.standard.removeObject(forKey: coluna.rawValue) }
    }

    /// Tarefas, anexos, favoritas e fichas não existem no iPhone: as sementes comuns não as conhecem.
    private static func plantarOQueSoOMacTem(em biblioteca: Biblioteca) async {
        TarefasOcultasStore.salvar([])
        LixeiraDeTarefas.esvaziar()
        UserDefaults.standard.removeObject(forKey: "midiaNaLixeira")
        await biblioteca.preparar()
        func dia(_ dias: Int) -> Date { Calendar.current.date(byAdding: .day, value: dias, to: .now) ?? .now }
        let tarefas: [(String, StatusDaTarefa, PrioridadeDaTarefa, String?, Date?)] = [
            ("Mandar a proposta com o limite por horário", .naoIniciado, .alta, "Marina", dia(1)),
            ("Testar o protótipo com três clientes no balcão", .emAndamento, .media, "Rafael", dia(5)),
            ("Fotografar o caderno de encomendas", .concluida, .baixa, nil, dia(-3)),
            ("Trocar o texto da tela de abertura", .naoIniciado, .media, "Bia", dia(-2)),
            ("Fechar a lista do que entra na versão", .emAndamento, .alta, "Marina", dia(0)),
            ("Escolher o capítulo para a apresentação", .naoIniciado, .media, nil, nil),
        ]
        let conversas = biblioteca.arquivos.sorted { $0.criadoEm > $1.criadoEm }
        for (indice, conversa) in conversas.prefix(4).enumerated() {
            let dela = tarefas.enumerated().filter { $0.offset % 4 == indice }.map(\.element).map {
                TarefaDaConversa(titulo: $0.0, origem: conversa.titulo, prioridade: $0.2, status: $0.1, responsavel: $0.3, prazo: $0.4)
            }
            TarefasDaConversa.salvar(dela, para: conversa.id)
        }
        for (indice, nome) in ["Quadro da reunião.png", "Caderno de encomendas.png", "Balcão da padaria.png", "Orçamento.pdf"].enumerated() {
            guard let conversa = conversas.first(where: { !$0.semAudio }), let origem = try? desenhar(nome, cor: indice) else { continue }
            let midias = MidiasDaConversaViewModel(
                arquivoID: conversa.id, pastaDaConversa: biblioteca.audio(de: conversa).deletingLastPathComponent(),
                tituloDaConversa: conversa.titulo, audiosDaGravacao: []
            )
            if indice == 0 { MidiasDaConversa.remover(conversa.id) }
            midias.carregar()
            midias.adicionar(origem)
        }
        if apagadasCheia { await preencherApagadas(em: biblioteca, conversas: conversas) }
    }

    private static func preencherApagadas(em biblioteca: Biblioteca, conversas: [Arquivo]) async {
        if let ultima = conversas.last { _ = await biblioteca.moverParaLixeira(ultima) }
        if let primeira = conversas.first {
            let tarefa = TarefaDaConversa(
                titulo: "Revisar os nomes dos falantes", origem: primeira.titulo, prioridade: .media, status: .naoIniciado,
                responsavel: "Marina", prazo: nil
            )
            LixeiraDeTarefas.mover(
                tarefa, arquivoID: primeira.id, conversaTitulo: primeira.titulo, espaco: primeira.espaco
            )
        }
        if let comAudio = conversas.first(where: { !$0.semAudio }), let origem = try? desenhar("Rascunho.png", cor: 1) {
            let pasta = biblioteca.audio(de: comAudio).deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: pasta, withIntermediateDirectories: true)
            let destino = pasta.appending(path: "Rascunho.png")
            try? FileManager.default.removeItem(at: destino)
            if (try? FileManager.default.copyItem(at: origem, to: destino)) != nil {
                let tamanho = (try? FileManager.default.attributesOfItem(atPath: destino.path)[.size] as? Int64) ?? 0
                try? LixeiraDeMidia.mover(
                    url: destino, nome: "Rascunho.png", tamanho: tamanho, tipo: "public.png", daGravacao: false,
                    arquivoID: comAudio.id, conversaTitulo: comAudio.titulo, pastaDaConversa: pasta,
                    espaco: comAudio.espaco
                )
            }
        }
    }

    static func escolherConversa(em cartoes: [CartaoDaConversa]) -> ArquivoID? {
        guard let filtro = conversa, !filtro.isEmpty else { return cartoes.first?.id }
        if let indice = Int(filtro), cartoes.indices.contains(indice) { return cartoes[indice].id }
        return cartoes.first { $0.titulo.localizedCaseInsensitiveContains(filtro) }?.id ?? cartoes.first?.id
    }

    static func situacaoSimulada(para cartao: CartaoDaConversa, em cartoes: [CartaoDaConversa]) -> SituacaoDaConversa? {
        guard let pedido = situacao else { return nil }
        if pedido == "lista" {
            guard let indice = cartoes.firstIndex(where: { $0.id == cartao.id }) else { return nil }
            return switch indice {
            case 0: .trabalhando(.transcrevendo)
            case 1: .trabalhando(.naFila)
            case 2: .esperando
            case 3: .resumoAdiado("Sem internet no momento.")
            case 4: .falhou(.resumo("Limite do dia atingido."))
            case 5: .falhou(.outra("O áudio está corrompido."))
            default: nil
            }
        }
        guard cartao.id == escolherConversa(em: cartoes) else { return nil }
        return switch pedido {
        case "esperando": .esperando
        case "transcrevendo": .trabalhando(.transcrevendo)
        case "naFila": .trabalhando(.naFila)
        case "resumindo": .trabalhando(.resumindo)
        case "resumoAdiado": .resumoAdiado("Sem internet no momento. O resumo sai sozinho quando a conexão voltar.")
        case "falhou": .falhou(.outra("O áudio está corrompido e não pôde ser lido."))
        case "falhouResumo": .falhou(.resumo("O limite do dia foi atingido."))
        case "faltaModelo": .falhou(.faltaModelo)
        case "semFala": .semFala
        default: nil
        }
    }

    static func prepararConexoes(granola: GranolaViewModel, agenda: GoogleCalendarViewModel) {
        switch conexoes {
        case .desconectado:
            break
        case .conectado:
            let conta = ContaExterna(email: "marina@exemplo.com", workspace: "Produto")
            let agora = Date()
            granola.simular(
                estado: .conectado(conta),
                reunioes: [
                    ReuniaoExterna(
                        id: "g-1", titulo: "Revisão do lançamento", data: agora.addingTimeInterval(-3_600 * 3),
                        participantesLegado: ["Marina Duarte", "Rafael Lima"]
                    ),
                    ReuniaoExterna(
                        id: "g-2", titulo: "Conversa com a Padaria Aurora", data: agora.addingTimeInterval(-86_400),
                        participantesLegado: ["Marina Duarte", "Bia Nogueira"]
                    ),
                    ReuniaoExterna(
                        id: "g-3", titulo: "Planejamento trimestral", data: agora.addingTimeInterval(-86_400 * 4),
                        participantesLegado: ["Marina Duarte", "Rafael Lima", "Bia Nogueira"]
                    ),
                ]
            )
            agenda.simular(
                estado: .conectado(ContaExterna(email: "marina@exemplo.com")),
                reunioes: [
                    ReuniaoPendenteCalendar(
                        id: "c-1", titulo: "Alinhamento semanal", dataHora: agora.addingTimeInterval(-15 * 60),
                        participantes: ["Marina Duarte", "Rafael Lima"], descricao: nil, idExterno: "demo-c-1"
                    ),
                    ReuniaoPendenteCalendar(
                        id: "c-2", titulo: "Entrevista com cliente", dataHora: agora.addingTimeInterval(40 * 60),
                        participantes: ["Marina Duarte", "Bia Nogueira"], descricao: nil, idExterno: "demo-c-2"
                    ),
                ]
            )
        case .falhou:
            granola.simular(estado: .falhou("A autorização expirou. Conecte novamente para continuar."))
            agenda.simular(estado: .falhou("Não foi possível acessar a agenda do Google."))
        }
    }

    static func semearNotificacoes(em notificacoes: NotificacoesViewModel) {
        guard abrir == .avisos, avisos == .cheio else { return }
        let agora = Date()
        notificacoes.semear([
            NotificacaoDoApp(
                titulo: "Transcrição pronta",
                mensagem: "Reunião com a Padaria Aurora já pode ser lida.",
                data: agora.addingTimeInterval(-120), tipo: .sucesso, lida: false
            ),
            NotificacaoDoApp(
                titulo: "Resumo aguardando conexão",
                mensagem: "O texto de Fechamento do lançamento já está salvo.",
                data: agora.addingTimeInterval(-18 * 60), tipo: .aviso, lida: false
            ),
            NotificacaoDoApp(
                titulo: "Não deu para transcrever",
                mensagem: "Gravação de 08:12 não tinha áudio válido.",
                data: agora.addingTimeInterval(-2 * 3_600), tipo: .erro, lida: true
            ),
            NotificacaoDoApp(
                titulo: "Reunião importada do Granola",
                mensagem: "Planejamento trimestral entrou na biblioteca.",
                data: agora.addingTimeInterval(-26 * 3_600), tipo: .sucesso, lida: true
            ),
        ])
    }

    private static func desenhar(_ nome: String, cor: Int) throws -> URL {
        let cores: [NSColor] = [.systemTeal, .systemOrange, .systemBrown, .white]
        let destino = URL.temporaryDirectory.appending(path: nome)
        var area = CGRect(x: 0, y: 0, width: 900, height: 640)
        let desenho = { (contexto: CGContext) in
            contexto.setFillColor(cores[cor].cgColor)
            contexto.fill(area)
            contexto.setStrokeColor(NSColor.black.withAlphaComponent(0.35).cgColor)
            contexto.setLineWidth(14)
            for linha in 1...6 {
                contexto.move(to: CGPoint(x: 90, y: 90 * linha))
                contexto.addLine(to: CGPoint(x: 300 + (linha * 137 + cor * 90) % 500, y: 90 * linha))
            }
            contexto.strokePath()
        }
        if destino.pathExtension == "pdf" {
            guard let pdf = CGContext(destino as CFURL, mediaBox: &area, nil) else { throw CocoaError(.fileWriteUnknown) }
            pdf.beginPDFPage(nil)
            desenho(pdf)
            pdf.endPDFPage()
            pdf.closePDF()
            return destino
        }
        let imagem = NSImage(size: area.size, flipped: false) { _ in
            NSGraphicsContext.current.map { desenho($0.cgContext) }
            return true
        }
        guard let dados = imagem.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?.representation(using: .png, properties: [:])
        else { throw CocoaError(.fileWriteUnknown) }
        try dados.write(to: destino)
        return destino
    }

    static let equipes = [
        EquipeDisponivel(
            id: "demo-produto", nome: "Produto", papel: "Administrador", quantidadeDeMembros: 3,
            bancoCloudKit: BancoCloudKitDaEquipe.privado.rawValue, codigoDeEntrada: "A7K2M9"
        ),
        EquipeDisponivel(id: "demo-pesquisa", nome: "Pesquisa", papel: "Membro", quantidadeDeMembros: 0, codigoDeEntrada: "B4N8Q2"),
    ]

    /// Uma equipe de mentira: nada aqui encosta no iCloud.
    static let acoesDaEquipe = AcoesDaEquipe(
        pessoas: { equipe in
            try await Task.sleep(for: .milliseconds(400))
            let eu = ParticipanteDaEquipe(id: "eu", nome: "Marina Duarte", eProprietario: equipe.minha, eAtual: true, permissao: .escrita)
            guard equipe.minha else { return [eu] }
            return [
                eu,
                ParticipanteDaEquipe(id: "r", nome: "Rafael Lima", eProprietario: false, eAtual: false, permissao: .escrita),
                ParticipanteDaEquipe(id: "b", nome: "Bia Nogueira", eProprietario: false, eAtual: false, permissao: .leitura),
            ]
        },
        renomear: { _, _, _ in }, mudarPermissao: { _, _, _ in }, remover: { _, _ in }, configurar: { _, _ in },
        trocarCodigo: { $0 }, reativarCodigo: { $0 }, excluir: { _ in }
    )

    /// `-OmuGravadorSimulado`: grava uma voz sintética, sem microfone nem permissão.
    static func gravador() -> GravadorViewModel {
        let gravador = GravadorViewModel(armazenamento: armazenamento)
        if CommandLine.arguments.contains("-OmuGravadorSimulado") {
            gravador.criarSessao = { SessaoSimulada(armazenamento: $0) }
        }
        return gravador
    }

    static func valor(_ argumento: String) -> String? {
        let argumentos = CommandLine.arguments
        guard let indice = argumentos.firstIndex(of: argumento), indice + 1 < argumentos.count else { return nil }
        return argumentos[indice + 1]
    }
}

/// Gravação de mentira: o tempo corre de verdade, os dois canais se alternam e o arquivo em disco toca.
@MainActor
final class SessaoSimulada: SessaoDeGravacaoDoMac {
    let id = UUID()
    let interrompida = false
    var idiomaDaPrevia = Locale.current
    var aoTranscreverAoVivo: (@MainActor @Sendable (String) -> Void)?

    private let armazenamento: Armazenamento
    private var acumulado: TimeInterval = 0
    private var retomadaEm: Date?
    private var fala: Task<Void, Never>?

    init(armazenamento: Armazenamento) { self.armazenamento = armazenamento }

    var tempoDecorrido: TimeInterval { acumulado + (retomadaEm.map { Date.now.timeIntervalSince($0) } ?? 0) }
    var nivelNoMicrofone: Float { nivel(falando: Int(tempoDecorrido / 3) % 2 == 0) }
    var nivelNoSistema: Float { nivel(falando: Int(tempoDecorrido / 3) % 2 == 1) }

    private func nivel(falando: Bool) -> Float {
        guard retomadaEm != nil, falando else { return 0.02 }
        let tempo = tempoDecorrido
        let silaba = pow(sin(.pi * (tempo * 3.8).truncatingRemainder(dividingBy: 1)), 1.35)
        return Float(0.15 + 0.75 * (0.55 + 0.45 * pow(sin(tempo * 4.2), 2)) * silaba)
    }

    func iniciar() async throws { continuarAgora() }
    func continuar() async { continuarAgora() }

    private func continuarAgora() {
        retomadaEm = .now
        let palavras = "Então ficou combinado: a entrega é na sexta, até as seis da tarde. Certo. Eu mando a versão final na quinta, para dar tempo de revisar."
            .split(separator: " ").map(String.init)
        fala = Task { [weak self] in
            for fim in 1...palavras.count {
                try? await Task.sleep(for: .milliseconds(260))
                guard !Task.isCancelled else { return }
                self?.aoTranscreverAoVivo?(palavras.prefix(fim).joined(separator: " "))
            }
        }
    }

    func pausar() async {
        acumulado = tempoDecorrido
        retomadaEm = nil
        fala?.cancel()
    }

    func descartar() async { await pausar() }

    func parar() async -> SessaoGravacao.Resultado {
        await pausar()
        if let url = try? armazenamento.criarArquivoDeAudio(id: id, nome: Armazenamento.Nome.microfone) {
            try? SementesDeConversas.gravarVozSintetica(em: url, duracao: acumulado)
        }
        return SessaoGravacao.Resultado(
            id: id, pastaRelativa: Armazenamento.caminhoRelativo(id: id), duracao: acumulado,
            capturouAudioDoSistema: true, bytesMixagem: 0, avisos: []
        )
    }
}
#endif
