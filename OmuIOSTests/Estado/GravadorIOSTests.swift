import Foundation
import PapagaioCore
import Testing
@testable import OmuIOS

@MainActor
struct GravadorIOSTests {
    /// Um gravador ligado a uma sessão simulada que o teste controla.
    @MainActor
    private final class Cenario {
        let ambiente = AmbienteOmuIOS.deTeste()
        var sessoes: [SessaoSimuladaIOS] = []
        var erroAoIniciar: (any Error)?
        var demoraParaAbrir: Duration = .zero
        var rascunhos: [RascunhoDeGravacaoIOS] { RascunhoDeGravacaoIOS.todos(em: ambiente.defaults) }
        private(set) lazy var gravador = GravadorIOS(defaults: ambiente.defaults) { [unowned self] in
            let sessao = SessaoSimuladaIOS(armazenamento: Armazenamento(raiz: self.ambiente.raiz))
            sessao.erroAoIniciar = self.erroAoIniciar
            sessao.demoraParaAbrir = self.demoraParaAbrir
            self.sessoes.append(sessao)
            return sessao
        }
    }

    @Test func gravaPausaRetomaEConclui() async throws {
        let cenario = Cenario()
        let gravador = cenario.gravador
        #expect(await gravador.iniciar())
        #expect(gravador.estado == .gravando)

        try await Task.sleep(for: .milliseconds(700))
        await gravador.pausar()
        #expect(gravador.estado == .pausado)
        let parado = gravador.tempoExato
        try await Task.sleep(for: .milliseconds(200))
        #expect(gravador.tempoExato == parado)

        await gravador.retomar()
        #expect(gravador.estado == .gravando)
        try await Task.sleep(for: .milliseconds(600))
        let concluida = try #require(await gravador.concluir())
        #expect(concluida.duracao >= 1.2)
        #expect(gravador.estado == .parado)
        #expect(!gravador.emCurso)
    }

    @Test func segundoToqueEmGravarNaoAbreOutraSessao() async {
        let cenario = Cenario()
        await cenario.gravador.iniciar()
        #expect(await !cenario.gravador.iniciar())
        #expect(cenario.sessoes.count == 1)
        await cenario.gravador.descartar()
    }

    @Test func permissaoNegadaViraFalhaPropria() async {
        let cenario = Cenario()
        cenario.erroAoIniciar = ErroCaptura.semPermissaoMicrofone
        #expect(await !cenario.gravador.iniciar())
        #expect(cenario.gravador.falha == .semPermissao)
        #expect(cenario.gravador.estado == .parado)
    }

    @Test func discoCheioViraFalhaPropria() async {
        let cenario = Cenario()
        cenario.erroAoIniciar = ErroCaptura.semEspaco
        await cenario.gravador.iniciar()
        #expect(cenario.gravador.falha == .semEspaco)
    }

    @Test func gravacaoCurtaDemaisNaoViraConversa() async throws {
        let cenario = Cenario()
        await cenario.gravador.iniciar()
        try await Task.sleep(for: .milliseconds(150))
        #expect(await cenario.gravador.concluir() == nil)
        #expect(cenario.rascunhos.isEmpty)
    }

    @Test func ligacaoInterrompeEAGravacaoContinuaDepois() async throws {
        let cenario = Cenario()
        await cenario.gravador.iniciar()
        try await Task.sleep(for: .milliseconds(300))
        let sessao = try #require(cenario.sessoes.first)

        sessao.simularInterrupcao(.ligacaoOuOutroApp)
        #expect(cenario.gravador.estado == .interrompido(.ligacaoOuOutroApp))
        #expect(cenario.gravador.emCurso)
        #expect(!cenario.gravador.captando)
        #expect(cenario.gravador.notas.count == 1)
        #expect(cenario.gravador.notas.first?.tipo == .marcador)

        await cenario.gravador.retomar()
        #expect(cenario.gravador.estado == .gravando)
        await cenario.gravador.descartar()
    }

    /// "Gravando" na tela com o microfone fechado perderia o resto da reunião.
    @Test(arguments: [true, false])
    func segundaLigacaoLogoAoVoltarNaoDizQueEstaGravando(pausada: Bool) async throws {
        let cenario = Cenario()
        await cenario.gravador.iniciar()
        let sessao = try #require(cenario.sessoes.first)
        if pausada { await cenario.gravador.pausar() } else { sessao.simularInterrupcao() }
        sessao.interromperAoVoltar = true
        await cenario.gravador.retomar()
        #expect(!sessao.gravandoAgora)
        #expect(cenario.gravador.estado == .interrompido(.ligacaoOuOutroApp))
        await cenario.gravador.retomar()
        #expect(cenario.gravador.estado == .gravando)
        await cenario.gravador.descartar()
    }

    @Test func quandoOSistemaDevolveOMicrofoneVoltaSozinha() async throws {
        let cenario = Cenario()
        await cenario.gravador.iniciar()
        let sessao = try #require(cenario.sessoes.first)
        sessao.simularInterrupcao()
        await sessao.simularFimDaInterrupcao()
        #expect(cenario.gravador.estado == .gravando)
        await cenario.gravador.descartar()
    }

    @Test func concluirDuranteAInterrupcaoEntregaOQueExiste() async throws {
        let cenario = Cenario()
        await cenario.gravador.iniciar()
        try await Task.sleep(for: .milliseconds(1_200))
        try #require(cenario.sessoes.first).simularInterrupcao()
        let concluida = try #require(await cenario.gravador.concluir())
        #expect(concluida.duracao >= 1)
    }

    @Test func notasFicamEmOrdemENaoPassamDoFim() async throws {
        let cenario = Cenario()
        let gravador = cenario.gravador
        await gravador.iniciar()
        gravador.anotar("depois", em: 0.9)
        gravador.anotar("  antes  ", em: 0.2)
        gravador.anotar("   ", em: 0.5)
        gravador.anotar("além do fim", em: 500)
        #expect(gravador.notas.map(\.texto) == ["antes", "depois", "além do fim"])

        try await Task.sleep(for: .milliseconds(1_100))
        let concluida = try #require(await gravador.concluir())
        #expect(concluida.notas.last?.start == concluida.duracao)
        #expect(gravador.notas.isEmpty)
    }

    @Test func marcarMomentoGuardaOInstante() async throws {
        let cenario = Cenario()
        await cenario.gravador.iniciar()
        try await Task.sleep(for: .milliseconds(250))
        let marcador = try #require(cenario.gravador.marcarMomento())
        #expect(marcador.tipo == .marcador)
        #expect(marcador.start >= 0.2)
        await cenario.gravador.descartar()
    }

    @Test func rascunhoGuardaAsNotasAteAConversaSerSalva() async throws {
        let cenario = Cenario()
        await cenario.gravador.iniciar()
        cenario.gravador.anotar("não me perca", em: 0.1)
        #expect(cenario.rascunhos.first?.notas.map(\.texto) == ["não me perca"])

        try await Task.sleep(for: .milliseconds(1_100))
        let concluida = try #require(await cenario.gravador.concluir())
        #expect(cenario.rascunhos.map(\.id) == [concluida.id])
        // Até o banco confirmar, a recuperação não pode mexer nela.
        #expect(cenario.gravador.cuidaDe(concluida.id))
        cenario.gravador.terminouDeSalvar(concluida.id, deuCerto: true)
        #expect(cenario.rascunhos.isEmpty && !cenario.gravador.cuidaDe(concluida.id))
    }

    @Test func gravarDeNovoNaoApagaORastroDaQueFicouPelaMetade() async {
        let cenario = Cenario()
        let antiga = RascunhoDeGravacaoIOS(id: UUID(), criadaEm: .now, notas: [])
        antiga.guardar(em: cenario.ambiente.defaults)
        await cenario.gravador.iniciar()
        #expect(cenario.rascunhos.count == 2)
        await cenario.gravador.descartar()
        #expect(cenario.rascunhos == [antiga])
    }

    @Test func desistirEnquantoOMicrofoneAbreNaoGravaDepois() async throws {
        let cenario = Cenario()
        cenario.demoraParaAbrir = .milliseconds(300)
        let primeira = Task { await cenario.gravador.iniciar() }
        try #require(await LojaDeTeste.esperar { !cenario.sessoes.isEmpty })
        #expect(cenario.gravador.estado == .iniciando)
        await cenario.gravador.descartar()
        #expect(cenario.gravador.estado == .parado)

        // E dá para gravar logo em seguida, sem as duas sessões se cruzarem.
        #expect(await cenario.gravador.iniciar())
        #expect(await !primeira.value)
        #expect(cenario.sessoes.count == 2)
        // A primeira não chegou a gravar um instante sequer.
        #expect(cenario.sessoes[0].tempoDecorrido == 0)
        #expect(cenario.gravador.falha == nil)
        #expect(cenario.gravador.idEmCurso == cenario.sessoes[1].id)
        await cenario.gravador.descartar()
    }

    @Test func oRelogioMudaUmaVezPorSegundo() async throws {
        let cenario = Cenario()
        await cenario.gravador.iniciar()
        let relogio = ContadorDeMudancas { _ = cenario.gravador.segundos }
        let orbe = ContadorDeMudancas { _ = cenario.gravador.medidor.nivel }
        try await Task.sleep(for: .milliseconds(2_300))
        #expect((1...3).contains(relogio.total))
        #expect(orbe.total > 10)
        await cenario.gravador.descartar()
    }

    @Test func descartarApagaTudo() async throws {
        let cenario = Cenario()
        await cenario.gravador.iniciar()
        await cenario.gravador.descartar()
        #expect(try #require(cenario.sessoes.first).descartada)
        #expect(cenario.gravador.estado == .parado)
        #expect(cenario.rascunhos.isEmpty)
    }
}
