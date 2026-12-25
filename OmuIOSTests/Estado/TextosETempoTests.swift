import Foundation
import PapagaioCore
import Testing
@testable import OmuIOS

@MainActor
struct TextosETempoTests {
    @Test(arguments: [
        (0.0, "0 s"), (48, "48 s"), (60, "1 min"), (96, "1 min 36 s"), (600, "10 min"), (754, "12 min"),
        (3_600, "1 h"), (5_412, "1 h 30 min"), (.nan, "0 s"), (.infinity, "0 s"), (-5, "0 s"),
    ])
    func duracaoParaLer(_ segundos: Double, _ esperado: String) {
        #expect(FormatadorDeTempoIOS.duracao(segundos) == esperado)
    }

    @Test func relogio() {
        #expect(FormatadorDeTempoIOS.relogio(65) == "01:05")
        #expect(FormatadorDeTempoIOS.relogio(3_661) == "1:01:01")
    }

    @Test func tempoFalado() {
        #expect(FormatadorDeTempoIOS.falado(65) == "1 minuto e 5 segundos")
        #expect(FormatadorDeTempoIOS.falado(3_725) == "1 hora, 2 minutos e 5 segundos")
        #expect(FormatadorDeTempoIOS.falado(0) == "0 segundos")
    }

    @Test func diaRelativo() throws {
        let calendario = Calendar.current
        let agora = try #require(calendario.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 22)))
        let ontem = agora.addingTimeInterval(-86_400)
        let antigo = try #require(calendario.date(from: DateComponents(year: 2025, month: 3, day: 3, hour: 14, minute: 20)))
        #expect(FormatadorDeTempoIOS.dia(agora, agora: agora) == "Hoje")
        #expect(FormatadorDeTempoIOS.dia(ontem, agora: agora) == "Ontem")
        #expect(FormatadorDeTempoIOS.dataComHora(antigo, agora: agora) == "3 de março de 2025, 14:20")
    }

    @Test func todaFalhaTemSaidaOuExplicacao() {
        let falhas: [FalhaDeProcessamentoIOS] = [
            .semPermissaoDeFala, .idiomaIndisponivel, .faltaModelo, .audioAusente, .resumo("x"), .outra("y"),
        ]
        for falha in falhas {
            let situacao = SituacaoDaConversa.falhou(falha)
            #expect(situacao.pedeAtencao)
            #expect(situacao.detalhe?.isEmpty == false)
            if falha != .audioAusente { #expect(situacao.acao != nil) }
        }
    }

    @Test func tocarNaAbaAbertaVoltaParaARaizEDepoisParaOTopo() {
        let navegador = NavegadorIOS()
        navegador.abrirConversa(ArquivoID())
        #expect(navegador.caminhoDasConversas.count == 1)
        navegador.escolher(.pastas)
        #expect(navegador.caminhoDasConversas.count == 1)
        navegador.escolher(.conversas)
        #expect(navegador.caminhoDasConversas.count == 1)
        navegador.escolher(.conversas)
        #expect(navegador.caminhoDasConversas.isEmpty)
        #expect(navegador.pedidosDeTopo == 0)
        navegador.escolher(.conversas)
        #expect(navegador.pedidosDeTopo == 1)
    }
}
