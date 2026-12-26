import Foundation
import PapagaioCore
import Testing
@testable import Papagaio

// Regras do gravador que não dependem de microfone: o que é aceito em cada estado e o que nunca pode
// derrubar uma gravação em curso. O estado inicial é injetado; nenhuma sessão de áudio real é aberta.

@MainActor
private func gravadorDeTeste(_ estado: GravadorViewModel.Estado) throws -> (GravadorViewModel, URL) {
    let raiz = URL.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: raiz, withIntermediateDirectories: true)
    return (GravadorViewModel(armazenamento: Armazenamento(raiz: raiz), estadoInicial: estado), raiz)
}

@MainActor
@Test("Notas e marcadores são aceitos com a gravação pausada")
func notasDuranteAPausa() throws {
    let (gravador, raiz) = try gravadorDeTeste(.pausado)
    defer { try? FileManager.default.removeItem(at: raiz) }

    gravador.rascunhoDaNota = "  decidir o fornecedor  "
    gravador.adicionarNota()
    gravador.inserirMarcador()

    #expect(gravador.notasDaGravacao.map(\.texto) == ["decidir o fornecedor", ""])
    #expect(gravador.notasDaGravacao.map(\.tipo) == [.nota, .marcador])
    #expect(gravador.rascunhoDaNota.isEmpty)
}

@MainActor
@Test("Fora de uma gravação, nota e marcador continuam sem efeito")
func notasForaDaGravacao() throws {
    let (gravador, raiz) = try gravadorDeTeste(.ocioso)
    defer { try? FileManager.default.removeItem(at: raiz) }

    gravador.rascunhoDaNota = "solta"
    gravador.adicionarNota()
    gravador.inserirMarcador()

    #expect(gravador.notasDaGravacao.isEmpty)
    #expect(gravador.rascunhoDaNota == "solta")
}

@MainActor
@Test("Importar durante a gravação é recusado sem mexer no estado dela", arguments: [
    GravadorViewModel.Estado.gravando, .pausado,
])
func importacaoNaoDerrubaGravacao(estado: GravadorViewModel.Estado) async throws {
    let (gravador, raiz) = try gravadorDeTeste(estado)
    defer { try? FileManager.default.removeItem(at: raiz) }

    var produzidos = 0
    gravador.aoProduzirAudio = { _, _, _, _, _, _ in produzidos += 1 }

    await gravador.importar(raiz.appendingPathComponent("qualquer.m4a"))

    #expect(gravador.estado == estado)
    #expect(gravador.gravando)
    #expect(!gravador.importando)
    #expect(produzidos == 0)
    #expect(gravador.avisos.count == 1)
    let gravacoes = raiz.appendingPathComponent(Armazenamento.pastaGravacoes)
    #expect(!FileManager.default.fileExists(atPath: gravacoes.path))
}

@MainActor
@Test("Importação que falha fora de uma gravação vira estado de falha legível")
func importacaoQueFalha() async throws {
    let (gravador, raiz) = try gravadorDeTeste(.ocioso)
    defer { try? FileManager.default.removeItem(at: raiz) }

    await gravador.importar(raiz.appendingPathComponent("inexistente.m4a"))

    guard case let .falhou(mensagem) = gravador.estado else {
        Issue.record("esperava falha, veio \(gravador.estado)")
        return
    }
    #expect(!mensagem.isEmpty)
    #expect(!gravador.importando)
}

@MainActor
@Test("Cancelar com confirmação só descarta quando a pessoa confirma")
func cancelamentoPedeConfirmacao() async throws {
    let (gravador, raiz) = try gravadorDeTeste(.gravando)
    defer { try? FileManager.default.removeItem(at: raiz) }

    var cancelamentos = 0
    var perguntas = 0
    gravador.aoCancelarGravacao = { cancelamentos += 1 }
    gravador.rascunhoDaNota = "nota em andamento"

    gravador.confirmarCancelamento = { perguntas += 1; return false }
    await gravador.cancelarComConfirmacao()
    #expect(perguntas == 1)
    #expect(cancelamentos == 0)
    #expect(gravador.estado == .gravando)
    #expect(gravador.rascunhoDaNota == "nota em andamento")

    gravador.confirmarCancelamento = { perguntas += 1; return true }
    await gravador.cancelarComConfirmacao()
    #expect(perguntas == 2)
    #expect(cancelamentos == 1)
    #expect(gravador.estado == .ocioso)
    #expect(gravador.rascunhoDaNota.isEmpty)
}

@MainActor
@Test("Sem gravação em curso, cancelar com confirmação nem pergunta")
func cancelamentoSemGravacao() async throws {
    let (gravador, raiz) = try gravadorDeTeste(.ocioso)
    defer { try? FileManager.default.removeItem(at: raiz) }

    var perguntas = 0
    gravador.confirmarCancelamento = { perguntas += 1; return true }
    await gravador.cancelarComConfirmacao()
    #expect(perguntas == 0)
}

@MainActor
@Test("Gravando, as telas só se redesenham quando o segundo muda, e a nota continua presa ao instante exato")
func relogioNaoRedesenhaATela() async throws {
    let (gravador, raiz) = try gravadorDeTeste(.ocioso)
    defer { try? FileManager.default.removeItem(at: raiz) }
    gravador.criarSessao = { SessaoSimulada(armazenamento: $0) }
    await gravador.alternarGravacao()

    let contador = Contador()
    contador.observar { _ = gravador.segundos }
    let limite = Date(timeIntervalSinceNow: 15)
    while gravador.segundos < 2, Date() < limite { try await Task.sleep(for: .milliseconds(20)) }
    gravador.inserirMarcador()

    // Dois segundos são quarenta leituras do relógio.
    #expect((1...max(1, gravador.segundos)).contains(contador.vezes))
    #expect(gravador.notasDaGravacao.first?.start == gravador.tempoDeGravacao)
    #expect(gravador.tempoDeGravacao >= 2)
    await gravador.cancelar()
}

/// Quantas vezes uma leitura faria a tela se redesenhar.
@MainActor
private final class Contador {
    private(set) var vezes = 0

    func observar(_ leitura: @escaping @MainActor () -> Void) {
        withObservationTracking(leitura) { [weak self] in
            Task { @MainActor in
                self?.vezes += 1
                self?.observar(leitura)
            }
        }
    }
}

@MainActor
private final class SessaoLenta: SessaoDeGravacaoDoMac {
    let id = UUID()
    let tempoDecorrido: TimeInterval = 2
    let interrompida = false
    let nivelNoMicrofone: Float = 0
    let nivelNoSistema: Float = 0
    var idiomaDaPrevia = Locale.current
    var aoTranscreverAoVivo: (@MainActor @Sendable (String) -> Void)?
    private var inicioContinuacao: CheckedContinuation<Void, Never>?

    func iniciar() async throws {
        await withCheckedContinuation { inicioContinuacao = $0 }
    }

    func liberarInicio() {
        inicioContinuacao?.resume()
        inicioContinuacao = nil
    }

    func pausar() async {}
    func continuar() async {}
    func descartar() async {}
    func parar() async -> SessaoGravacao.Resultado {
        SessaoGravacao.Resultado(
            id: id, pastaRelativa: Armazenamento.caminhoRelativo(id: id), duracao: 2,
            capturouAudioDoSistema: false, bytesMixagem: 0, avisos: []
        )
    }
}

@MainActor
@Test("Duplo iniciar concorrente cria apenas uma sessão")
func duploIniciarCriaUmaSessao() async throws {
    let (gravador, raiz) = try gravadorDeTeste(.ocioso)
    defer { try? FileManager.default.removeItem(at: raiz) }
    var criadas: [SessaoLenta] = []
    gravador.criarSessao = { _ in
        let nova = SessaoLenta()
        criadas.append(nova)
        return nova
    }

    let primeira = Task { await gravador.alternarGravacao() }
    let segunda = Task { await gravador.alternarGravacao() }
    while criadas.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
    #expect(gravador.iniciando)
    criadas[0].liberarInicio()
    await primeira.value
    await segunda.value

    #expect(criadas.count == 1)
    #expect(gravador.gravando)
    #expect(!gravador.iniciando)
    await gravador.cancelar()
}

@MainActor
@Test("Estado fica processando até o fim da entrega e EncerramentoDoApp aguarda")
func estadoProcessandoDuranteEntrega() async throws {
    let (gravador, raiz) = try gravadorDeTeste(.ocioso)
    defer { try? FileManager.default.removeItem(at: raiz) }
    gravador.criarSessao = { SessaoSimulada(armazenamento: $0) }
    EncerramentoDoApp.registrar(gravador)

    var entrouNaEntrega = false
    var concluiuEntrega = false
    var continuacao: CheckedContinuation<Void, Never>?
    gravador.aoProduzirAudio = { _, _, _, _, _, _ in
        entrouNaEntrega = true
        await withCheckedContinuation { continuacao = $0 }
        concluiuEntrega = true
    }

    await gravador.alternarGravacao()
    let parada = Task { await gravador.parar() }
    while !entrouNaEntrega { try await Task.sleep(for: .milliseconds(10)) }

    #expect(gravador.estado == .processando)
    #expect(gravador.finalizando)
    #expect(EncerramentoDoApp.haGravacaoEmCurso)

    let encerramento = Task { await EncerramentoDoApp.finalizarGravacao() }
    try await Task.sleep(for: .milliseconds(30))
    #expect(!concluiuEntrega)
    continuacao?.resume()
    await encerramento.value
    await parada.value

    #expect(concluiuEntrega)
    #expect(gravador.estado == .ocioso)
    #expect(!gravador.finalizando)
    #expect(!EncerramentoDoApp.haGravacaoEmCurso)
}

@MainActor
@Test("DitadoDeNota bloqueia segundo iniciar concorrente")
func ditadoDuploIniciar() async {
    let ditado = DitadoDeNota()
    var pedidos = 0
    var continuacao: CheckedContinuation<Bool, Never>?
    ditado.pedirMicrofone = {
        pedidos += 1
        return await withCheckedContinuation { continuacao = $0 }
    }
    ditado.pedirFala = { false }

    let primeira = Task { await ditado.iniciar() }
    while pedidos == 0 { try? await Task.sleep(for: .milliseconds(5)) }
    #expect(ditado.iniciando)
    #expect(ditado.ocupado)
    let segunda = Task { await ditado.iniciar() }
    try? await Task.sleep(for: .milliseconds(15))
    #expect(pedidos == 1)

    continuacao?.resume(returning: false)
    await primeira.value
    await segunda.value
    #expect(!ditado.iniciando)
    #expect(!ditado.ocupado)
}
