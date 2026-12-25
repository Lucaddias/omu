import PapagaioCore
import SwiftUI
import Testing
@testable import OmuIOS

@MainActor
struct GravacaoDeVozTests {
    @Test func notaMantemOInstanteDoPrimeiroCaractere() {
        var nota = RascunhoDaNotaIOS()
        nota.digitar("P", em: 2.5)
        nota.digitar("", em: 4)
        nota.digitar("  Próximo passo ", em: 6)
        #expect(nota.inicio == 2.5)
        #expect(nota.textoLimpo == "Próximo passo")
    }

    @Test func notaVaziaNaoCapturaInstante() {
        var nota = RascunhoDaNotaIOS()
        nota.digitar("", em: 5)
        #expect(nota.inicio == nil)
        #expect(nota.textoLimpo == "")
    }

    @Test func orbeEmSilencioTemOContornoDaBola() {
        let area = CGRect(x: 0, y: 0, width: 200, height: 200)
        let silencio = ContornoDaVoz(dilatacao: 0, fluxo: 0, refluxo: 0)
        let voz = ContornoDaVoz(dilatacao: 0.04, fluxo: 0.09, refluxo: 0.055)
        #expect(silencio.path(in: area) == Circle().path(in: area))
        #expect(voz.path(in: area) != silencio.path(in: area))
        let limite = area.insetBy(dx: -20, dy: -20)
        #expect(limite.contains(voz.path(in: area).boundingRect))
    }

    @Test func medidorMudaSemInvalidarRelogioOuControles() async throws {
        let loja = await LojaDeTeste.aberta(semente: .vazia)
        let gravador = loja.gravador
        try #require(await gravador.iniciar())
        defer { Task { await gravador.descartar() } }

        let orbe = ContadorDeMudancas { _ = gravador.medidor.nivel }
        let controles = ContadorDeMudancas {
            _ = gravador.estado
            _ = gravador.segundos
            _ = gravador.notas
        }
        try await Task.sleep(for: .seconds(2))
        #expect(orbe.total >= 10)
        #expect(controles.total <= 3)
        print("Gravação em 2 s: orbe \(orbe.total), relógio e controles \(controles.total)")

        await gravador.pausar()
        try await Task.sleep(for: .milliseconds(100))
        let antes = orbe.total
        try await Task.sleep(for: .seconds(1))
        #expect(orbe.total == antes)
        print("Pausado por 1 s: \(orbe.total - antes) atualizações do orbe")
    }
}
