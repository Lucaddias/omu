import Foundation
import Testing
@testable import PapagaioCore

@Test("Nome de gente passa como o modelo escreveu, sem os espaços das pontas")
func nomeDeGentePassa() {
    #expect(ResponsavelDoPasso.interpretar("  Carla ") == .pessoa("Carla"))
    #expect(ResponsavelDoPasso.interpretar("Dr. Nando") == .pessoa("Dr. Nando"))
}

@Test("Nulo por extenso e vazio não são ninguém")
func nuloNaoEhNinguem() {
    for texto in [nil, "", "   ", "null", "NULL", "nil", "n/a", "None"] {
        #expect(ResponsavelDoPasso.interpretar(texto) == nil, "\(String(describing: texto))")
    }
}

@Test("Rótulo de canal que o modelo copiou da transcrição não vira nome")
func rotuloDeCanalNaoViraNome() {
    for texto in ["interlocutor", "(interlocutor)", "[Interlocutor]", "desconhecido", "(desconhecido)", "unknown", "them"] {
        #expect(ResponsavelDoPasso.interpretar(texto) == nil, "\(texto)")
    }
}

@Test("O canal do microfone vira .eu, com ou sem moldura")
func microfoneViraEu() {
    #expect(ResponsavelDoPasso.interpretar("eu") == .eu)
    #expect(ResponsavelDoPasso.interpretar("(eu)") == .eu)
    #expect(ResponsavelDoPasso.interpretar(" Eu ") == .eu)
    #expect(ResponsavelDoPasso.interpretar("me") == .eu)
}

@Test("Nome que só contém um rótulo continua sendo nome")
func nomeComRotuloDentro() {
    // A chave é o texto inteiro: "Eunice" e "Meire" não são o microfone.
    #expect(ResponsavelDoPasso.interpretar("Eunice") == .pessoa("Eunice"))
    #expect(ResponsavelDoPasso.interpretar("Meire") == .pessoa("Meire"))
}

@Test("O passo expõe o responsável já interpretado")
func passoExpoeInterpretado() {
    #expect(ProximoPasso(descricao: "x", responsavel: "(interlocutor)").responsavelInterpretado == nil)
    #expect(ProximoPasso(descricao: "x", responsavel: "Bruno").responsavelInterpretado == .pessoa("Bruno"))
    #expect(ProximoPasso(descricao: "x").responsavelInterpretado == nil)
}
