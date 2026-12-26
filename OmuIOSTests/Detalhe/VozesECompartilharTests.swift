import Foundation
import PapagaioCore
import Testing
@testable import OmuIOS

@MainActor
struct VozesECompartilharTests {
    @Test func ninguemViraVoceSoPorEstarNoMicrofone() {
        // Uma voz só no microfone do iPhone pode ser a do professor.
        let aula = VozDaConversa.identificar([("S1", Speaker.eu)], importada: false)
        #expect(aula.map(\.padrao) == ["Falante 1"])
        let reuniao = VozDaConversa.identificar([("S2", Speaker.eu), ("S1", Speaker.eu)], importada: false)
        #expect(reuniao.map(\.padrao) == ["Falante 2", "Falante 1"])
        // Numa chamada gravada no Mac, o microfone é mesmo de quem gravou.
        let chamada = VozDaConversa.identificar(
            [("eu-S1", Speaker.eu), ("interlocutor-S1", Speaker.interlocutor)], importada: false
        )
        #expect(chamada.first?.padrao == "Você")
        #expect(Set(chamada.map(\.padrao)).count == 2)
    }

    @Test func aCitacaoTemADonaCerta() {
        let trechos = SementesDeConversas.trechos([
            ("S1", "Sim, concordo com isso."), ("S2", "Sim, concordo com isso."), ("S3", "Então fechado."),
        ], duracao: 30)
        let transcricao = TranscricaoParaLer.montar(trechos, importada: false)
        // Duas pessoas disseram o mesmo: vale a do instante.
        for fala in transcricao.falas.prefix(2) {
            let citacao = Citacao(texto: "Sim, concordo com isso.", speaker: nil, start: fala.inicio)
            #expect(transcricao.voz(de: citacao) == fala.voz)
        }
        // O instante um pouco antes da troca: valem as palavras.
        let terceira = transcricao.falas[2]
        #expect(transcricao.voz(de: Citacao(texto: "Então fechado.", speaker: nil, start: terceira.inicio - 0.5))
            == terceira.voz)
        // Quase juntas, com as mesmas palavras: desempata quem o resumo apontou.
        let primeira = transcricao.falas[0]
        #expect(transcricao.voz(de: Citacao(
            texto: "Sim, concordo com isso.", speaker: "S1", start: transcricao.falas[1].inicio
        )) == primeira.voz)
        // Sem instante, o rótulo do resumo.
        #expect(transcricao.voz(de: Citacao(texto: "x", speaker: "S2", start: nil))?.id == "S2")
    }

    @Test func oNomeDaVozFicaNaChaveDoMac() throws {
        let defaults = AmbienteOmuIOS.deTeste().defaults
        let conversa = ArquivoID()
        let vozes = NomesDasVozes(conversa: conversa, defaults: defaults)
        vozes.renomear("S1", para: "  Marina ")
        let dados = try #require(defaults.data(forKey: "arquivoNomesDeVoz.\(conversa.rawValue.uuidString)"))
        #expect(try JSONDecoder().decode([String: String].self, from: dados) == ["S1": "Marina"])
        #expect(NomesDasVozes.nomes(de: conversa, em: defaults) == ["S1": "Marina"])
        vozes.renomear("S1", para: "")
        #expect(vozes.nomes.isEmpty)
    }

    @Test func oTextoCompartilhadoFalaDeGente() async throws {
        let loja = await LojaDeTeste.aberta()
        let cartao = try #require(loja.biblioteca.cartoes.first { $0.titulo.hasPrefix("Fechamento") })
        let conversa = try #require(try await loja.abrirConversa(cartao.id))
        let pronta = ConversaParaCompartilhar(conversa: conversa, titulo: cartao.titulo, nomes: ["S2": "Marina"])
        let texto = pronta.texto()
        #expect(texto.hasPrefix(cartao.titulo))
        #expect(texto.contains("PRÓXIMOS PASSOS") && texto.contains("Marina (00:11):"))
        for interno in ["S1", "S2", "apple", "whisper", "pcc"] {
            #expect(!texto.contains(interno), "Vazou “\(interno)”")
        }
        let documento = pronta.markdown()
        #expect(documento.contains("## Próximos passos") && documento.contains("Marina"))
        #expect(pronta.nomeDoArquivo == cartao.titulo)

        var barras = conversa
        barras.titulo = "A/B: teste?"
        #expect(ConversaParaCompartilhar(conversa: barras, titulo: "A/B: teste?", nomes: [:]).nomeDoArquivo
            .contains("/") == false)
    }

    @Test func oAudioCompartilhadoAbreETemADuracaoCerta() async throws {
        let loja = await LojaDeTeste.aberta()
        let cartao = try #require(loja.biblioteca.cartoes.first { $0.titulo.hasPrefix("Fechamento") })
        let conversa = try #require(try await loja.abrirConversa(cartao.id))
        let audio = AudioParaCompartilhar(
            conversa: .init(conversa: conversa, titulo: "Teste", nomes: [:]),
            fontes: loja.biblioteca.fontesDeAudio(conversa)
        )
        let url = try await audio.arquivo()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        #expect(url.lastPathComponent == "Teste.m4a")
        let player = ReprodutorDeArquivo(audio: url, trechos: [])
        await player.preparar()
        #expect(abs(player.duracao - conversa.duracao) < 0.5)
    }
}
