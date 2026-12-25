import Foundation
import PapagaioCore
import Testing
@testable import OmuIOS

/// O dono de um próximo passo nunca é um rótulo de canal na tela do iPhone.
@MainActor
struct ResponsavelIOSTests {
    private func passo(_ responsavel: String?) -> ProximoPasso {
        ProximoPasso(descricao: "Mandar o orçamento", responsavel: responsavel)
    }

    /// Aula gravada no iPhone: uma voz só, e ela não é "Você".
    private var aula: [VozDaConversa] { VozDaConversa.identificar([("S1", Speaker.eu)], importada: false) }
    /// Chamada gravada no Mac: o microfone tem uma voz, a de quem gravou.
    private var chamada: [VozDaConversa] {
        VozDaConversa.identificar(
            [("eu-S1", Speaker.eu), ("interlocutor-S1", Speaker.interlocutor)], importada: false
        )
    }

    @Test func nomeDeGentePassa() {
        #expect(ResponsavelIOS.nome(passo(" Marina "), vozes: aula, nomes: [:]) == "Marina")
    }

    @Test func rotuloDeCanalSome() {
        for rotulo in ["interlocutor", "(interlocutor)", "desconhecido", "null", "", "  "] {
            #expect(ResponsavelIOS.nome(passo(rotulo), vozes: chamada, nomes: [:]) == nil, "\(rotulo)")
        }
        #expect(ResponsavelIOS.nome(passo(nil), vozes: chamada, nomes: [:]) == nil)
    }

    @Test func euNumaAulaNaoApontaNinguem() {
        // O microfone do iPhone ouve a sala toda: "eu" ali pode ser o professor.
        #expect(ResponsavelIOS.nome(passo("eu"), vozes: aula, nomes: [:]) == nil)
        #expect(ResponsavelIOS.nome(passo("(eu)"), vozes: [], nomes: [:]) == nil)
    }

    @Test func euNumaChamadaEhQuemGravou() {
        #expect(chamada.filter(\.ehDeQuemGravou).count == 1)
        #expect(ResponsavelIOS.nome(passo("eu"), vozes: chamada, nomes: [:]) == "Você")
        // Se a pessoa deu nome à própria voz, vale o nome.
        #expect(ResponsavelIOS.nome(passo("(eu)"), vozes: chamada, nomes: ["eu-S1": "Luca"]) == "Luca")
    }

    @Test func euNumaChamadaSemVozesSeparadas() {
        let trechos = [
            Trecho(start: 0, end: 2, texto: "Eu mando o orçamento.", speaker: Speaker.eu),
            Trecho(start: 2, end: 4, texto: "Combinado.", speaker: Speaker.interlocutor),
        ]
        let vozes = TranscricaoIOS.montar(trechos, importada: false).vozes
        #expect(ResponsavelIOS.nome(passo("eu"), vozes: vozes, nomes: [:]) == "Você")
    }

    @Test func soGenteViraSugestaoDeNome() {
        let passos = [passo("Bruno"), passo("eu"), passo("(interlocutor)"), passo(nil)]
        #expect(passos.compactMap(ResponsavelIOS.pessoa) == ["Bruno"])
    }
}
