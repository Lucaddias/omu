import Foundation
import PapagaioCore
import SwiftUI
import Testing
@testable import OmuIOS

/// Um ano de reuniões: trezentas conversas de 120 falas. Os limites têm folga
/// porque rodam no simulador, em Debug; os números impressos é que contam.
@MainActor
@Suite(.serialized)
struct DesempenhoTests {
    /// Numa máquina dividida, como a do CI, o relógio mede os vizinhos.
    @Test(.disabled(if: ProcessInfo.processInfo.environment["CI"] != nil))
    func bibliotecaGrandeAbreEBuscaRapido() async throws {
        let ambiente = AmbienteOmuIOS.deTeste(semente: .grande)
        await OmuIOSStore(ambiente: ambiente).abrir()

        // O app reaberto: o mesmo banco, sem plantar de novo.
        var outraVez = ambiente
        outraVez.semente = nil
        let loja = OmuIOSStore(ambiente: outraVez)
        let relogio = ContinuousClock()
        let abrir = await relogio.measure { await loja.abrir() }
        #expect(loja.biblioteca.cartoes.count == 300)

        var achados = 0
        let buscar = try await relogio.measure { achados = try await loja.buscar("prazo").count }
        let regua = ReguaDeDatas()
        let agrupar = relogio.measure { _ = GrupoDeData.agrupar(loja.biblioteca.cartoes, regua: regua) }
        let id = try #require(loja.biblioteca.cartoes.first).id
        let modelo = ModeloDoDetalhe(store: loja, conversa: id)
        let conversa = await relogio.measure { await modelo.carregar() }
        print("300 conversas: abrir \(abrir), buscar \(buscar) (\(achados) achados), agrupar \(agrupar), abrir uma \(conversa)")
        #expect(abrir < .seconds(2) && buscar < .seconds(2))
        #expect(agrupar < .milliseconds(30) && conversa < .seconds(1))
    }

    /// Cada passo de uma transcrição não pode refazer a lista.
    @Test func transcreverNaoReagrupaALista() async throws {
        let loja = await LojaDeTeste.aberta()
        try #require(await LojaDeTeste.esperar { !loja.processador.ocupado })
        let agrupador = AgrupadorDeConversas()
        let regua = ReguaDeDatas()
        let lista = ContadorDeMudancas { _ = agrupador.grupos(de: loja.biblioteca.cartoes, regua: regua) }
        let id = try #require(loja.biblioteca.cartoes.first { $0.temTranscricao && !$0.temResumo }).id
        loja.processador.resumir(id)
        try #require(await LojaDeTeste.esperar { !loja.processador.ocupado })
        // Várias etapas, e a lista só muda quando o cartão muda.
        #expect(lista.total == 1)
    }
}
