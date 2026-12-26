import Foundation
import PapagaioCore
import Testing
@testable import OmuIOS

/// O que a tela da conversa promete: chegar no ponto da busca, não perder nota
/// e não se redesenhar inteira enquanto o áudio toca.
@MainActor
@Suite(.serialized)
struct ModeloDoDetalheTests {
    private func conversa(_ titulo: String, em loja: OmuIOSStore) throws -> ArquivoID {
        try #require(loja.biblioteca.cartoes.first { $0.titulo.hasPrefix(titulo) }).id
    }

    private func aberto(
        _ loja: OmuIOSStore, _ id: ArquivoID, foco: FocoNaConversa? = nil
    ) async -> ModeloDoDetalhe {
        let modelo = ModeloDoDetalhe(loja: loja, conversa: id, foco: foco)
        modelo.entrar()
        await modelo.carregar()
        return modelo
    }

    // MARK: - Busca

    @Test func aBuscaAbreNaFalaCertaComOAudioNoPonto() async throws {
        let loja = await LojaDeTeste.aberta()
        let achado = try #require(try await loja.buscar("onze bolos").first)
        let modelo = await aberto(loja, achado.id, foco: FocoNaConversa(achado, termo: "onze bolos"))
        defer { modelo.sair() }

        #expect(modelo.secao == .transcricao)
        #expect(modelo.busca.ocorrencias.count == 1)
        guard case let .fala(id)? = modelo.busca.ocorrenciaAtual?.lugar else {
            Issue.record("A ocorrência devia ser uma fala")
            return
        }
        #expect(modelo.rolagem?.destino == .fala(id))
        let fala = try #require(modelo.transcricao.falas.first { $0.id == id })
        #expect(fala.texto.contains("onze bolos"))
        #expect(await LojaDeTeste.esperar { abs(modelo.escuta.tempo - fala.inicio) < 0.05 })
        #expect(!modelo.escuta.tocando)
    }

    @Test func todaOcorrenciaDoResumoTemParaOndeRolar() async throws {
        let loja = await LojaDeTeste.aberta()
        let id = try conversa("Fechamento do lançamento", em: loja)
        // "Bruno" só aparece como responsável por um passo.
        let modelo = await aberto(loja, id, foco: FocoNaConversa(secao: .resumo, termo: "bruno"))
        defer { modelo.sair() }
        guard case let .responsavel(indice)? = modelo.busca.ocorrenciaAtual?.lugar else {
            Issue.record("Esperava o responsável, veio \(String(describing: modelo.busca.ocorrenciaAtual))")
            return
        }
        #expect(modelo.rolagem?.destino == .resumo(.passo(indice)))

        // E os outros: a tela só dá lugar na rolagem a estes quatro.
        modelo.busca.termo = "a"
        modelo.procurar()
        try #require(await LojaDeTeste.esperar { modelo.busca.ocorrencias.count > 10 })
        var lugares: Set<OcorrenciaNaConversa.Lugar> = []
        for _ in modelo.busca.ocorrencias {
            modelo.irParaOcorrencia(1)
            guard case let .resumo(destino)? = modelo.rolagem?.destino else {
                Issue.record("Sem destino"); return
            }
            lugares.insert(destino)
            switch destino {
            case .visaoGeral, .passo, .tema, .citacao: break
            default: Issue.record("A tela não tem \(destino) para rolar")
            }
        }
        #expect(lugares.count > 4)
    }

    @Test func aBuscaDaAVoltaNasPontas() async {
        let busca = BuscaNaConversa()
        busca.andar(1)
        #expect(busca.atual == nil)
        busca.termo = "SEXTA"
        await busca.procurar(em: [(.visaoGeral, "É sexta. Sexta, às 18h: séxta.")])
        #expect(busca.ocorrencias.count == 3 && busca.atual == 0)
        busca.andar(-1)
        #expect(busca.atual == 2)
        busca.andar(1)
        #expect(busca.atual == 0)
    }

    @Test func compartilharLevaANotaQueAcabouDeSerEscrita() async throws {
        let loja = await LojaDeTeste.aberta()
        let modelo = await aberto(loja, try conversa("Fechamento do lançamento", em: loja))
        defer { modelo.sair() }
        let antiga = try #require(modelo.notas.lista.first)
        modelo.notas.apagar(antiga)
        modelo.notas.rascunho = "Acabei de escrever"
        modelo.notas.guardarRascunho()
        let notas = try #require(modelo.conversaComNotas).notas
        #expect(notas.contains { $0.texto == "Acabei de escrever" } && !notas.contains(antiga))
    }

    // MARK: - Notas

    @Test func duasTelasDaMesmaConversaNaoApagamANotaUmaDaOutra() async throws {
        let loja = await LojaDeTeste.aberta()
        let id = try conversa("Reunião com a Padaria", em: loja)
        let antes = try #require(try await loja.abrirConversa(id)).notas
        let deConversas = await aberto(loja, id)
        let dePastas = await aberto(loja, id)
        defer { deConversas.sair(); dePastas.sair() }

        deConversas.notas.rascunho = "Escrita em Conversas"
        deConversas.notas.guardarRascunho()
        await deConversas.notas.esperarGravacao()
        dePastas.notas.rascunho = "Escrita em Pastas"
        dePastas.notas.guardarRascunho()
        await dePastas.notas.esperarGravacao()

        let salvas = try #require(try await loja.abrirConversa(id)).notas
        #expect(salvas.count == antes.count + 2)
        // E a segunda tela passa a mostrar a nota da primeira.
        #expect(dePastas.notas.lista == salvas)
    }

    @Test func notaEscritaAntesDeAConversaCarregarNaoSePerde() async throws {
        let loja = await LojaDeTeste.aberta()
        let id = try conversa("Reunião com a Padaria", em: loja)
        let antes = try #require(try await loja.abrirConversa(id)).notas
        let modelo = ModeloDoDetalhe(loja: loja, conversa: id)
        modelo.entrar()
        defer { modelo.sair() }
        modelo.notas.rascunho = "Rápida"
        modelo.notas.guardarRascunho()
        await modelo.carregar()
        await modelo.notas.esperarGravacao()
        #expect(modelo.notas.carregadas)
        #expect(modelo.notas.lista.count == antes.count + 1)
        #expect(try await loja.abrirConversa(id)?.notas == modelo.notas.lista)
    }

    @Test func apagarNotaDaParaDesfazerMesmoDepoisDeSair() async throws {
        let loja = await LojaDeTeste.aberta()
        let id = try conversa("Fechamento do lançamento", em: loja)
        let modelo = await aberto(loja, id)
        let nota = try #require(modelo.notas.lista.first)
        let todas = modelo.notas.lista
        modelo.notas.apagar(nota)
        await modelo.notas.esperarGravacao()
        #expect(try await loja.abrirConversa(id)?.notas.contains(nota) == false)

        modelo.sair()
        loja.avisos.executarAcao()
        await modelo.notas.esperarGravacao()
        #expect(try await loja.abrirConversa(id)?.notas == todas)
    }

    @Test func aNotaFicaNoInstanteDoPrimeiroCaractere() async throws {
        let loja = await LojaDeTeste.aberta()
        let modelo = await aberto(loja, try conversa("Fechamento do lançamento", em: loja))
        defer { modelo.sair() }
        modelo.escuta.posicionar(em: 30)
        #expect(await LojaDeTeste.esperar { abs(modelo.escuta.tempo - 30) < 0.05 })
        modelo.notas.rascunho = "P"
        modelo.escuta.posicionar(em: 50)
        #expect(await LojaDeTeste.esperar { abs(modelo.escuta.tempo - 50) < 0.05 })
        modelo.notas.rascunho = "Prazo"
        let id = try #require(modelo.notas.guardarRascunho())
        #expect(modelo.notas.lista.first { $0.id == id }?.start == 30)
    }

    // MARK: - Som

    @Test func nadaTocaDuranteUmaGravacao() async throws {
        let loja = await LojaDeTeste.aberta()
        let modelo = await aberto(loja, try conversa("Fechamento do lançamento", em: loja))
        defer { modelo.sair() }
        await loja.gravador.iniciar()
        modelo.alternarPlayer()
        modelo.alternarLeitura()
        #expect(!modelo.escuta.tocando && !modelo.leitura.lendo)
        #expect(loja.avisos.atual?.texto == "Conclua a gravação para ouvir")
        await loja.gravador.descartar()
    }

    @Test func gravarOuTrocarDeAbaCalaAConversa() async throws {
        let loja = await LojaDeTeste.aberta()
        let modelo = await aberto(loja, try conversa("Fechamento do lançamento", em: loja))
        defer { modelo.sair() }
        modelo.alternarPlayer()
        #expect(modelo.escuta.tocando)
        loja.calar()
        #expect(!modelo.escuta.tocando)
    }

    // MARK: - Desempenho

    @Test func comOAudioTocandoATelaNaoSeRedesenha() async throws {
        let loja = await LojaDeTeste.aberta()
        // Uma transcrição que termina mexe nos cartões, e o título sai deles.
        try #require(await LojaDeTeste.esperar { !loja.processador.ocupado })
        let modelo = await aberto(loja, try conversa("Fechamento do lançamento", em: loja), foco: .init(secao: .transcricao))
        defer { modelo.sair() }
        let parada = try #require(modelo.transcricao.falas.last)
        modelo.alternarPlayer()
        try #require(await LojaDeTeste.esperar { modelo.escuta.tempo > 0.2 })

        let onda = ContadorDeMudancas { _ = modelo.escuta.tempo }
        let relogio = ContadorDeMudancas { _ = modelo.escuta.segundo }
        // O que a tela, as seções e uma fala que não é a da vez leem.
        let tela = ContadorDeMudancas {
            _ = (modelo.titulo, modelo.secao, modelo.carga, modelo.escuta.audio, modelo.escuta.tocando)
            _ = (modelo.transcricao.falas.count, modelo.notasPorFala.count, modelo.busca.faixas.count)
        }
        let outraFala = ContadorDeMudancas {
            let marca = modelo.escuta.marca(de: parada.id)
            _ = (marca.ativa, marca.palavra)
        }
        try await Task.sleep(for: .seconds(2))
        print("Tocando por 2 s: onda \(onda.total), relógio \(relogio.total), tela \(tela.total), outra fala \(outraFala.total)")
        #expect(onda.total >= 10)
        #expect(relogio.total <= 3)
        #expect(tela.total == 0)
        #expect(outraFala.total == 0)
    }

    @Test func duasHorasDeConversaMontamRapido() async throws {
        let falas = (0..<1_200).map { indice in
            ("S\(indice % 4 + 1)", "Aqui vai uma frase de tamanho comum, com o número \(indice) e mais algumas palavras no fim.")
        }
        let trechos = SementesDeConversas.trechos(falas, duracao: 7_200)
        let relogio = ContinuousClock()
        var transcricao = TranscricaoParaLer.vazia
        let montar = await relogio.measure {
            transcricao = await Task.detached { TranscricaoParaLer.montar(trechos, importada: false) }.value
        }
        let textos: BuscaNaConversa.Textos = transcricao.falas.map { (.fala($0.id), $0.texto) }
        let buscar = await relogio.measure {
            let achadas = await Task.detached { BuscaNaConversa.ocorrencias(de: "número", em: textos) }.value
            #expect(achadas.count == 1_200)
        }
        let achar = relogio.measure {
            for segundo in 0..<7_200 { _ = transcricao.indice(em: TimeInterval(segundo)) }
        }
        print("2 h, \(transcricao.falas.count) falas: montar \(montar), buscar \(buscar), achar a fala 7.200 vezes \(achar)")
        #expect(transcricao.falas.count >= 1_200)
        #expect(zip(transcricao.falas, transcricao.falas.dropFirst()).allSatisfy { $0.inicio <= $1.inicio })
        // Folga grande: é o simulador, em Debug, com a máquina ocupada.
        #expect(montar < .seconds(2) && buscar < .seconds(1))
    }
}
