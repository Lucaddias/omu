import Foundation
import PapagaioCore
import Synchronization
import Testing
@testable import OmuIOS

@MainActor
struct ProcessadorIOSTests {
    /// Pipeline controlado pelo teste.
    private final class Motor: Sendable {
        private struct Estado {
            var simultaneas = 0
            var maximo = 0
            var chamadas = 0
        }
        private let estado = Mutex(Estado())
        let erro: (any Error & Sendable)?
        let espera: Duration
        let esperaDoResumo: Duration

        init(
            erro: (any Error & Sendable)? = nil, espera: Duration = .milliseconds(80), esperaDoResumo: Duration = .zero
        ) {
            self.erro = erro
            self.espera = espera
            self.esperaDoResumo = esperaDoResumo
        }

        var maximoSimultaneo: Int { estado.withLock(\.maximo) }
        var chamadas: Int { estado.withLock(\.chamadas) }

        func transcrever() async throws -> [Trecho] {
            estado.withLock {
                $0.chamadas += 1
                $0.simultaneas += 1
                $0.maximo = max($0.maximo, $0.simultaneas)
            }
            defer { estado.withLock { $0.simultaneas -= 1 } }
            try await Task.sleep(for: espera)
            if let erro { throw erro }
            return SementesDeConversas.trechosDeExemplo(duracao: 10)
        }
    }

    private struct Banca {
        let processador: ProcessadorIOS
        let modelos: ModelosIOS
        let repositorio: SwiftDataRepository
        let ambiente: AmbienteOmuIOS
        let ids: [ArquivoID]
    }

    private func montar(_ motor: Motor, conversas: Int, ambiente: AmbienteOmuIOS = .deTeste()) async throws -> Banca {
        let armazenamento = Armazenamento(raiz: ambiente.raiz)
        let repositorio = SwiftDataRepository(
            modelContainer: try SwiftDataRepository.containerLocal(nome: ambiente.nomeDoBanco, emMemoria: true)
        )
        var ids: [ArquivoID] = []
        for _ in 0..<conversas {
            let id = ArquivoID()
            let url = try armazenamento.criarArquivoDeAudio(id: id.rawValue, nome: Armazenamento.Nome.microfone)
            try SementesDeConversas.gravarVozSintetica(em: url, duracao: 1)
            try await repositorio.salvar(Arquivo(
                id: id, titulo: "t", duracao: 1,
                pastaRelativa: Armazenamento.caminhoRelativo(id: id.rawValue), espaco: EspacoID()
            ))
            ids.append(id)
        }
        let modelos = ModelosIOS(armazenamento: armazenamento, defaults: ambiente.defaults, ciclo: CicloDeVidaDeModelos())
        let processador = ProcessadorIOS(defaults: ambiente.defaults, modelos: modelos) { repositorio in
            PipelineDeArquivo(
                armazenamento: armazenamento, repositorio: ConversasQueExistem(base: repositorio),
                idTranscricao: "teste", idResumo: "teste",
                transcrever: { _, _ in try await motor.transcrever() },
                resumir: { _ in
                    try await Task.sleep(for: motor.esperaDoResumo)
                    throw URLError(.notConnectedToInternet)
                }
            )
        }
        processador.conectar(repositorio)
        return Banca(
            processador: processador, modelos: modelos, repositorio: repositorio, ambiente: ambiente, ids: ids
        )
    }

    @Test func transcreveUmaDeCadaVez() async throws {
        let motor = Motor()
        let banca = try await montar(motor, conversas: 4)
        banca.ids.forEach(banca.processador.transcrever)
        #expect(banca.processador.fases.count == 4)
        #expect(await LojaDeTeste.esperar { !banca.processador.ocupado })
        #expect(motor.chamadas == 4)
        #expect(motor.maximoSimultaneo == 1)
        for id in banca.ids {
            #expect(try await banca.repositorio.buscarCompleto(id: id)?.trechos.isEmpty == false)
        }
    }

    @Test func falhaFicaGuardadaEntreAberturas() async throws {
        let motor = Motor(erro: TranscricaoApple.Falha.permissao)
        let banca = try await montar(motor, conversas: 1)
        let id = try #require(banca.ids.first)
        banca.processador.transcrever(id)
        #expect(await LojaDeTeste.esperar { banca.processador.falhas[id] != nil })
        #expect(banca.processador.falhas[id] == .semPermissaoDeFala)

        let reaberto = try await montar(motor, conversas: 0, ambiente: banca.ambiente)
        #expect(reaberto.processador.falhas[id] == .semPermissaoDeFala)
        // Quem falhou espera a pessoa: não recomeça sozinho a cada abertura.
        reaberto.processador.retomar(semTranscricao: [id], comAudio: [id], vivas: [id])
        #expect(!reaberto.processador.ocupado)
    }

    @Test func resumoQueFalhaNaoPerdeATranscricao() async throws {
        let banca = try await montar(Motor(), conversas: 1)
        let id = try #require(banca.ids.first)
        banca.processador.transcrever(id)
        #expect(await LojaDeTeste.esperar { !banca.processador.ocupado })
        banca.processador.resumir(id)
        #expect(await LojaDeTeste.esperar { banca.processador.falhas[id] != nil })
        #expect(banca.processador.falhas[id]?.ehDoResumo == true)
        #expect(try await banca.repositorio.buscarCompleto(id: id)?.trechos.isEmpty == false)
    }

    @Test func transcreverDeNovoQueFalhaNaoSeDizFalhaDoResumo() async throws {
        let banca = try await montar(Motor(erro: URLError(.cannotDecodeContentData)), conversas: 1)
        let id = try #require(banca.ids.first)
        var pronta = try #require(try await banca.repositorio.buscarCompleto(id: id))
        pronta.trechos = SementesDeConversas.trechosDeExemplo(duracao: 1)
        try await banca.repositorio.salvar(pronta)
        banca.processador.transcrever(id)
        #expect(await LojaDeTeste.esperar { banca.processador.falhas[id] != nil })
        #expect(banca.processador.falhas[id]?.ehDoResumo == false)
    }

    @Test func resumoAutomaticoQueFalhaNaoMandaTranscreverDeNovo() async throws {
        // O erro chega assim que o resumo começa, antes de a tela saber da etapa.
        for _ in 0..<5 {
            let banca = try await montar(Motor(espera: .zero), conversas: 1)
            let id = try #require(banca.ids.first)
            banca.processador.resumir(id)
            #expect(await LojaDeTeste.esperar { !banca.processador.ocupado })
            banca.processador.transcrever(id)
            #expect(await LojaDeTeste.esperar { !banca.processador.ocupado })
            banca.processador.resumir(id)
            #expect(await LojaDeTeste.esperar { banca.processador.falhas[id] != nil })
            #expect(banca.processador.falhas[id]?.ehDoResumo == true)
        }
    }

    @Test func motorQueCancelaSozinhoNaoPrendeAConversa() async throws {
        let banca = try await montar(Motor(erro: CancellationError()), conversas: 1)
        let id = try #require(banca.ids.first)
        banca.processador.transcrever(id)
        #expect(await LojaDeTeste.esperar { banca.processador.falhas[id] != nil })
        #expect(!banca.processador.ocupado)
    }

    @Test func apagarNoMeioParaETocaAProxima() async throws {
        let banca = try await montar(Motor(espera: .milliseconds(400)), conversas: 2)
        banca.ids.forEach(banca.processador.transcrever)
        try await Task.sleep(for: .milliseconds(80))
        banca.processador.esquecer(banca.ids[0])
        #expect(banca.processador.fases[banca.ids[0]] == nil)
        #expect(await LojaDeTeste.esperar { !banca.processador.ocupado })
        #expect(try await banca.repositorio.buscarCompleto(id: banca.ids[1])?.trechos.isEmpty == false)
        #expect(banca.processador.falhas.isEmpty)
    }

    @Test func quemDerrubouOAppDuasVezesNaoTentaDeNovoSozinho() async throws {
        let ambiente = AmbienteOmuIOS.deTeste()
        let id = ArquivoID()
        ambiente.defaults.set(
            try JSONEncoder().encode([id.rawValue.uuidString: 2]), forKey: "omu.ios.tentativasDeProcessamento"
        )
        let banca = try await montar(Motor(), conversas: 0, ambiente: ambiente)
        banca.processador.retomar(semTranscricao: [id], comAudio: [id], vivas: [id])
        #expect(!banca.processador.ocupado)
        #expect(banca.processador.falhas[id] != nil)
    }

    /// Outro processador sobre o mesmo banco e os mesmos ajustes: o app que
    /// abre depois de ter sido encerrado.
    private func reabrir(_ banca: Banca) -> ProcessadorIOS {
        let armazenamento = Armazenamento(raiz: banca.ambiente.raiz)
        let modelos = ModelosIOS(
            armazenamento: armazenamento, defaults: banca.ambiente.defaults, ciclo: CicloDeVidaDeModelos()
        )
        let novo = ProcessadorIOS(defaults: banca.ambiente.defaults, modelos: modelos) { repositorio in
            PipelineDeArquivo(
                armazenamento: armazenamento, repositorio: ConversasQueExistem(base: repositorio),
                idTranscricao: "teste", idResumo: "teste",
                transcrever: { _, _ in SementesDeConversas.trechosDeExemplo(duracao: 5) },
                resumir: { _ in SementesDeConversas.resumoDeExemplo }
            )
        }
        novo.conectar(banca.repositorio)
        return novo
    }

    @Test func pedidoDeResumoSobreviveAoEncerramento() async throws {
        let banca = try await montar(Motor(esperaDoResumo: .seconds(60)), conversas: 1)
        let id = try #require(banca.ids.first)
        banca.processador.transcrever(id)
        #expect(await LojaDeTeste.esperar { !banca.processador.ocupado })
        banca.processador.resumir(id)
        #expect(await LojaDeTeste.esperar { banca.processador.fases[id] == .resumindo })

        let reaberto = reabrir(banca)
        // Já tem transcrição: só a fila guardada sabe que falta algo.
        reaberto.retomar(semTranscricao: [], comAudio: [id], vivas: [id])
        #expect(await LojaDeTeste.esperar { !reaberto.ocupado })
        #expect(try await banca.repositorio.buscarCompleto(id: id)?.resumo != nil)
        banca.processador.esquecer(id)
    }

    @Test func transcreverDeNovoSobreviveAoEncerramento() async throws {
        let banca = try await montar(Motor(espera: .seconds(60)), conversas: 1)
        let id = try #require(banca.ids.first)
        var pronta = try #require(try await banca.repositorio.buscarCompleto(id: id))
        pronta.trechos = SementesDeConversas.trechosDeExemplo(duracao: 1)
        pronta.engineTranscricao = "antiga"
        try await banca.repositorio.salvar(pronta)
        banca.processador.transcrever(id)
        #expect(await LojaDeTeste.esperar { banca.processador.fases[id] == .transcrevendo })

        let reaberto = reabrir(banca)
        reaberto.retomar(semTranscricao: [], comAudio: [id], vivas: [id])
        #expect(await LojaDeTeste.esperar { !reaberto.ocupado })
        #expect(try await banca.repositorio.buscarCompleto(id: id)?.engineTranscricao == "teste")
        banca.processador.esquecer(id)
    }

    @Test func conversaApagadaDeVezEmOutroAparelhoNaoVolta() async throws {
        let banca = try await montar(Motor(espera: .milliseconds(400)), conversas: 1)
        let id = try #require(banca.ids.first)
        banca.processador.transcrever(id)
        #expect(await LojaDeTeste.esperar { banca.processador.fases[id] == .transcrevendo })
        try await banca.repositorio.moverParaLixeira(id)
        try await banca.repositorio.apagar(id, em: Armazenamento(raiz: banca.ambiente.raiz))

        #expect(await LojaDeTeste.esperar { !banca.processador.ocupado })
        #expect(try await banca.repositorio.buscarCompleto(id: id) == nil)
        #expect(banca.processador.falhas.isEmpty)
    }

    @Test func semModeloDoWhisperPedeODownload() async throws {
        let ambiente = AmbienteOmuIOS.deTeste()
        MotorDeTranscricao.whisper.guardar(em: ambiente.defaults)
        let banca = try await montar(Motor(), conversas: 1, ambiente: ambiente)
        let id = try #require(banca.ids.first)
        banca.processador.transcrever(id)
        #expect(banca.processador.falhas[id] == .faltaModelo)
        #expect(SituacaoDaConversa.falhou(.faltaModelo).acao == .baixarModelo)

        // E também quem é retomado na abertura, sem passar pelo botão.
        let reaberto = try await montar(Motor(), conversas: 1, ambiente: ambiente)
        let outra = try #require(reaberto.ids.first)
        reaberto.processador.retomar(semTranscricao: [outra], comAudio: [outra], vivas: [outra])
        #expect(await LojaDeTeste.esperar { reaberto.processador.falhas[outra] == .faltaModelo })
    }

    @Test func pedirSemModeloNaoPrendeAFila() async throws {
        let banca = try await montar(Motor(espera: .seconds(30)), conversas: 2)
        var transcrita = try #require(try await banca.repositorio.buscarCompleto(id: banca.ids[1]))
        transcrita.trechos = SementesDeConversas.trechosDeExemplo(duracao: 5)
        try await banca.repositorio.salvar(transcrita)
        banca.processador.transcrever(banca.ids[0])
        banca.processador.resumir(banca.ids[1])
        banca.modelos.motor = .whisper
        banca.processador.transcrever(banca.ids[0])
        #expect(banca.processador.falhas[banca.ids[0]] == .faltaModelo)
        // O resumo não depende do modelo e chega à vez dele.
        #expect(await LojaDeTeste.esperar { !banca.processador.ocupado })
        #expect(banca.processador.falhas[banca.ids[1]]?.ehDoResumo == true)
    }

    @Test func voltarParaOIPhoneRetomaQuemEsperavaOWhisper() async throws {
        let loja = await LojaDeTeste.aberta(semente: .vazia) { MotorDeTranscricao.whisper.guardar(em: $0.defaults) }
        await loja.gravador.iniciar()
        try await Task.sleep(for: .milliseconds(1_200))
        let id = try #require(await loja.concluirGravacao())
        #expect(loja.processador.falhas[id] == .faltaModelo)
        loja.modelos.motor = .apple
        #expect(loja.processador.falhas[id] == nil)
        #expect(await LojaDeTeste.esperar { loja.cartao(id)?.temTranscricao == true })
    }
}
