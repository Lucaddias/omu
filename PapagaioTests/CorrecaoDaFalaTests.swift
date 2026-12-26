import Foundation
import PapagaioCore
import Testing
@testable import Papagaio

struct CorrecaoDaFalaTests {
    @Test("A correção muda só as palavras da fala e conserva o tempo e a voz das que ficaram")
    func trocaInsereRemoveEPontua() throws {
        let antes = [
            Palavra(start: 1, end: 2, texto: "Antes", falanteAcustico: "S2"),
            Palavra(start: 3, end: 4, texto: "Eu", falanteAcustico: "S1"),
            Palavra(start: 5, end: 6, texto: "fechei", falanteAcustico: "S1"),
            Palavra(start: 7, end: 8, texto: "hoje", falanteAcustico: "S1"),
            Palavra(start: 9, end: 10, texto: "a", falanteAcustico: "S1"),
            Palavra(start: 11, end: 12, texto: "porta", falanteAcustico: "S1"),
            Palavra(start: 13, end: 14, texto: "Depois", falanteAcustico: "S2"),
        ]
        let trecho = Trecho(
            start: 1, end: 14, texto: antes.map(\.texto).joined(separator: " "), speaker: Speaker.eu, palavras: antes
        )
        let fala = try #require(TranscricaoParaLer.montar([trecho], importada: false).falas.first { $0.voz?.id == "S1" })
        let corrigidos = try #require(CorrecaoDaFala.aplicar("Eu abri logo a porta!", a: fala, em: [trecho]))
        let corrigido = try #require(corrigidos.first)
        let palavras = corrigido.palavras
        #expect(corrigido.id == trecho.id)
        #expect(corrigido.speaker == Speaker.eu)
        #expect(palavras.map(\.texto) == ["Antes", "Eu", "abri", "logo", "a", "porta!", "Depois"])
        #expect(palavras.map(\.falanteAcustico) == ["S2", "S1", "S1", "S1", "S1", "S1", "S2"])
        #expect(palavras.first == antes.first)
        #expect(palavras.last == antes.last)
        #expect(palavras.contains(antes[1]))
        #expect(palavras.contains(antes[4]))
        let dentro = Array(palavras.dropFirst().dropLast())
        #expect(dentro.map(\.start) == dentro.map(\.start).sorted())
        #expect(dentro.allSatisfy { fala.inicio <= $0.start && $0.start <= $0.end && $0.end <= fala.fim })
    }

    @Test("Texto vazio e espaços sozinhos não apagam a fala")
    func rejeitaTextoVazio() throws {
        let trecho = Trecho(start: 1, end: 3, texto: "Uma fala")
        let fala = try #require(TranscricaoParaLer.montar([trecho], importada: true).falas.first)
        #expect(CorrecaoDaFala.aplicar(" \n\t", a: fala, em: [trecho]) == nil)
        #expect(CorrecaoDaFala.aplicar("Uma   fala", a: fala, em: [trecho]) == nil)
    }

    @Test("Uma palavra inserida fica em ordem mesmo quando os tempos do motor se sobrepõem")
    func corrigeTemposSobrepostos() throws {
        let trecho = Trecho(start: 2, end: 5, texto: "abri porta", palavras: [
            Palavra(start: 2, end: 4, texto: "abri", falanteAcustico: "S1"),
            Palavra(start: 3, end: 5, texto: "porta", falanteAcustico: "S1"),
        ])
        let fala = try #require(TranscricaoParaLer.montar([trecho], importada: true).falas.first)
        let corrigidos = try #require(CorrecaoDaFala.aplicar("abri a porta", a: fala, em: [trecho]))
        let tempos = corrigidos.flatMap(\.palavras).map(\.start)
        #expect(tempos.count == 3)
        #expect(tempos == tempos.sorted())
        #expect(tempos.allSatisfy { (fala.inicio...fala.fim).contains($0) })
    }
}
