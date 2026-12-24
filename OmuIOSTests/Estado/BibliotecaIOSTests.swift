import Foundation
import PapagaioCore
import Testing
@testable import OmuIOS

@MainActor
struct BibliotecaIOSTests {
    @Test func abreComAsConversasMaisNovasPrimeiro() async {
        let loja = await LojaDeTeste.aberta()
        #expect(loja.abertura == .pronta)
        #expect(loja.biblioteca.carregada)
        let datas = loja.biblioteca.cartoes.map(\.entradaNaBiblioteca)
        #expect(!datas.isEmpty)
        #expect(datas == datas.sorted(by: >))
    }

    @Test func falhaAoAbrirDizEPermiteTentarDeNovo() async {
        let loja = await LojaDeTeste.aberta { $0.falhaAoAbrir = true }
        guard case .falhou = loja.abertura else {
            Issue.record("Deveria ter falhado, mas ficou \(loja.abertura)")
            return
        }
        #expect(loja.biblioteca.cartoes.isEmpty)
    }

    @Test func renomearMudaAListaEOBanco() async throws {
        let loja = await LojaDeTeste.aberta()
        let id = try #require(loja.biblioteca.cartoes.first).id
        #expect(await loja.biblioteca.renomear(id, para: "  Nome novo  "))
        #expect(loja.cartao(id)?.titulo == "Nome novo")
        let salva = try #require(try await loja.abrirConversa(id))
        #expect(salva.titulo == "Nome novo")
        #expect(salva.tituloManual == true)
    }

    @Test func renomearComNomeVazioNaoMudaNada() async throws {
        let loja = await LojaDeTeste.aberta()
        let cartao = try #require(loja.biblioteca.cartoes.first)
        #expect(await !loja.biblioteca.renomear(cartao.id, para: "   "))
        #expect(loja.cartao(cartao.id)?.titulo == cartao.titulo)
    }

    @Test func apagarVaiParaALixeiraEDesfazerTrazDeVolta() async throws {
        let loja = await LojaDeTeste.aberta()
        let antes = loja.biblioteca.cartoes
        let id = try #require(antes.first).id

        await loja.biblioteca.apagar(id)
        #expect(loja.cartao(id) == nil)
        #expect(loja.biblioteca.lixeira.map(\.id) == [id])
        #expect(loja.avisos.atual?.acao?.titulo == "Desfazer")
        #expect(loja.avisos.atual?.texto.contains(antes[0].titulo) == true)

        loja.avisos.executarAcao()
        #expect(await LojaDeTeste.esperar { loja.cartao(id) != nil })
        #expect(loja.biblioteca.cartoes.map(\.id) == antes.map(\.id))
        #expect(loja.biblioteca.lixeira.isEmpty)
    }

    @Test func apagarParaSempreLevaOAudio() async throws {
        let loja = await LojaDeTeste.aberta()
        let cartao = try #require(loja.biblioteca.cartoes.first { loja.biblioteca.temAudioLocal($0) })
        let pasta = loja.armazenamento.resolver(relativo: cartao.pastaRelativa)
        await loja.biblioteca.apagar(cartao.id)
        #expect(FileManager.default.fileExists(atPath: pasta.path))

        #expect(await loja.biblioteca.apagarDeVez(cartao.id))
        #expect(!FileManager.default.fileExists(atPath: pasta.path))
        #expect(try await loja.abrirConversa(cartao.id) == nil)
    }

    @Test func lixeiraVenceEmTrintaDias() async throws {
        let loja = await LojaDeTeste.aberta()
        let id = try #require(loja.biblioteca.cartoes.first).id
        await loja.biblioteca.apagar(id)
        let apagada = try #require(loja.biblioteca.lixeira.first)
        #expect(loja.biblioteca.diasRestantes(apagada) == 30)

        let dia = 86_400.0
        await loja.biblioteca.expurgarVencidas(agora: .now.addingTimeInterval(29 * dia))
        #expect(loja.biblioteca.lixeira.count == 1)
        await loja.biblioteca.expurgarVencidas(agora: .now.addingTimeInterval(31 * dia))
        #expect(loja.biblioteca.lixeira.isEmpty)
    }

    @Test func notasSalvasVoltamDoBanco() async throws {
        let loja = await LojaDeTeste.aberta()
        let id = try #require(loja.biblioteca.cartoes.first).id
        let notas = [NotaDaConversa(texto: "uma", start: 3), NotaDaConversa(texto: "duas", start: 9)]
        let antes = try #require(try await loja.abrirConversa(id)).notas
        let salvas = try #require(await loja.biblioteca.mudarNotas(
            de: id, gravando: notas, apagando: Set(antes.map(\.id))
        ))
        #expect(salvas == notas)
        #expect(try await loja.abrirConversa(id)?.notas == notas)
        #expect(loja.cartao(id)?.quantidadeDeNotas == 2)
    }

    @Test func importaVariosArquivosEAvisaOQueFalhou() async throws {
        let loja = await LojaDeTeste.aberta(semente: .vazia)
        let pasta = FileManager.default.temporaryDirectory
        let bom = pasta.appendingPathComponent("Reunião de teste.wav")
        let ruim = pasta.appendingPathComponent("não é áudio.txt")
        try SementesDeConversas.gravarVozSintetica(em: bom, duracao: 2)
        try Data("oi".utf8).write(to: ruim)

        await loja.biblioteca.importar([bom, ruim])
        #expect(loja.biblioteca.cartoes.map(\.titulo) == ["Reunião de teste"])
        #expect(loja.avisos.atual?.tom == .erro)
    }

    @Test func gravacaoQueNaoFoiConcluidaVoltaComAsNotas() async throws {
        let ambiente = AmbienteOmuIOS.deTeste()
        let armazenamento = Armazenamento(raiz: ambiente.raiz)
        let id = UUID()
        let url = try armazenamento.criarArquivoDeAudio(id: id, nome: Armazenamento.Nome.microfone)
        try SementesDeConversas.gravarVozSintetica(em: url, duracao: 5)
        let inicio = Date.now.addingTimeInterval(-600)
        RascunhoDeGravacaoIOS(
            id: id, criadaEm: inicio, notas: [NotaDaConversa(texto: "importante", start: 2)]
        ).guardar(em: ambiente.defaults)

        let loja = OmuIOSStore(ambiente: ambiente)
        await loja.abrir()
        await loja.terminarDeAbrir()
        let recuperada = try #require(loja.cartao(ArquivoID(rawValue: id)))
        #expect(abs(recuperada.duracao - 5) < 0.2)
        #expect(recuperada.quantidadeDeNotas == 1)
        #expect(abs(recuperada.criadoEm.timeIntervalSince(inicio)) < 1)
        #expect(RascunhoDeGravacaoIOS.todos(em: ambiente.defaults).isEmpty)
    }

    @Test func recuperacaoJuntaOQueVeioDepoisDaLigacao() async throws {
        let ambiente = AmbienteOmuIOS.deTeste()
        let armazenamento = Armazenamento(raiz: ambiente.raiz)
        let id = UUID()
        for (nome, duracao) in [("microfone.wav", 4.0), ("microfone-2.wav", 3.0)] {
            let url = try armazenamento.criarArquivoDeAudio(id: id, nome: nome)
            try SementesDeConversas.gravarVozSintetica(em: url, duracao: duracao)
        }
        RascunhoDeGravacaoIOS(id: id, criadaEm: .now, notas: []).guardar(em: ambiente.defaults)

        let loja = OmuIOSStore(ambiente: ambiente)
        await loja.abrir()
        await loja.terminarDeAbrir()
        let recuperada = try #require(loja.cartao(ArquivoID(rawValue: id)))
        #expect(abs(recuperada.duracao - 7) < 0.3)
    }

    @Test func partesQueNaoJuntamFicamGuardadasAteDarCerto() async throws {
        let ambiente = AmbienteOmuIOS.deTeste()
        let armazenamento = Armazenamento(raiz: ambiente.raiz)
        let id = UUID()
        // A primeira parte sozinha seria curta demais para guardar.
        for (nome, duracao) in [("microfone.wav", 0.4), ("microfone-2.wav", 3.0)] {
            let url = try armazenamento.criarArquivoDeAudio(id: id, nome: nome)
            try SementesDeConversas.gravarVozSintetica(em: url, duracao: duracao)
        }
        let parte = armazenamento.resolver(relativo: Armazenamento.caminhoRelativo(id: id))
            .appendingPathComponent("microfone-2.wav")
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: parte.path)
        RascunhoDeGravacaoIOS(id: id, criadaEm: .now, notas: []).guardar(em: ambiente.defaults)

        let loja = OmuIOSStore(ambiente: ambiente)
        await loja.abrir()
        await loja.terminarDeAbrir()
        #expect(loja.biblioteca.cartoes.isEmpty)
        #expect(loja.avisos.atual?.tom == .erro)
        #expect(RascunhoDeGravacaoIOS.todos(em: ambiente.defaults).map(\.id) == [id])

        // Tentar de novo com outra gravação aberta não pode encostar nela.
        await loja.gravador.iniciar()
        let nova = try #require(loja.gravador.idEmCurso)
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: parte.path)
        loja.avisos.executarAcao()
        #expect(await LojaDeTeste.esperar { !loja.biblioteca.cartoes.isEmpty })
        #expect(loja.biblioteca.cartoes.map(\.id.rawValue) == [id])
        #expect(abs(try #require(loja.biblioteca.cartoes.first).duracao - 3.4) < 0.3)
        #expect(RascunhoDeGravacaoIOS.todos(em: ambiente.defaults).map(\.id) == [nova])
        #expect(loja.gravador.captando)
        await loja.gravador.descartar()
    }

    @Test func gravacaoDescartadaQueFicouPelaMetadeVaiParaALixeira() async throws {
        let ambiente = AmbienteOmuIOS.deTeste()
        let armazenamento = Armazenamento(raiz: ambiente.raiz)
        let id = UUID()
        let url = try armazenamento.criarArquivoDeAudio(id: id, nome: Armazenamento.Nome.microfone)
        try SementesDeConversas.gravarVozSintetica(em: url, duracao: 3)
        RascunhoDeGravacaoIOS(id: id, criadaEm: .now, notas: [], descartada: true).guardar(em: ambiente.defaults)

        let loja = OmuIOSStore(ambiente: ambiente)
        await loja.abrir()
        await loja.terminarDeAbrir()
        #expect(loja.biblioteca.cartoes.isEmpty && !loja.processador.ocupado)
        #expect(loja.biblioteca.lixeira.map(\.id.rawValue) == [id])
        #expect(RascunhoDeGravacaoIOS.todos(em: ambiente.defaults).isEmpty)
    }

    @Test func pedacoIlegivelNaoSomeCalado() async throws {
        let ambiente = AmbienteOmuIOS.deTeste()
        let armazenamento = Armazenamento(raiz: ambiente.raiz)
        let id = UUID()
        for nome in ["microfone.wav", "microfone-2.wav"] {
            let url = try armazenamento.criarArquivoDeAudio(id: id, nome: nome)
            try SementesDeConversas.gravarVozSintetica(em: url, duracao: 3)
        }
        let pasta = armazenamento.resolver(relativo: Armazenamento.caminhoRelativo(id: id))
        var estragada = try Data(contentsOf: pasta.appendingPathComponent("microfone-2.wav"))
        estragada.replaceSubrange(0..<4, with: Data("????".utf8))
        try estragada.write(to: pasta.appendingPathComponent("microfone-2.wav"))
        RascunhoDeGravacaoIOS(id: id, criadaEm: .now, notas: []).guardar(em: ambiente.defaults)

        let loja = OmuIOSStore(ambiente: ambiente)
        await loja.abrir()
        await loja.terminarDeAbrir()
        let conversa = try #require(try await loja.abrirConversa(ArquivoID(rawValue: id)))
        #expect(abs(conversa.duracao - 3) < 0.2)
        #expect(conversa.notas.contains { $0.critica && $0.texto.contains("não pôde ser lido") })
        #expect(ContinuacoesDoMicrofone.temIlegivel(em: pasta))
    }

    @Test func cabecalhoEstragadoNaoEGravacaoCurta() async throws {
        let ambiente = AmbienteOmuIOS.deTeste()
        let armazenamento = Armazenamento(raiz: ambiente.raiz)
        let id = UUID()
        let url = try armazenamento.criarArquivoDeAudio(id: id, nome: Armazenamento.Nome.microfone)
        try SementesDeConversas.gravarVozSintetica(em: url, duracao: 3)
        var dados = try Data(contentsOf: url)
        dados.replaceSubrange(0..<4, with: Data("????".utf8))
        try dados.write(to: url)
        RascunhoDeGravacaoIOS(id: id, criadaEm: .now, notas: []).guardar(em: ambiente.defaults)

        let loja = OmuIOSStore(ambiente: ambiente)
        await loja.abrir()
        await loja.terminarDeAbrir()
        #expect(loja.biblioteca.cartoes.map(\.id.rawValue) == [id])
        #expect(try Data(contentsOf: url) == dados)
    }

    @Test func apagarDuasVezesAMesmaEUmaSo() async throws {
        let loja = await LojaDeTeste.aberta()
        let id = try #require(loja.biblioteca.cartoes.first).id
        await loja.biblioteca.apagar(id)
        async let uma = loja.biblioteca.apagarDeVez(id)
        async let outra = loja.biblioteca.apagarDeVez(id)
        let (a, b) = await (uma, outra)
        #expect(a && b)
        #expect(loja.biblioteca.lixeira.isEmpty)
        #expect(try await loja.abrirConversa(id) == nil)
    }

    @Test func leituraEmAndamentoNaoTrazDeVoltaOQueFoiApagado() async throws {
        let loja = await LojaDeTeste.aberta()
        for cartao in loja.biblioteca.cartoes {
            async let releitura: Void = loja.biblioteca.atualizar(cartao.id)
            async let lista: Void = loja.biblioteca.carregar()
            await loja.biblioteca.apagar(cartao.id)
            _ = await (releitura, lista)
            #expect(loja.cartao(cartao.id) == nil)
        }
        #expect(loja.biblioteca.cartoes.isEmpty)
        // E desfazer continua valendo.
        let volta = try #require(loja.biblioteca.lixeira.first).id
        await loja.biblioteca.restaurar(volta)
        await loja.biblioteca.carregar()
        #expect(loja.biblioteca.cartoes.map(\.id) == [volta])
    }

    @Test func descartarMandaParaALixeiraEDaParaVoltar() async throws {
        let loja = await LojaDeTeste.aberta(semente: .vazia)
        await loja.gravador.iniciar()
        try await Task.sleep(for: .milliseconds(1_200))
        await loja.descartarGravacao()
        #expect(loja.biblioteca.cartoes.isEmpty)
        #expect(loja.biblioteca.lixeira.count == 1)
        #expect(!loja.processador.ocupado)

        loja.avisos.executarAcao()
        #expect(await LojaDeTeste.esperar { loja.biblioteca.cartoes.count == 1 })
        // Voltou para a biblioteca: agora sim é transcrita.
        #expect(await LojaDeTeste.esperar { loja.biblioteca.cartoes.first?.temTranscricao == true })
    }

    @Test func leituraEmAndamentoNaoEscondeAConversaNova() async throws {
        let loja = await LojaDeTeste.aberta(semente: .vazia)
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Nova \(UUID().uuidString).wav")
        try SementesDeConversas.gravarVozSintetica(em: url, duracao: 1.5)
        for vez in 1...8 {
            async let releituras: Void = {
                for _ in 0..<6 { await loja.biblioteca.recarregarPorMudancaDeFora() }
            }()
            await loja.biblioteca.importar([url])
            #expect(loja.biblioteca.cartoes.count == vez)
            await releituras
            #expect(loja.biblioteca.cartoes.count == vez)
        }
    }

    @Test func buscaIgnoraCaixaEAcento() async throws {
        let loja = await LojaDeTeste.aberta()
        let achados = try await loja.buscar("ONZE BOLOS")
        #expect(achados.count == 1)
        #expect(achados.first?.cartao.titulo == "Reunião com a Padaria Aurora")
        #expect(try await loja.buscar("analise sintatica").isEmpty == false)
        #expect(try await loja.buscar("xyzabc").isEmpty)
    }

    @Test func tituloProvisorioDizODiaENaoRepeteAData() {
        var partes = DateComponents(year: 2026, month: 12, day: 23, hour: 9, minute: 5)
        partes.calendar = .current
        let titulo = BibliotecaIOS.tituloProvisorio(em: partes.date ?? .now)
        #expect(titulo == "Conversa de quarta-feira, 09:05")
    }
}
