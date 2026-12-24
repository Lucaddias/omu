import XCTest

/// Achar, renomear, mover e apagar: o que se faz com as conversas prontas.
final class BibliotecaUITests: XCTestCase {
    private let padaria = "Reunião com a Padaria Aurora"

    @MainActor
    private func abrir() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-OmuTeste", "-OmuSemente", "padrao", "-OmuGravadorSimulado", "-OmuSemAbertura"]
        app.launch()
        XCTAssertTrue(app.buttons["Gravar conversa"].waitForExistence(timeout: 20))
        return app
    }

    @MainActor
    private func linha(_ titulo: String, em app: XCUIApplication) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", titulo)).firstMatch
    }

    @MainActor
    func testApagarDeslizandoEDesfazer() {
        let app = abrir()
        let conversa = linha(padaria, em: app)
        XCTAssertTrue(conversa.waitForExistence(timeout: 5))
        conversa.swipeLeft()
        app.buttons["Apagar"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["“\(padaria)” apagada"].waitForExistence(timeout: 5))
        XCTAssertTrue(conversa.waitForNonExistence(timeout: 5))
        app.buttons["Desfazer"].tap()
        XCTAssertTrue(conversa.waitForExistence(timeout: 5))
    }

    @MainActor
    func testRenomearSegurandoALinha() {
        let app = abrir()
        linha(padaria, em: app).press(forDuration: 1)
        app.buttons["Renomear…"].tap()
        let campo = app.alerts.textFields.firstMatch
        XCTAssertTrue(campo.waitForExistence(timeout: 5))
        campo.typeText(" II")
        app.alerts.buttons["Salvar"].tap()
        XCTAssertTrue(linha(padaria + " II", em: app).waitForExistence(timeout: 5))
    }

    @MainActor
    func testMoverParaUmaPastaCriadaNaHora() {
        let app = abrir()
        linha("Gravação de 14:20", em: app).swipeRight()
        app.buttons["Mover"].firstMatch.tap()
        let campo = app.textFields["Nova pasta"]
        XCTAssertTrue(campo.waitForExistence(timeout: 5))
        campo.tap()
        // Pela tecla ✓: o teste digita como teclado físico, que recolhe o da
        // tela, e "Criar" sairia do lugar na hora do toque.
        campo.typeText("Viagem\n")
        XCTAssertTrue(app.staticTexts["Movida para “Viagem”"].waitForExistence(timeout: 5))

        app.buttons["Pastas"].tap()
        let pasta = linha("Viagem", em: app)
        XCTAssertTrue(pasta.waitForExistence(timeout: 5))
        XCTAssertEqual(pasta.value as? String, "1 conversa")
        pasta.tap()
        XCTAssertTrue(linha("Gravação de 14:20", em: app).waitForExistence(timeout: 5))
    }

    @MainActor
    func testBuscarAbreNoPontoEmQueFoiDito() {
        let app = abrir()
        let busca = app.searchFields.firstMatch
        XCTAssertTrue(busca.waitForExistence(timeout: 5))
        busca.tap()
        busca.typeText("onze bolos")
        let achado = linha(padaria, em: app)
        XCTAssertTrue(achado.waitForExistence(timeout: 5))
        XCTAssertTrue((achado.value as? String ?? "").contains("Dito em"))
        achado.tap()

        XCTAssertTrue(app.staticTexts["Ocorrência 1 de 1"].waitForExistence(timeout: 5))
        let fala = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "onze bolos")).firstMatch
        XCTAssertTrue(fala.waitForExistence(timeout: 5))
        // À vista de verdade: abaixo da busca e acima do player.
        XCTAssertGreaterThan(fala.frame.minY, app.buttons["Fechar a busca"].firstMatch.frame.minY)
        XCTAssertLessThan(fala.frame.maxY, app.buttons["Tocar"].frame.minY)

        // Voltar guarda a busca.
        app.navigationBars.buttons.firstMatch.tap()
        XCTAssertTrue(achado.waitForExistence(timeout: 5))
    }

    @MainActor
    func testBuscaSemResultadoOfereceAPalavra() {
        let app = abrir()
        let busca = app.searchFields.firstMatch
        busca.tap()
        busca.typeText("bolos da reforma")
        let sugestao = app.buttons["Buscar só “bolos”"]
        XCTAssertTrue(sugestao.waitForExistence(timeout: 5))
        sugestao.tap()
        XCTAssertTrue(linha(padaria, em: app).waitForExistence(timeout: 5))
    }
}
