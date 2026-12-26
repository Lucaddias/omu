import Foundation
import PapagaioCore
import Testing
@testable import OmuIOS

@MainActor
struct RelogioIOSCicloTests {
    private func criarLoja(
        ambiente: AmbienteOmuIOS? = nil,
        transporte: TransporteDeMentira = TransporteDeMentira(),
        ajustar: (inout AmbienteOmuIOS) -> Void = { _ in }
    ) async -> (OmuIOSStore, TransporteDeMentira) {
        var config = ambiente ?? AmbienteOmuIOS.deTeste(semente: .vazia)
        ajustar(&config)
        let loja = OmuIOSStore(ambiente: config, transporteDoRelogio: transporte)
        await loja.abrir()
        await loja.terminarDeAbrir()
        return (loja, transporte)
    }

    @Test func renomearMandaTituloNovo() async throws {
        let (loja, transporte) = await criarLoja()
        let gravacao = ApoioDoRelogio.gravacao(duracao: 2)
        let id = ArquivoID(rawValue: gravacao.id)
        try ApoioDoRelogio.entregarAudio(em: loja.ambiente.raiz, gravacao: gravacao, duracaoDaVoz: 2)
        await loja.relogio.receber()

        #expect(await LojaDeTeste.esperar(ate: .seconds(15)) {
            guard let ultima = transporte.atualizacoes.last,
                  case .salva(.pronta, .some) = ultima.conteudo else { return false }
            return true
        })

        #expect(await loja.biblioteca.renomear(id, para: "Alinhamento semanal"))
        await loja.relogio.esperarAvisos()

        guard let ultima = transporte.atualizacoes.last,
              case let .salva(.pronta, .some(conversa)) = ultima.conteudo else {
            Issue.record("Não recebeu conversa após renomear")
            return
        }
        #expect(conversa.titulo == "Alinhamento semanal")
    }

    @Test func nadaMudouNadaManda() async throws {
        let (loja, transporte) = await criarLoja {
            MotorDeTranscricao.whisper.guardar(em: $0.defaults)
        }
        let gravacao = ApoioDoRelogio.gravacao(duracao: 2)
        let id = ArquivoID(rawValue: gravacao.id)
        try ApoioDoRelogio.entregarAudio(em: loja.ambiente.raiz, gravacao: gravacao, duracaoDaVoz: 2)
        await loja.relogio.receber()
        await loja.relogio.esperarAvisos()
        let total = transporte.atualizacoes.count

        loja.relogio.mudou(id)
        loja.relogio.conferirTodas()
        await loja.relogio.esperarAvisos()

        #expect(transporte.atualizacoes.count == total)
    }

    @Test func consultaSempreResponde() async throws {
        let (loja, transporte) = await criarLoja {
            MotorDeTranscricao.whisper.guardar(em: $0.defaults)
        }
        let gravacao = ApoioDoRelogio.gravacao(duracao: 2)
        let id = ArquivoID(rawValue: gravacao.id)
        try ApoioDoRelogio.entregarAudio(em: loja.ambiente.raiz, gravacao: gravacao, duracaoDaVoz: 2)
        await loja.relogio.receber()
        await loja.relogio.esperarAvisos()
        let antes = try #require(transporte.atualizacoes.last)
        let total = transporte.atualizacoes.count

        try ApoioDoRelogio.entregarConsulta([gravacao.id], em: loja.ambiente.raiz)
        await loja.relogio.receber()
        await loja.relogio.esperarAvisos()

        #expect(transporte.atualizacoes.count == total + 1)
        let depois = try #require(transporte.atualizacoes.last)
        #expect(depois.revisao > antes.revisao)
        guard case .salva = depois.conteudo else {
            Issue.record("Esperava .salva na consulta, veio \(depois.conteudo)")
            return
        }

        await loja.biblioteca.apagar(id)
        await loja.relogio.esperarAvisos()
        let totalApagada = transporte.atualizacoes.count

        try ApoioDoRelogio.entregarConsulta([gravacao.id], em: loja.ambiente.raiz)
        await loja.relogio.receber()
        await loja.relogio.esperarAvisos()

        #expect(transporte.atualizacoes.count == totalApagada + 1)
        #expect(transporte.atualizacoes.last?.conteudo == .apagada)
    }

    @Test func semRelogioDisponivelGuardaEMandaQuandoAparece() async throws {
        let transporte = TransporteDeMentira(disponivel: false)
        let (loja, _) = await criarLoja(transporte: transporte) {
            MotorDeTranscricao.whisper.guardar(em: $0.defaults)
        }
        loja.relogio.ativar()
        let gravacao = ApoioDoRelogio.gravacao(duracao: 2)
        try ApoioDoRelogio.entregarAudio(em: loja.ambiente.raiz, gravacao: gravacao, duracaoDaVoz: 2)

        await loja.relogio.receber()
        await loja.relogio.esperarAvisos()
        #expect(transporte.atualizacoes.isEmpty)

        transporte.mudarDisponibilidade(true)
        #expect(await LojaDeTeste.esperar(ate: .seconds(5)) { !transporte.atualizacoes.isEmpty })
        guard let ultima = transporte.atualizacoes.last, case .salva = ultima.conteudo else {
            Issue.record("Esperava .salva quando relógio voltou")
            return
        }
        #expect(ultima.id == gravacao.id)
    }

    @Test func bancoEsvaziadoNuncaDizApagada() async throws {
        let (loja1, _) = await criarLoja {
            MotorDeTranscricao.whisper.guardar(em: $0.defaults)
        }
        let gravacao = ApoioDoRelogio.gravacao(duracao: 2)
        let id = ArquivoID(rawValue: gravacao.id)
        try ApoioDoRelogio.entregarAudio(em: loja1.ambiente.raiz, gravacao: gravacao, duracaoDaVoz: 2)
        await loja1.relogio.receber()
        await loja1.relogio.esperarAvisos()

        var segundoAmbiente = loja1.ambiente
        segundoAmbiente.nomeDoBanco = "OmuTeste-\(UUID().uuidString)"
        segundoAmbiente.semente = nil
        let (loja2, transporte2) = await criarLoja(ambiente: segundoAmbiente)

        loja2.relogio.conferirTodas()
        loja2.relogio.mudou(id)
        try ApoioDoRelogio.entregarConsulta([gravacao.id], em: segundoAmbiente.raiz)
        await loja2.relogio.receber()
        await loja2.relogio.esperarAvisos()

        #expect(transporte2.atualizacoes.filter { $0.conteudo == .apagada }.isEmpty)
    }

    @Test func revisoesSempreCrescemTambemEmNovaInstancia() async throws {
        let (loja1, transporte1) = await criarLoja {
            MotorDeTranscricao.whisper.guardar(em: $0.defaults)
        }
        let gravacao = ApoioDoRelogio.gravacao(duracao: 2)
        try ApoioDoRelogio.entregarAudio(em: loja1.ambiente.raiz, gravacao: gravacao, duracaoDaVoz: 2)
        await loja1.relogio.receber()
        await loja1.relogio.esperarAvisos()

        try ApoioDoRelogio.entregarConsulta([gravacao.id], em: loja1.ambiente.raiz)
        await loja1.relogio.receber()
        await loja1.relogio.esperarAvisos()

        let revisoes = transporte1.atualizacoes.map(\.revisao)
        #expect(revisoes.count >= 2)
        for indice in 1..<revisoes.count {
            #expect(revisoes[indice] > revisoes[indice - 1])
        }

        // Força uma revisão no futuro para provar que a próxima instância lê o disco.
        var registro = try ApoioDoRelogio.lerRegistro(em: loja1.ambiente.raiz)
        let revisaoFutura = Int(Date.now.timeIntervalSince1970 * 1_000) + 600_000
        registro.ultimaRevisao = revisaoFutura
        try ApoioDoRelogio.gravarRegistro(registro, em: loja1.ambiente.raiz)

        var mesmoAmbiente = loja1.ambiente
        mesmoAmbiente.semente = nil
        let (loja2, transporte2) = await criarLoja(ambiente: mesmoAmbiente)
        try ApoioDoRelogio.entregarConsulta([gravacao.id], em: mesmoAmbiente.raiz)
        await loja2.relogio.receber()
        await loja2.relogio.esperarAvisos()

        let novaRevisao = try #require(transporte2.atualizacoes.last?.revisao)
        #expect(novaRevisao > revisaoFutura)
    }

    @Test func appQueMorreEntreReceberEImportarRecuperaNaProximaInstancia() async throws {
        let ambiente = AmbienteOmuIOS.deTeste(semente: .vazia)
        MotorDeTranscricao.whisper.guardar(em: ambiente.defaults)
        let gravacao = ApoioDoRelogio.gravacao(duracao: 2)
        try ApoioDoRelogio.entregarAudio(em: ambiente.raiz, gravacao: gravacao, duracaoDaVoz: 2)

        let (loja, transporte) = await criarLoja(ambiente: ambiente)

        #expect(loja.cartao(ArquivoID(rawValue: gravacao.id)) != nil)
        #expect(CaixaDeAudioDoRelogio(raiz: ApoioDoRelogio.caminhoDaCaixa(em: ambiente.raiz)).listar().isEmpty)
        #expect(transporte.atualizacoes.contains { atualizacao in
            if atualizacao.id == gravacao.id, case .salva = atualizacao.conteudo { return true }
            return false
        })
    }

    @Test func comMaisDe40EsqueceAsMaisAntigas() async throws {
        let (loja, transporte) = await criarLoja {
            MotorDeTranscricao.whisper.guardar(em: $0.defaults)
        }
        var ids: [UUID] = []
        let base = Date(timeIntervalSince1970: 1_760_000_000)
        for indice in 0..<42 {
            let gravacao = ApoioDoRelogio.gravacao(
                criadaEm: base.addingTimeInterval(Double(indice) * 10), duracao: 1
            )
            ids.append(gravacao.id)
            try ApoioDoRelogio.entregarAudio(em: loja.ambiente.raiz, gravacao: gravacao, duracaoDaVoz: 1)
            await loja.relogio.receber()
            await loja.relogio.esperarAvisos()
        }

        let registro = try ApoioDoRelogio.lerRegistro(em: loja.ambiente.raiz)
        #expect(registro.conversas.count == 40)
        #expect(registro.conversas[ids[0]] == nil)
        #expect(registro.conversas[ids[1]] == nil)
        #expect(registro.conversas[ids[41]] != nil)

        let antesDaAntiga = transporte.atualizacoes.count
        #expect(await loja.biblioteca.renomear(ArquivoID(rawValue: ids[0]), para: "Antiga"))
        await loja.relogio.esperarAvisos()
        #expect(transporte.atualizacoes.count == antesDaAntiga)

        #expect(await loja.biblioteca.renomear(ArquivoID(rawValue: ids[41]), para: "Nova"))
        await loja.relogio.esperarAvisos()
        #expect(transporte.atualizacoes.count == antesDaAntiga + 1)
        #expect(transporte.atualizacoes.last?.id == ids[41])
    }
}
