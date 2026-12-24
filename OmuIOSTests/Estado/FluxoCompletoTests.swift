import Foundation
import PapagaioCore
import Testing
@testable import OmuIOS

/// O caminho que mais importa: gravar, concluir, transcrever, resumir.
@MainActor
struct FluxoCompletoTests {
    @Test func gravarAteResumir() async throws {
        let loja = await LojaDeTeste.aberta(semente: .vazia)
        await loja.gravador.iniciar()
        loja.gravador.anotar("anotei", em: 0.3)
        try await Task.sleep(for: .milliseconds(1_200))
        let id = try #require(await loja.concluirGravacao())

        #expect(RascunhoDeGravacaoIOS.todos(em: loja.ambiente.defaults).isEmpty)
        #expect(loja.cartao(id) != nil)
        #expect(loja.cartao(id).map(loja.situacao(de:))?.estaTrabalhando == true)
        #expect(await LojaDeTeste.esperar { loja.cartao(id)?.temTranscricao == true })
        #expect(loja.cartao(id).map(loja.situacao(de:)) == .semResumo)

        loja.processador.resumir(id)
        #expect(await LojaDeTeste.esperar { loja.cartao(id)?.temResumo == true })
        #expect(loja.cartao(id).map(loja.situacao(de:)) == .pronta)
        #expect(loja.cartao(id)?.titulo == SementesDeConversas.resumoDeExemplo.titulo)
        #expect(loja.cartao(id)?.quantidadeDeNotas == 1)
    }

    @Test func oNomeDadoDuranteATranscricaoFica() async throws {
        let loja = await LojaDeTeste.aberta(semente: .vazia)
        await loja.gravador.iniciar()
        try await Task.sleep(for: .milliseconds(1_200))
        let id = try #require(await loja.concluirGravacao())
        await loja.biblioteca.renomear(id, para: "Reunião de quarta")
        #expect(loja.processador.ocupado)
        #expect(await LojaDeTeste.esperar { !loja.processador.ocupado })
        #expect(loja.cartao(id)?.temTranscricao == true)
        #expect(loja.cartao(id)?.titulo == "Reunião de quarta")
    }

    @Test func gravarAntesDeAAberturaTerminarNaoConfundeAsDuas() async throws {
        let ambiente = AmbienteOmuIOS.deTeste()
        let armazenamento = Armazenamento(raiz: ambiente.raiz)
        let antiga = UUID()
        let url = try armazenamento.criarArquivoDeAudio(id: antiga, nome: Armazenamento.Nome.microfone)
        try SementesDeConversas.gravarVozSintetica(em: url, duracao: 3)
        RascunhoDeGravacaoIOS(id: antiga, criadaEm: .now, notas: []).guardar(em: ambiente.defaults)

        let loja = OmuIOSStore(ambiente: ambiente)
        await loja.abrir()
        // Tocou na bola enquanto ela ainda caía.
        await loja.gravador.iniciar()
        let nova = try #require(loja.gravador.idEmCurso)
        await loja.terminarDeAbrir()
        #expect(loja.biblioteca.cartoes.map(\.id.rawValue) == [antiga])
        #expect(RascunhoDeGravacaoIOS.todos(em: ambiente.defaults).map(\.id) == [nova])
        #expect(loja.gravador.captando)

        try await Task.sleep(for: .milliseconds(1_100))
        #expect(await loja.concluirGravacao()?.rawValue == nova)
        #expect(loja.biblioteca.cartoes.count == 2)
    }

    @Test func conversaSemTranscricaoComecaSozinha() async throws {
        let loja = await LojaDeTeste.aberta()
        // A semente tem uma conversa com áudio e sem transcrição.
        #expect(await LojaDeTeste.esperar { loja.biblioteca.cartoes.allSatisfy(\.foiTranscrita) })
    }

    /// O app fechou com um resumo na fila e uma gravação pela metade. A
    /// gravação entra na fila primeiro, e não pode apagar o pedido antigo.
    @Test func reabrirRetomaOResumoEAGravacao() async throws {
        let ambiente = AmbienteOmuIOS.deTeste(semente: .padrao)
        let antes = OmuIOSStore(ambiente: ambiente)
        await antes.abrir()
        let semResumo = try #require(antes.biblioteca.cartoes.first { $0.temTranscricao && !$0.temResumo }).id
        antes.processador.resumir(semResumo)
        #expect(ambiente.defaults.data(forKey: "omu.ios.filaDeProcessamento") != nil)
        let fila = ambiente.defaults.data(forKey: "omu.ios.filaDeProcessamento")
        antes.processador.esquecer(semResumo)
        // Como estava no disco quando o processo morreu.
        ambiente.defaults.set(fila, forKey: "omu.ios.filaDeProcessamento")
        let id = UUID()
        let url = try Armazenamento(raiz: ambiente.raiz).criarArquivoDeAudio(id: id, nome: Armazenamento.Nome.microfone)
        try SementesDeConversas.gravarVozSintetica(em: url, duracao: 3)
        RascunhoDeGravacaoIOS(id: id, criadaEm: .now, notas: []).guardar(em: ambiente.defaults)

        var outraVez = ambiente
        outraVez.semente = nil
        let depois = OmuIOSStore(ambiente: outraVez)
        await depois.abrir()
        await depois.terminarDeAbrir()
        #expect(await LojaDeTeste.esperar(ate: .seconds(20)) {
            depois.cartao(semResumo)?.temResumo == true
                && depois.cartao(ArquivoID(rawValue: id))?.temTranscricao == true
        })
        #expect(await LojaDeTeste.esperar { ambiente.defaults.data(forKey: "omu.ios.filaDeProcessamento") == nil })
    }

    @Test func abrirDuasVezesNaoDuplicaNada() async {
        let loja = await LojaDeTeste.aberta()
        let ids = loja.biblioteca.cartoes.map(\.id)
        await loja.abrir()
        #expect(loja.biblioteca.cartoes.map(\.id) == ids)
    }
}
