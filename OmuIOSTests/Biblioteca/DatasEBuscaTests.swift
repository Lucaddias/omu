import Foundation
import PapagaioCore
import Testing
@testable import OmuIOS

@MainActor
struct DatasEBuscaTests {
    private let calendario = Calendar.current
    private var agora: Date {
        calendario.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 22, minute: 10)) ?? .now
    }

    private func ha(_ dias: Int, hora: Int = 11, minuto: Int = 30) -> Date {
        let dia = calendario.date(byAdding: .day, value: -dias, to: calendario.startOfDay(for: agora)) ?? agora
        return calendario.date(bySettingHour: hora, minute: minuto, second: 0, of: dia) ?? dia
    }

    // MARK: - Datas

    @Test func cadaFaixaDizSoOQueOTituloNaoDisse() {
        let regua = ReguaDeDatas(agora: agora)
        #expect(regua.quando(ha(0), no: .hoje) == "11:30")
        #expect(regua.quando(ha(1), no: .ontem) == "11:30")
        #expect(regua.quando(ha(6), no: .semana) == "qui., 11:30")
        #expect(regua.quando(ha(20), no: .trintaDias) == "3 de dez.")
        #expect(regua.quando(ha(400)) == "18 de nov. de 2025")
        // Na busca não há título de grupo.
        #expect(regua.quando(ha(0)) == "Hoje, 11:30")
        #expect(regua.quandoFalado(ha(6)) == "Quinta-feira, 11:30")
    }

    @Test func osGruposSeguemAEntradaNaBiblioteca() {
        func cartao(_ titulo: String, criado: Date, importado: Date? = nil) -> CartaoDaConversa {
            CartaoDaConversa(Arquivo(
                titulo: titulo, criadoEm: criado, duracao: 10, pastaRelativa: "", espaco: EspacoID(),
                importadoEm: importado
            ))
        }
        let grupos = GrupoDeData.agrupar([
            // Um áudio de março que acabou de chegar fica onde a pessoa olha.
            cartao("importado", criado: ha(290), importado: ha(0)),
            cartao("hoje", criado: ha(0)), cartao("ontem", criado: ha(1)), cartao("semana", criado: ha(5)),
            cartao("dezembro", criado: ha(20)), cartao("outubro", criado: ha(70)), cartao("2025", criado: ha(400)),
        ], regua: ReguaDeDatas(agora: agora))
        #expect(grupos.map(\.titulo) == [
            "Hoje", "Ontem", "Últimos 7 dias", "Últimos 30 dias", "Outubro", "Novembro de 2025",
        ])
        #expect(grupos.first?.cartoes.map(\.titulo) == ["importado", "hoje"])
        let regua = ReguaDeDatas(agora: agora)
        #expect(regua.quando(ha(290), no: .hoje) == "8 de mar.")
    }

    @Test func agruparDeNovoSoQuandoMudaAlgo() {
        let agrupador = AgrupadorDeConversas()
        let cartoes = [CartaoDaConversa(Arquivo(titulo: "a", duracao: 1, pastaRelativa: "", espaco: EspacoID()))]
        let regua = ReguaDeDatas()
        for _ in 0..<5 { _ = agrupador.grupos(de: cartoes, regua: regua) }
        #expect(agrupador.vezes == 1)
        _ = agrupador.grupos(de: [], regua: regua)
        #expect(agrupador.vezes == 2)
    }

    // MARK: - Busca

    @Test func digitarDepressaBuscaUmaVezSo() async {
        let busca = BuscaDaBibliotecaIOS(pausa: .milliseconds(80))
        var buscados: [String] = []
        for texto in ["p", "pr", "pra", "prazo"] {
            busca.texto = texto
            let tarefa = Task { await busca.buscar { buscados.append($0); return [] } }
            try? await Task.sleep(for: .milliseconds(15))
            if texto != "prazo" { tarefa.cancel() }
            await tarefa.value
        }
        #expect(buscados == ["prazo"])
        #expect(busca.resultado?.termo == "prazo")
    }

    @Test func buscaQueFalhaDizEDaParaTentarDeNovo() async {
        let busca = BuscaDaBibliotecaIOS(pausa: .zero)
        busca.texto = "prazo"
        await busca.buscar { _ in throw URLError(.unknown) }
        #expect(busca.falhou)
        await busca.buscar { _ in [] }
        #expect(!busca.falhou && busca.resultado?.achados.isEmpty == true)
        busca.texto = "  "
        await busca.buscar { _ in [] }
        #expect(busca.resultado == nil && !busca.ativa)
    }

    @Test func sugereAsPalavrasQueDizemAlgo() {
        #expect(BuscaDaBibliotecaIOS.sugestoes(para: "orçamento da reforma") == ["orçamento", "reforma"])
        #expect(BuscaDaBibliotecaIOS.sugestoes(para: "abacaxi").isEmpty)
    }

    // MARK: - Pastas

    @Test func renomearEApagarPastaLevaAsConversasJunto() {
        let pastas = PastasIOS(padroes: AmbienteOmuIOS.deTeste().defaults)
        let id = ArquivoID()
        pastas.mover(id, para: "Clientes")
        #expect(pastas.criar("  clientes ") == nil)
        #expect(pastas.nomeIgual(a: "CLIENTES") == "Clientes")
        #expect(pastas.renomear("Clientes", para: "Freelas"))
        #expect(pastas.pasta(de: id) == "Freelas" && pastas.nomes == ["Freelas"])
        #expect(!pastas.renomear("Freelas", para: "   "))
        pastas.apagar("Freelas")
        #expect(pastas.pasta(de: id) == nil && pastas.nomes.isEmpty)
    }

    // MARK: - Avisos

    @Test func erroEsperaAPessoaEONovoAguardaAVez() {
        let avisos = AvisosIOS()
        avisos.erro("Não foi salvo")
        avisos.mostrar("Áudio importado")
        #expect(avisos.atual?.texto == "Não foi salvo")
        avisos.dispensar()
        #expect(avisos.atual?.texto == "Áudio importado")
        // Dois erros: o primeiro pode ter o botão que resolve, e não some.
        var resolveu = false
        avisos.erro("a", acao: .init(titulo: "Tentar de novo") { resolveu = true })
        avisos.erro("b")
        avisos.erro("b")
        #expect(avisos.atual?.texto == "a")
        avisos.executarAcao()
        #expect(resolveu && avisos.atual?.texto == "b")
        avisos.dispensar()
        #expect(avisos.atual == nil)
    }
}
