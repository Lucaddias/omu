import XCTest

/// Ouvir, ler e anotar dentro de uma conversa.
final class DetalheUITests: XCTestCase {
    @MainActor
    private func abrirConversa(secao: String? = nil) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-OmuTeste", "-OmuSemente", "padrao", "-OmuGravadorSimulado", "-OmuSemAbertura"]
        app.launch()
        let linha = app.buttons
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Fechamento do lançamento")).firstMatch
        XCTAssertTrue(linha.waitForExistence(timeout: 20))
        linha.tap()
        XCTAssertTrue(app.buttons["Tocar"].waitForExistence(timeout: 10))
        if let secao { app.buttons[secao].firstMatch.tap() }
        return app
    }

    @MainActor
    private func fala(_ trecho: String, em app: XCUIApplication) -> XCUIElement {
        app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", trecho)).firstMatch
    }

    @MainActor
    func testTocarAndarEPausar() {
        let app = abrirConversa(secao: "Transcrição")
        app.buttons["Tocar"].tap()
        XCTAssertTrue(app.buttons["Pausar"].waitForExistence(timeout: 5))
        app.buttons["Pausar"].tap()
        XCTAssertTrue(app.buttons["Tocar"].waitForExistence(timeout: 5))

        // Tocar numa fala leva o áudio até ela, sem soltar o som.
        fala("E o texto da loja", em: app).tap()
        let posicao = app.otherElements["Posição do áudio"]
        XCTAssertTrue(posicao.waitForExistence(timeout: 5))
        let chegou = NSPredicate(format: "value BEGINSWITH %@", "22 segundos")
        XCTAssertEqual(XCTWaiter().wait(for: [expectation(for: chegou, evaluatedWith: posicao)], timeout: 5), .completed)
        XCTAssertTrue(app.buttons["Tocar"].exists)

        app.buttons["Velocidade"].tap()
        app.buttons["1,5×"].tap()
        XCTAssertEqual(app.buttons["Velocidade"].value as? String, "1,5 vezes")
    }

    @MainActor
    func testAUltimaFalaFicaAcimaDoPlayer() {
        let app = abrirConversa(secao: "Transcrição")
        let ultima = fala("Fechado. Eu aviso no grupo", em: app)
        let player = app.buttons["Tocar"]
        for _ in 0..<6 where !(ultima.exists && ultima.frame.maxY < player.frame.minY) { app.swipeUp() }
        XCTAssertTrue(ultima.exists)
        XCTAssertLessThan(ultima.frame.maxY, player.frame.minY)
    }

    @MainActor
    func testAnotarEditarApagarEDesfazer() {
        let app = abrirConversa(secao: "Notas")
        let campo = app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", "Nova nota")).firstMatch
        XCTAssertTrue(campo.waitForExistence(timeout: 5))
        campo.tap()
        campo.typeText("Ligar para a gráfica")
        app.buttons["Guardar nota"].tap()
        let nota = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Ligar para a gráfica")).firstMatch
        XCTAssertTrue(nota.waitForExistence(timeout: 5))

        nota.tap()
        app.buttons["Apagar nota"].tap()
        XCTAssertTrue(nota.waitForNonExistence(timeout: 5))
        app.buttons["Desfazer"].tap()
        XCTAssertTrue(nota.waitForExistence(timeout: 5))
    }

    @MainActor
    func testDarNomeAUmaVoz() {
        let app = abrirConversa(secao: "Transcrição")
        XCTAssertTrue(fala("Falante 2", em: app).waitForExistence(timeout: 5))
        app.buttons["Dar nome às vozes"].tap()
        let campo = app.textFields["Nome de Falante 2"]
        XCTAssertTrue(campo.waitForExistence(timeout: 5))
        campo.tap()
        campo.typeText("Marina")
        app.buttons["Salvar"].tap()
        XCTAssertTrue(fala("Marina, 11 segundos", em: app).waitForExistence(timeout: 5))
    }

    @MainActor
    func testApagarPeloMenuVoltaParaALista() {
        let app = abrirConversa()
        app.buttons["Mais ações"].tap()
        app.buttons["Apagar"].tap()
        XCTAssertTrue(app.buttons["Desfazer"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.navigationBars["Conversas"].waitForExistence(timeout: 5))
    }
}
