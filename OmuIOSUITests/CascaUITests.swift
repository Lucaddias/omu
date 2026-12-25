import XCTest

/// O que não pode quebrar na casca: a abertura entrega o app, o fim da lista
/// é alcançável e gravar funciona de qualquer aba.
final class CascaUITests: XCTestCase {
    @MainActor
    private func abrir(_ argumentos: String...) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-OmuTeste", "-OmuSemente", "padrao", "-OmuGravadorSimulado"] + argumentos
        app.launch()
        return app
    }

    @MainActor
    func testAberturaEntregaABiblioteca() {
        let app = abrir()
        XCTAssertTrue(app.buttons["Gravar conversa"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.staticTexts["Reunião com a Padaria Aurora"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testFalhaAoAbrirExplicaEOfereceSaida() {
        let app = abrir("-OmuFalhaAoAbrir")
        XCTAssertTrue(app.staticTexts["Não foi possível abrir suas conversas"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Tentar de novo"].isHittable)
    }

    /// Tocou na bola antes de o banco abrir, e o banco não abriu: a gravação
    /// tem tela desde o primeiro instante e um caminho de volta.
    @MainActor
    func testGravarDuranteAAberturaTemTelaMesmoSeOBancoFalhar() {
        // Entre abrir o app e tocar na tela, a máquina do GitHub leva uns 8 segundos.
        let app = abrir("-OmuAtrasoDaAbertura", "20", "-OmuFalhaAoAbrir")
        let bola = app.descendants(matching: .any)["Abrindo suas conversas"].firstMatch
        XCTAssertTrue(bola.waitForExistence(timeout: 20))
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        let minimizar = app.buttons["Ocultar, a gravação continua"]
        XCTAssertTrue(minimizar.waitForExistence(timeout: 5))
        sleep(20)
        XCTAssertTrue(app.buttons["gravacao.concluir"].isHittable)
        minimizar.tap()
        let voltar = app.buttons["Voltar para a gravação"]
        XCTAssertTrue(voltar.waitForExistence(timeout: 5))
        voltar.tap()
        XCTAssertTrue(app.buttons["gravacao.concluir"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testOFimDaListaFicaAcimaDaBarra() {
        let app = abrir("-OmuSemAbertura")
        let gravar = app.buttons["Gravar conversa"]
        XCTAssertTrue(gravar.waitForExistence(timeout: 20))
        let ultima = app.staticTexts["Visita ao espaço de eventos"]
        for _ in 0..<8 where !(ultima.exists && ultima.isHittable && ultima.frame.maxY < gravar.frame.minY) {
            app.swipeUp()
        }
        XCTAssertLessThan(ultima.frame.maxY, gravar.frame.minY)
    }

    @MainActor
    func testGravarMinimizarEVoltar() {
        let app = abrir("-OmuSemAbertura")
        XCTAssertTrue(app.buttons["Pastas"].waitForExistence(timeout: 20))
        app.buttons["Pastas"].tap()
        app.buttons["Gravar conversa"].tap()
        let minimizar = app.buttons["Ocultar, a gravação continua"]
        XCTAssertTrue(minimizar.waitForExistence(timeout: 5))
        minimizar.tap()
        let abrirDeNovo = app.buttons["Abrir gravação"]
        XCTAssertTrue(abrirDeNovo.waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Pastas"].exists)
        abrirDeNovo.tap()
        XCTAssertTrue(minimizar.waitForExistence(timeout: 5))
    }

    @MainActor
    func testDeitadoAConversaFicaSoComOPlayer() {
        let app = abrir("-OmuSemAbertura")
        let gravar = app.buttons["Gravar conversa"]
        XCTAssertTrue(gravar.waitForExistence(timeout: 20))
        defer { XCUIDevice.shared.orientation = .portrait }
        XCUIDevice.shared.orientation = .landscapeLeft
        let linha = app.buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Fechamento do lançamento")).firstMatch
        XCTAssertTrue(linha.waitForExistence(timeout: 5))
        XCTAssertTrue(gravar.isHittable)
        fotografar("deitado-lista")

        linha.tap()
        XCTAssertTrue(app.buttons["Tocar"].waitForExistence(timeout: 10))
        XCTAssertTrue(gravar.waitForNonExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Tocar"].isHittable)
        fotografar("deitado-conversa")

        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(gravar.waitForExistence(timeout: 5))
        gravar.tap()
        XCTAssertTrue(app.buttons["gravacao.concluir"].waitForExistence(timeout: 5))
        for id in ["gravacao.pausa", "gravacao.concluir", "gravacao.marcar", "gravacao.minimizar"] {
            XCTAssertTrue(app.buttons[id].isHittable, id)
        }
        fotografar("deitado-gravando")
    }

    /// Guarda a tela de verdade ao lado dos retratos, quando há onde.
    @MainActor
    private func fotografar(_ nome: String) {
        guard let pasta = ProcessInfo.processInfo.environment["OMU_RETRATOS"] else { return }
        try? XCUIScreen.main.screenshot().pngRepresentation
            .write(to: URL(fileURLWithPath: pasta).appendingPathComponent("tela-\(nome).png"))
    }
}
