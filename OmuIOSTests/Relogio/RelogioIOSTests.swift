import Foundation
import PapagaioCore
import Testing
@testable import OmuIOS

@MainActor
struct RelogioIOSTests {
    private func criarLoja(
        ambiente: AmbienteOmuIOS? = nil,
        transporte: TransporteDeMentira = TransporteDeMentira(),
        ajustar: (inout AmbienteOmuIOS) -> Void = { _ in }
    ) async -> (OmuIOSStore, TransporteDeMentira) {
        var config = ambiente ?? AmbienteOmuIOS.deTeste(semente: .vazia)
        ajustar(&config)
        let loja = OmuIOSStore(ambiente: config, transporteDoRelogio: transporte)
        await loja.abrir()
        await loja.terminarDeAbrir()
        return (loja, transporte)
    }

    @Test func audioRecebidoViraConversaComDataDuracaoTituloProvisorioEMarcas() async throws {
        let (loja, transporte) = await criarLoja {
            MotorDeTranscricao.whisper.guardar(em: $0.defaults)
        }
        let criadaEm = Date(timeIntervalSince1970: 1_760_100_000)
        let marca1 = MarcaDoRelogio(id: UUID(), criadaEm: criadaEm.addingTimeInterval(1), instante: 1.2)
        let marca2 = MarcaDoRelogio(id: UUID(), criadaEm: criadaEm.addingTimeInterval(5), instante: 99)
        let gravacao = ApoioDoRelogio.gravacao(criadaEm: criadaEm, duracao: 3, marcas: [marca1, marca2])
        try ApoioDoRelogio.entregarAudio(em: loja.ambiente.raiz, gravacao: gravacao, duracaoDaVoz: 3)

        await loja.relogio.receber()
        await loja.relogio.esperarAvisos()

        let id = ArquivoID(rawValue: gravacao.id)
        let conversa = try #require(try await loja.abrirConversa(id))
        #expect(conversa.criadoEm == criadaEm)
        #expect(abs(conversa.duracao - 3) < 0.5)
        #expect(conversa.titulo == BibliotecaIOS.tituloProvisorio(em: criadaEm))
        #expect(conversa.notas.count == 2)
        #expect(conversa.notas.allSatisfy { $0.tipo == .marcador })
        let primeiraNota = try #require(conversa.notas.first { $0.id == marca1.id })
        let segundaNota = try #require(conversa.notas.first { $0.id == marca2.id })
        #expect(abs(primeiraNota.start - 1.2) < 0.01)
        #expect(abs(segundaNota.start - conversa.duracao) < 0.01)
        #expect(transporte.atualizacoes.contains { $0.id == gravacao.id })
    }

    @Test func respostaSalvaSoSaiDepoisDaConversaNoBanco() async throws {
        let transporte = TransporteDeMentira()
        let (loja, _) = await criarLoja(transporte: transporte) {
            MotorDeTranscricao.whisper.guardar(em: $0.defaults)
        }
        var estavaNoBancoQuandoEnviou = false
        var enviouSalva = false
        transporte.aoEnviar = { mensagem in
            guard case let .atualizar(atualizacao) = mensagem,
                  case .salva = atualizacao.conteudo else { return }
            enviouSalva = true
            estavaNoBancoQuandoEnviou = loja.cartao(ArquivoID(rawValue: atualizacao.id)) != nil
        }

        let gravacao = ApoioDoRelogio.gravacao(duracao: 2)
        try ApoioDoRelogio.entregarAudio(em: loja.ambiente.raiz, gravacao: gravacao, duracaoDaVoz: 2)
        await loja.relogio.receber()
        await loja.relogio.esperarAvisos()

        #expect(enviouSalva)
        #expect(estavaNoBancoQuandoEnviou)

        // Sem repositório na biblioteca, guardarDoRelogio falha: não responde "salva" e mantém o áudio na caixa.
        let ambienteSemBanco = AmbienteOmuIOS.deTeste(semente: .vazia)
        let armazenamento = Armazenamento(raiz: ambienteSemBanco.raiz)
        let icloud = ICloudPessoalIOS(ambiente: ambienteSemBanco, armazenamento: armazenamento)
        let bibliotecaSemBanco = BibliotecaIOS(
            armazenamento: armazenamento, icloud: icloud,
            pastas: PastasIOS(padroes: ambienteSemBanco.defaults), avisos: Avisos()
        )
        let modelos = ModelosIOS(
            armazenamento: armazenamento, defaults: ambienteSemBanco.defaults, ciclo: CicloDeVidaDeModelos()
        )
        let processador = ProcessadorIOS(defaults: ambienteSemBanco.defaults, modelos: modelos) {
            PipelineIOS.simulado(repositorio: $0, armazenamento: armazenamento)
        }
        let transporteIsolado = TransporteDeMentira()
        let relogio = RelogioIOS(
            ambiente: ambienteSemBanco, armazenamento: armazenamento, icloud: icloud,
            biblioteca: bibliotecaSemBanco, processador: processador, transporte: transporteIsolado
        )
        let repositorio = SwiftDataRepository(
            modelContainer: try SwiftDataRepository.containerLocal(nome: ambienteSemBanco.nomeDoBanco, emMemoria: true)
        )
        relogio.conectar(repositorio)

        let gravacao2 = ApoioDoRelogio.gravacao(duracao: 2)
        try ApoioDoRelogio.entregarAudio(em: ambienteSemBanco.raiz, gravacao: gravacao2, duracaoDaVoz: 2)
        await relogio.receber()
        await relogio.esperarAvisos()

        #expect(transporteIsolado.atualizacoes.isEmpty)
        let caixa = CaixaDeAudioDoRelogio(raiz: ApoioDoRelogio.caminhoDaCaixa(em: ambienteSemBanco.raiz))
        #expect(caixa.listar().map(\.gravacao.id) == [gravacao2.id])
    }

    @Test func mesmoAudioDeNovoNaoCriaOutraConversaERespondeOutraVez() async throws {
        let (loja, transporte) = await criarLoja {
            MotorDeTranscricao.whisper.guardar(em: $0.defaults)
        }
        let gravacao = ApoioDoRelogio.gravacao(duracao: 2)
        try ApoioDoRelogio.entregarAudio(em: loja.ambiente.raiz, gravacao: gravacao, duracaoDaVoz: 2)
        await loja.relogio.receber()
        await loja.relogio.esperarAvisos()

        let revisaoInicial = try #require(transporte.atualizacoes.last?.revisao)
        let totalInicial = transporte.atualizacoes.count

        try ApoioDoRelogio.entregarAudio(em: loja.ambiente.raiz, gravacao: gravacao, duracaoDaVoz: 2)
        await loja.relogio.receber()
        await loja.relogio.esperarAvisos()

        #expect(loja.biblioteca.cartoes.count == 1)
        #expect(CaixaDeAudioDoRelogio(raiz: ApoioDoRelogio.caminhoDaCaixa(em: loja.ambiente.raiz)).listar().isEmpty)
        #expect(transporte.atualizacoes.count > totalInicial)
        let ultima = try #require(transporte.atualizacoes.last)
        #expect(ultima.revisao > revisaoInicial)
        guard case .salva = ultima.conteudo else {
            Issue.record("Esperava .salva ao receber áudio repetido, veio \(ultima.conteudo)")
            return
        }
    }

    @Test func naLixeiraRespondeApagadaENaoTrazDeVolta() async throws {
        let (loja, transporte) = await criarLoja {
            MotorDeTranscricao.whisper.guardar(em: $0.defaults)
        }
        let gravacao = ApoioDoRelogio.gravacao(duracao: 2)
        let id = ArquivoID(rawValue: gravacao.id)
        try ApoioDoRelogio.entregarAudio(em: loja.ambiente.raiz, gravacao: gravacao, duracaoDaVoz: 2)
        await loja.relogio.receber()
        await loja.relogio.esperarAvisos()

        await loja.biblioteca.apagar(id)
        await loja.relogio.esperarAvisos()
        #expect(transporte.atualizacoes.last?.conteudo == .apagada)
        let totalAntesDoReenvio = transporte.atualizacoes.count

        try ApoioDoRelogio.entregarAudio(em: loja.ambiente.raiz, gravacao: gravacao, duracaoDaVoz: 2)
        await loja.relogio.receber()
        await loja.relogio.esperarAvisos()

        #expect(loja.biblioteca.cartoes.isEmpty)
        #expect(CaixaDeAudioDoRelogio(raiz: ApoioDoRelogio.caminhoDaCaixa(em: loja.ambiente.raiz)).listar().isEmpty)
        #expect(transporte.atualizacoes.count == totalAntesDoReenvio + 1)
        #expect(transporte.atualizacoes.last?.conteudo == .apagada)
    }

    @Test func restauradaVoltaAResponderSalva() async throws {
        let (loja, transporte) = await criarLoja {
            MotorDeTranscricao.whisper.guardar(em: $0.defaults)
        }
        let gravacao = ApoioDoRelogio.gravacao(duracao: 2)
        let id = ArquivoID(rawValue: gravacao.id)
        try ApoioDoRelogio.entregarAudio(em: loja.ambiente.raiz, gravacao: gravacao, duracaoDaVoz: 2)
        await loja.relogio.receber()
        await loja.relogio.esperarAvisos()

        await loja.biblioteca.apagar(id)
        await loja.relogio.esperarAvisos()
        let revisaoApagada = try #require(transporte.atualizacoes.last?.revisao)

        await loja.biblioteca.restaurar(id)
        await loja.relogio.esperarAvisos()

        #expect(loja.cartao(id) != nil)
        let aposRestaurar = try #require(transporte.atualizacoes.last)
        #expect(aposRestaurar.revisao > revisaoApagada)
        guard case .salva = aposRestaurar.conteudo else {
            Issue.record("Esperava .salva ao restaurar, veio \(aposRestaurar.conteudo)")
            return
        }

        try ApoioDoRelogio.entregarConsulta([gravacao.id], em: loja.ambiente.raiz)
        await loja.relogio.receber()
        await loja.relogio.esperarAvisos()
        let aposConsulta = try #require(transporte.atualizacoes.last)
        #expect(aposConsulta.revisao > aposRestaurar.revisao)
        guard case .salva = aposConsulta.conteudo else {
            Issue.record("Esperava .salva na consulta após restaurar, veio \(aposConsulta.conteudo)")
            return
        }
    }

    @Test func audioQueNaoAbreRespondeImportacaoFalhouESaiDaCaixa() async throws {
        let (loja, transporte) = await criarLoja {
            MotorDeTranscricao.whisper.guardar(em: $0.defaults)
        }
        let casos: [(FormatoDeAudioDoRelogio, Data)] = [
            (.m4a, Data("isto não é áudio".utf8)),
            (.wav, Data("isto não é áudio".utf8)),
            (.m4a, Data()),
            (.wav, Data()),
        ]
        for (formato, dados) in casos {
            let gravacao = ApoioDoRelogio.gravacao(duracao: 2, formato: formato)
            try ApoioDoRelogio.entregarDadosInvalidos(em: loja.ambiente.raiz, gravacao: gravacao, dados: dados)
            await loja.relogio.receber()
            await loja.relogio.esperarAvisos()

            let caixa = CaixaDeAudioDoRelogio(raiz: ApoioDoRelogio.caminhoDaCaixa(em: loja.ambiente.raiz))
            #expect(caixa.listar().isEmpty)
            let ultima = try #require(transporte.atualizacoes.last { $0.id == gravacao.id })
            guard case .importacaoFalhou = ultima.conteudo else {
                Issue.record("Esperava .importacaoFalhou para \(formato.rawValue), veio \(ultima.conteudo)")
                return
            }
        }
        #expect(loja.biblioteca.cartoes.isEmpty)
    }

    @Test func transcritaMandaTextoComNomeDeVozETempo() async throws {
        let (loja, transporte) = await criarLoja()
        let gravacao = ApoioDoRelogio.gravacao(duracao: 2)
        let id = ArquivoID(rawValue: gravacao.id)
        try ApoioDoRelogio.entregarAudio(em: loja.ambiente.raiz, gravacao: gravacao, duracaoDaVoz: 2)
        await loja.relogio.receber()

        let ficouPronta = await LojaDeTeste.esperar(ate: .seconds(15)) {
            guard let ultima = transporte.atualizacoes.last,
                  case let .salva(.pronta, conversa) = ultima.conteudo else { return false }
            return conversa != nil
        }
        #expect(ficouPronta)
        guard let ultima = transporte.atualizacoes.last,
              case let .salva(.pronta, .some(conversa)) = ultima.conteudo else {
            Issue.record("Não recebeu conversa pronta do relógio")
            return
        }
        #expect(!conversa.falas.isEmpty)
        #expect(conversa.falas.first?.voz == "Falante 1")
        #expect(conversa.falas.first?.ordemDaVoz == 0)
        #expect(conversa.falas.contains { $0.voz == "Falante 2" && $0.ordemDaVoz == 1 })
        let inicios = conversa.falas.map(\.inicio)
        #expect(inicios == inicios.sorted())

        NomesDasVozes(conversa: id, defaults: loja.ambiente.defaults).renomear("S1", para: "Marina")
        loja.relogio.mudou(id)
        await loja.relogio.esperarAvisos()

        guard let comNome = transporte.atualizacoes.last,
              case let .salva(.pronta, .some(conversaRenomeada)) = comNome.conteudo else {
            Issue.record("Não recebeu conversa atualizada com nome de voz")
            return
        }
        #expect(conversaRenomeada.falas.first?.voz == "Marina")
    }
}
