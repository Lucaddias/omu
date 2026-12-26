import Foundation
import PapagaioCore
import Testing
@testable import Papagaio

@MainActor
struct JanelaTests {
    // MARK: - Larguras

    @Test("A lista cede até a conversa caber, e volta à largura escolhida quando sobra espaço", arguments: [
        (700.0, 280.0), (676, 256), (560, 240), (1_000, 400), (1_376, 400),
    ])
    func larguraDaLista(disponivel: Double, esperada: Double) {
        #expect(Double(MedidasDaJanela.lista(escolhida: 400, em: disponivel)) == esperada)
    }

    @Test("Na menor janela, sem a barra lateral, a lista e a conversa cabem")
    func menorJanela() {
        let lista = MedidasDaJanela.lista(escolhida: 440, em: MedidasDaJanela.largura)
        #expect(MedidasDaJanela.largura - lista >= MedidasDaJanela.conversa)
    }

    @Test("A barra sai ao estreitar e volta ao alargar")
    func barraSaiEVolta() {
        var barra = RecolhimentoDaBarra()
        #expect(barra.mudou(de: 1_200, para: 880, aberta: true) == false)
        #expect(barra.mudou(de: 880, para: 760, aberta: false) == nil)
        #expect(barra.mudou(de: 760, para: 1_000, aberta: false) == true)
    }

    @Test("Janela que já abre estreita começa sem a barra")
    func abreEstreita() {
        var barra = RecolhimentoDaBarra()
        #expect(barra.mudou(de: 0, para: 760, aberta: true) == false)
    }

    @Test("Quem escondeu a barra não a vê voltar, e quem a abriu na janela estreita não a perde ao ajustar")
    func aEscolhaDaPessoaVale() {
        var escondida = RecolhimentoDaBarra()
        #expect(escondida.mudou(de: 1_200, para: 800, aberta: false) == nil)
        #expect(escondida.mudou(de: 800, para: 1_200, aberta: false) == nil)

        var aberta = RecolhimentoDaBarra()
        _ = aberta.mudou(de: 1_200, para: 800, aberta: true)
        aberta.aPessoaAbriu()
        #expect(aberta.mudou(de: 800, para: 780, aberta: true) == nil)
        #expect(aberta.mudou(de: 780, para: 1_000, aberta: true) == nil)
    }

    // MARK: - Seleção

    @Test("Trocar de pasta abre a primeira de lá, ou nenhuma, e mantém a aberta quando ela também está lá")
    func selecaoAoTrocarDeLugar() {
        let navegacao = NavegacaoDoMac()
        let (a, b, c) = (ArquivoID(), ArquivoID(), ArquivoID())
        navegacao.abrir(a)

        navegacao.lugar = .favoritas
        navegacao.acomodarSelecao(em: [b, a])
        #expect(navegacao.aberta == a)

        navegacao.lugar = .pasta("Clientes")
        navegacao.acomodarSelecao(em: [b, c])
        #expect(navegacao.aberta == b)

        navegacao.lugar = .pasta("Vazia")
        navegacao.acomodarSelecao(em: [])
        #expect(navegacao.selecao.isEmpty)
    }

    @Test("Com uma busca aberta ou gravando, trocar de lugar não mexe no que está aberto")
    func selecaoNaoAtrapalhaBuscaNemGravacao() {
        let navegacao = NavegacaoDoMac()
        let aberta = ArquivoID()
        navegacao.abrir(aberta)
        navegacao.busca.texto = "prazo"
        navegacao.acomodarSelecao(em: [ArquivoID()])
        #expect(navegacao.aberta == aberta)

        navegacao.busca.texto = ""
        navegacao.abrirGravacao()
        navegacao.acomodarSelecao(em: [ArquivoID()])
        #expect(navegacao.selecao.isEmpty)
        navegacao.ocultarGravacao()
        #expect(navegacao.aberta == aberta)
    }

    @Test("Trocar de espaço abre a mais nova de lá; conversa apagada em outro aparelho dá lugar à mais nova")
    func selecaoAoTrocarDeEspaco() {
        let navegacao = NavegacaoDoMac()
        let pessoal = EspacoID(), equipe = EspacoID()
        let antiga = conversa(em: 100, pessoal), nova = conversa(em: 200, pessoal), daEquipe = conversa(em: 50, equipe)
        navegacao.reconciliarSelecao(com: [antiga, nova], no: pessoal)
        #expect(navegacao.aberta == nova.id)

        navegacao.abrir(antiga.id)
        navegacao.reconciliarSelecao(com: [antiga, nova], no: pessoal)
        #expect(navegacao.aberta == antiga.id)

        navegacao.reconciliarSelecao(com: [nova], no: pessoal)
        #expect(navegacao.aberta == nova.id)

        navegacao.reconciliarSelecao(com: [daEquipe], no: equipe)
        #expect(navegacao.aberta == daEquipe.id)
        navegacao.reconciliarSelecao(com: [], no: equipe)
        #expect(navegacao.selecao.isEmpty)
    }

    @Test("Apagada durante a gravação, a conversa de antes não volta quando a tela dela fecha")
    func selecaoDuranteAGravacao() {
        let navegacao = NavegacaoDoMac()
        let espaco = EspacoID()
        let sai = conversa(em: 200, espaco), fica = conversa(em: 100, espaco)
        navegacao.reconciliarSelecao(com: [sai, fica], no: espaco)
        navegacao.abrirGravacao()

        navegacao.reconciliarSelecao(com: [fica], no: espaco)
        #expect(navegacao.gravacaoAberta)
        navegacao.ocultarGravacao()
        #expect(navegacao.aberta == fica.id)
    }

    @Test("No mesmo espaço, perder a seleção não tira a pessoa de Favoritas nem da pasta")
    func reconciliarMantemLugarNoMesmoEspaco() {
        let navegacao = NavegacaoDoMac()
        let espaco = EspacoID()
        let a = conversa(em: 100, espaco)
        let b = conversa(em: 200, espaco)

        navegacao.reconciliarSelecao(com: [a, b], no: espaco)
        navegacao.lugar = .favoritas
        navegacao.abrir(a.id)
        navegacao.reconciliarSelecao(com: [b], no: espaco)
        #expect(navegacao.lugar == .favoritas)
        #expect(navegacao.aberta == b.id)

        navegacao.lugar = .pasta("Clientes")
        navegacao.reconciliarSelecao(com: [], no: espaco)
        #expect(navegacao.lugar == .pasta("Clientes"))

        let outro = EspacoID()
        navegacao.reconciliarSelecao(com: [conversa(em: 300, outro)], no: outro)
        #expect(navegacao.lugar == .conversas)
    }

    private func conversa(em segundos: TimeInterval, _ espaco: EspacoID) -> Arquivo {
        Arquivo(titulo: "", criadoEm: Date(timeIntervalSince1970: segundos), pastaRelativa: "", espaco: espaco)
    }

    // MARK: - Alto da lista

    @Test("A reunião diz quando é, inclusive depois da meia-noite")
    func quandoEAReuniao() throws {
        var calendario = Calendar(identifier: .gregorian)
        calendario.timeZone = .current
        let agora = try #require(calendario.date(from: DateComponents(year: 2026, month: 3, day: 10, hour: 22, minute: 30)))
        func quando(_ minutos: Double) -> String {
            ReuniaoPendenteCalendar(
                id: "1", titulo: "", dataHora: agora.addingTimeInterval(minutos * 60), participantes: [String](), descricao: nil, idExterno: "1"
            ).quando(agora: agora, calendario: calendario)
        }
        #expect(quando(30) == "23:00")
        #expect(quando(11 * 60) == "Amanhã, 09:30")
        #expect(quando(-10) == "Agora, desde 22:20")
        #expect(quando(-90) == "21:00")
        #expect(quando(-23 * 60) == "Ontem, 23:30")
    }

    @Test("A faixa dos modelos oferece o que resolve cada falta")
    func avisoDosModelos() {
        let falta = ResultadoPreflight.pesosFaltando([Pesos.whisper])
        let doApp = FaixaDosModelos.Aviso(falta, tamanho: 574_000_000, naPastaDaPessoa: false)
        #expect(doApp.acao == .baixar)
        #expect(doApp.texto.contains("574 MB"))
        #expect(FaixaDosModelos.Aviso(falta, tamanho: 1, naPastaDaPessoa: true).acao == .ajustes)
        let semMemoria = ResultadoPreflight.ramInsuficiente(instalada: 8, minima: 16)
        #expect(FaixaDosModelos.Aviso(semMemoria, tamanho: 1, naPastaDaPessoa: false).acao == .ajustes)
    }

    @Test("O andamento estimado para em 99: quem diz que acabou é o trabalho")
    func andamentoEstimado() {
        let inicio = Date(timeIntervalSince1970: 0)
        let andamento = AndamentoEstimado(inicio: inicio, estimativa: 200)
        #expect(andamento.porcentagem(em: inicio.addingTimeInterval(-5)) == 0)
        #expect(andamento.porcentagem(em: inicio.addingTimeInterval(84)) == 42)
        #expect(andamento.porcentagem(em: inicio.addingTimeInterval(900)) == 99)
        #expect(AndamentoEstimado(inicio: inicio, estimativa: 0).porcentagem(em: .now) == 0)
    }

    @Test("A prévia ao vivo mostra o fim da fala")
    func fimDaPrevia() {
        #expect(PreviaAoVivo.fim(de: "uma frase curta") == "uma frase curta")
        #expect(PreviaAoVivo.fim(de: "um dois três quatro", palavras: 2) == "…três quatro")
    }
}
