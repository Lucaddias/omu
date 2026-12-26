import AppKit
import PapagaioCore
import SwiftUI
import Testing
@testable import Papagaio

/// A transcrição de verdade, numa janela fora da tela, recebendo o mouse como o sistema o entrega.
@MainActor
@Suite(.serialized)
struct TranscricaoComPonteiroTests {
    // O servidor do CI não tem uma sessão com tela que entregue cliques à janela.
    @Test(
        "Clicar numa palavra leva o áudio até ela, e arrastar para selecionar não o tira do lugar",
        .disabled(if: ProcessInfo.processInfo.environment["CI"] != nil)
    )
    func cliqueESelecao() async throws {
        let raiz = URL.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: raiz) }
        let armazenamento = Armazenamento(raiz: raiz)
        let biblioteca = Biblioteca(
            armazenamento: armazenamento,
            repositorio: SwiftDataRepository(modelContainer: try SwiftDataRepository.containerLocal(nome: UUID().uuidString, emMemoria: true)),
            espaco: EspacoID()
        )
        biblioteca.processamentoAutomatico = false
        let gravacao = UUID()
        try SementesDeConversas.gravarVozSintetica(
            em: armazenamento.criarArquivoDeAudio(id: gravacao, nome: Armazenamento.Nome.microfone), duracao: 24
        )
        let registrada = try #require(await biblioteca.registrar(
            titulo: "Entrevista", pastaRelativa: Armazenamento.caminhoRelativo(id: gravacao), duracao: 24
        ))
        let palavras = "aqui cada palavra tem o seu tempo".split(separator: " ").enumerated().map { indice, texto in
            Palavra(start: Double(indice) * 3, end: Double(indice) * 3 + 2, texto: String(texto))
        }
        await biblioteca.atualizarTrechos(
            [Trecho(start: 0, end: 23, texto: palavras.map(\.texto).joined(separator: " "), palavras: palavras)], de: registrada
        )
        let loja = LojaDoMac(biblioteca: biblioteca, gravador: GravadorViewModel(armazenamento: armazenamento), avisos: Avisos())
        let modelo = ModeloDoDetalhe(loja: loja, conversa: registrada.id, foco: FocoNaConversa(secao: .transcricao))
        await modelo.carregar()
        let limite = Date(timeIntervalSinceNow: 5)
        while modelo.escuta.audio != .pronto, Date() < limite { try await Task.sleep(for: .milliseconds(30)) }
        #expect(modelo.escuta.audio == .pronto)

        let mouse = await Mouse(ScrollView { LazyVStack(alignment: .leading, spacing: 0) { SecaoDaTranscricao(modelo: modelo) } })
        defer { mouse.fechar() }
        // Desce até achar a linha do texto: o alto da seção muda com a letra que a pessoa usa.
        var linha: CGFloat?
        // Numa máquina ocupada, a janela pode ainda não estar desenhada na primeira descida.
        for _ in 0..<4 where linha == nil {
            for y in stride(from: CGFloat(20), to: 140, by: 5) {
                await mouse.clicar(CGPoint(x: 210, y: y))
                if modelo.escuta.tempo > 0 { linha = y; break }
            }
        }
        let y = try #require(linha, "nenhum clique caiu no texto")
        let inicios = palavras.map(\.start)
        var tempos: [TimeInterval] = []
        for x in [CGFloat(30), 100, 160, 220, 262] {
            await mouse.clicar(CGPoint(x: x, y: y))
            tempos.append(modelo.escuta.tempo)
        }
        #expect(tempos == tempos.sorted())
        #expect(Set(tempos).count >= 4)
        #expect(tempos.allSatisfy { tempo in inicios.contains { abs($0 - tempo) < 0.05 } })

        let antes = modelo.escuta.tempo
        let faixa = CGRect(x: 60, y: y - 4, width: 80, height: 8)
        let semSelecao = mouse.luz(em: faixa)
        await mouse.arrastar(de: CGPoint(x: 40, y: y), ate: CGPoint(x: 180, y: y))
        #expect(abs(mouse.luz(em: faixa) - semSelecao) > 0.05)
        #expect(modelo.escuta.tempo == antes)
    }
}

/// Um painel que aceita ser o principal sem trazer o app para a frente.
@MainActor
private final class Mouse {
    private final class Painel: NSPanel { override var canBecomeKey: Bool { true } }
    private let painel: Painel

    init(_ view: some View) async {
        painel = Painel(
            contentRect: CGRect(x: -4_000, y: -4_000, width: 520, height: 300),
            styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false
        )
        painel.isReleasedWhenClosed = false
        painel.contentView = NSHostingView(rootView: view.frame(width: 520, height: 300))
        painel.orderFrontRegardless()
        painel.makeKey()
        await esperar(0.5)
    }

    func fechar() { painel.close() }

    /// O brilho médio de um pedaço da janela. O sistema não diz o que está selecionado; a cor da seleção, sim.
    func luz(em area: CGRect) -> CGFloat {
        guard let view = painel.contentView, let foto = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return 0 }
        view.cacheDisplay(in: view.bounds, to: foto)
        let escala = CGFloat(foto.pixelsWide) / view.bounds.width
        var soma: CGFloat = 0, pontos: CGFloat = 0
        for x in stride(from: area.minX, to: area.maxX, by: 2) {
            for y in stride(from: area.minY, to: area.maxY, by: 2) {
                guard let cor = foto.colorAt(x: Int(x * escala), y: Int(y * escala))?.usingColorSpace(.sRGB) else { continue }
                soma += cor.alphaComponent * (cor.redComponent + cor.greenComponent + cor.blueComponent) / 3 + (1 - cor.alphaComponent)
                pontos += 1
            }
        }
        return pontos == 0 ? 0 : soma / pontos
    }

    func clicar(_ ponto: CGPoint) async {
        enviar(.leftMouseDown, ponto)
        enviar(.leftMouseUp, ponto)
        await esperar(0.15)
    }

    func arrastar(de inicio: CGPoint, ate fim: CGPoint) async {
        enviar(.leftMouseDown, inicio)
        for x in stride(from: inicio.x, through: fim.x, by: 12) { enviar(.leftMouseDragged, CGPoint(x: x, y: fim.y)) }
        enviar(.leftMouseUp, fim)
        await esperar(0.3)
    }

    /// Conta do alto, como o SwiftUI. Longe um do outro no tempo, dois cliques não viram um duplo.
    private func enviar(_ tipo: NSEvent.EventType, _ ponto: CGPoint) {
        guard let evento = NSEvent.mouseEvent(
            with: tipo, location: CGPoint(x: ponto.x, y: 300 - ponto.y), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: painel.windowNumber, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1
        ) else { return }
        NSApp.postEvent(evento, atStart: false)
    }

    /// Quem entrega os eventos é o próprio app: segurar a thread principal pararia também o player.
    private func esperar(_ segundos: TimeInterval) async { try? await Task.sleep(for: .seconds(segundos)) }
}
