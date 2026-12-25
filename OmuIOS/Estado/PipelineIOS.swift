import Foundation
import PapagaioCore

/// O banco, para o pipeline. O do núcleo grava por inteiro a conversa que não
/// acha, porque a linha de comando processa sem salvar antes. Aqui, não achar
/// quer dizer que ela foi apagada para sempre: gravar a traria de volta.
struct ConversasQueExistem: ArquivoRepository {
    let base: SwiftDataRepository

    func salvar(_ a: Arquivo) async throws { try await base.salvar(a) }
    func buscar(termo: String, espaco: EspacoID) async throws -> [Arquivo] {
        try await base.buscar(termo: termo, espaco: espaco)
    }
    func listar(espaco: EspacoID) async throws -> [Arquivo] { try await base.listar(espaco: espaco) }
    func apagar(_ id: ArquivoID) async throws { try await base.apagar(id) }

    func salvarResultadoDoProcessamento(_ a: Arquivo, partes: PartesDoProcessamento) async throws {
        guard try await base.salvarResultadoSeExistir(a, partes: partes) else {
            throw ErroDaBiblioteca.conversaInexistente
        }
    }
}

/// Monta o pipeline do núcleo para o iPhone: fala local (Apple ou Whisper),
/// separação de vozes no aparelho e resumo na nuvem privada da Apple.
enum PipelineIOS {
    @MainActor
    static func real(
        repositorio: SwiftDataRepository,
        armazenamento: Armazenamento,
        modelos: ModelosIOS,
        diarizador: GerenciadorDeModelosDeDiarizacao
    ) -> PipelineDeArquivo {
        let motores = modelos.motoresLocais
        let usarApple = modelos.motor == .apple
        let diarizar: PipelineDeArquivo.Diarizar? = diarizador.disponivel
            ? { @Sendable url in try await diarizador.diarizar(url) }
            : nil

        return PipelineDeArquivo(
            armazenamento: armazenamento,
            repositorio: ConversasQueExistem(base: repositorio),
            idTranscricao: modelos.identificadorDaTranscricao,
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
            diarizar: diarizar,
            resolverFalantes: { arquivo in
                try await ResolvedorDeFalantesNoDispositivo.resolver(arquivo)
            }
        )
    }

    #if DEBUG
    /// Transcrição e resumo de mentira, para percorrer o fluxo inteiro no
    /// simulador, onde a fala da Apple não funciona. `-OmuTranscricaoFalha`
    /// e `-OmuResumoFalha` exercitam os erros.
    @MainActor
    static func simulado(
        repositorio: SwiftDataRepository,
        armazenamento: Armazenamento,
        argumentos: [String] = ProcessInfo.processInfo.arguments,
        espera: Duration = .milliseconds(1_200)
    ) -> PipelineDeArquivo {
        let transcricaoFalha = argumentos.contains("-OmuTranscricaoFalha")
        let resumoFalha = argumentos.contains("-OmuResumoFalha")
        return PipelineDeArquivo(
            armazenamento: armazenamento,
            repositorio: ConversasQueExistem(base: repositorio),
            idTranscricao: TranscricaoApple.identificador,
            idResumo: NuvemPrivadaEngine.identificador,
            transcrever: { url, _ in
                try await Task.sleep(for: espera)
                if transcricaoFalha { throw TranscricaoApple.Falha.idioma }
                let duracao = SessaoGravacao.duracaoDoMicrofone(em: url) ?? 30
                return SementesDeConversas.trechosDeExemplo(duracao: duracao)
            },
            resumir: { _ in
                try await Task.sleep(for: espera)
                if resumoFalha { throw URLError(.notConnectedToInternet) }
                return SementesDeConversas.resumoDeExemplo
            }
        )
    }
    #endif
}

#if DEBUG
extension SementesDeConversas {
    static func trechosDeExemplo(duracao: TimeInterval) -> [Trecho] {
        trechos(falasDeExemplo, duracao: max(1, duracao))
    }

    static let falasDeExemplo: [(String, String)] = [
        ("S1", "Então ficou combinado: a entrega é na sexta, até as seis da tarde."),
        ("S2", "Certo. Eu mando a versão final na quinta, para dar tempo de revisar."),
        ("S1", "Perfeito. E a reunião com o cliente passa para segunda, às dez."),
    ]

    static let resumoDeExemplo = Resumo(
        titulo: "Combinado da entrega de sexta",
        visaoGeral: "A entrega ficou para sexta, até as 18h, com a versão final pronta na quinta para revisão. A reunião com o cliente passou para segunda, às 10h.",
        temas: [Tema(titulo: "Entrega", detalhe: "Sexta, até as 18h, com revisão na quinta.")],
        citacoes: [Citacao(texto: "A entrega é na sexta, até as seis da tarde.", speaker: "S1", start: 0)],
        proximosPassos: [
            ProximoPasso(descricao: "Mandar a versão final na quinta"),
            ProximoPasso(descricao: "Remarcar a reunião com o cliente para segunda, às 10h"),
        ]
    )
}

/// Gravação de mentira: o tempo corre de verdade, a voz é sintética e o
/// arquivo em disco é tocável. Funciona sem microfone e sem permissão.
@MainActor
final class SessaoSimuladaIOS: SessaoDeGravacaoIOS {
    let id = UUID()
    var aoTranscreverAoVivo: (@MainActor @Sendable (String) -> Void)?
    var aoInterromper: (@MainActor @Sendable (CapturaIOS.Interrupcao) -> Void)?
    var aoRetomarSozinha: (@MainActor @Sendable () -> Void)?
    /// Erro que `iniciar()` deve lançar, para testar permissão negada e disco cheio.
    var erroAoIniciar: (any Error)?
    var calada = false
    /// O tempo que o sistema leva para pedir a permissão e abrir o microfone.
    var demoraParaAbrir: Duration = .zero
    private(set) var descartada = false
    private var desistiu = false

    private let armazenamento: Armazenamento
    private var acumulado: TimeInterval = 0
    private var retomadaEm: Date?
    private var fala: Task<Void, Never>?

    init(armazenamento: Armazenamento) {
        self.armazenamento = armazenamento
    }

    var tempoDecorrido: TimeInterval {
        acumulado + (retomadaEm.map { Date.now.timeIntervalSince($0) } ?? 0)
    }

    var gravandoAgora: Bool { retomadaEm != nil }

    var nivelNormalizado: Float {
        guard retomadaEm != nil, !calada else { return 0 }
        let tempo = tempoDecorrido
        guard tempo.truncatingRemainder(dividingBy: 2.8) < 2.3 else { return 0.02 }
        let silaba = pow(sin(.pi * (tempo * 3.8).truncatingRemainder(dividingBy: 1)), 1.35)
        return Float(0.15 + 0.75 * (0.55 + 0.45 * pow(sin(tempo * 4.2), 2)) * silaba)
    }

    func desistir() { desistiu = true }

    func iniciar() async throws {
        if demoraParaAbrir > .zero { try? await Task.sleep(for: demoraParaAbrir) }
        if desistiu { throw CancellationError() }
        if let erroAoIniciar { throw erroAoIniciar }
        retomadaEm = .now
        falar()
    }

    func pausar() async { parar(o: ()) }

    func continuar() async {
        retomadaEm = .now
        falar()
        if interromperAoVoltar {
            interromperAoVoltar = false
            simularInterrupcao()
        }
    }

    /// Outra ligação chega logo depois de o microfone voltar.
    var interromperAoVoltar = false

    func retomarDepoisDaInterrupcao() async -> Bool {
        await continuar()
        return true
    }

    func parar() async -> SessaoGravacao.Resultado {
        parar(o: ())
        let duracao = acumulado
        if let url = try? armazenamento.criarArquivoDeAudio(id: id, nome: Armazenamento.Nome.microfone) {
            try? SementesDeConversas.gravarVozSintetica(em: url, duracao: duracao)
        }
        return SessaoGravacao.Resultado(
            id: id,
            pastaRelativa: Armazenamento.caminhoRelativo(id: id),
            duracao: duracao,
            capturouAudioDoSistema: false,
            bytesMixagem: 0,
            avisos: []
        )
    }

    func descartar() async {
        parar(o: ())
        descartada = true
    }

    /// O que o sistema faria numa ligação.
    func simularInterrupcao(_ motivo: CapturaIOS.Interrupcao = .ligacaoOuOutroApp) {
        parar(o: ())
        aoInterromper?(motivo)
    }

    func simularFimDaInterrupcao() async {
        await continuar()
        aoRetomarSozinha?()
    }

    private func parar(o _: Void) {
        acumulado = tempoDecorrido
        retomadaEm = nil
        fala?.cancel()
        fala = nil
    }

    private func falar() {
        fala?.cancel()
        fala = Task { [weak self] in
            let palavras = SementesDeConversas.falasDeExemplo.map(\.1).joined(separator: " ").split(separator: " ")
            var dito: [Substring] = []
            for palavra in palavras {
                try? await Task.sleep(for: .milliseconds(280))
                guard !Task.isCancelled, let self else { return }
                dito.append(palavra)
                self.aoTranscreverAoVivo?(dito.joined(separator: " "))
            }
        }
    }
}
#endif
