import XCTest

@MainActor
final class AjustesUITests: XCTestCase {
    private func iniciar(_ argumentos: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-OmuTeste", "-OmuSemente", "padrao", "-OmuGravadorSimulado", "-OmuSemAbertura"] + argumentos
        app.launch()
        XCTAssertTrue(app.buttons["Ajustes"].waitForExistence(timeout: 20))
        return app
    }

    private func abrirInicio(_ app: XCUIApplication) {
        app.buttons["Ajustes"].tap()
        XCTAssertTrue(app.navigationBars["Ajustes"].waitForExistence(timeout: 5))
    }

    private func abrir(_ id: String, titulo: String, no app: XCUIApplication) {
        let atalho = app.buttons["abrir-\(id)"]
        for _ in 0..<3 where !atalho.isHittable { app.swipeUp() }
        XCTAssertTrue(atalho.isHittable)
        XCTAssertEqual(app.buttons.matching(identifier: "abrir-\(id)").count, 1)
        atalho.tap()
        XCTAssertTrue(app.navigationBars[titulo].waitForExistence(timeout: 5))
    }

    private func apagarConversa(no app: XCUIApplication) -> String {
        let titulo = "Reunião com a Padaria Aurora"
        let linha = app.descendants(matching: .any).matching(identifier: titulo).firstMatch
        XCTAssertTrue(linha.waitForExistence(timeout: 8))
        linha.press(forDuration: 1)
        let apagar = app.buttons["Apagar"].firstMatch
        XCTAssertTrue(apagar.waitForExistence(timeout: 5))
        apagar.tap()
        return titulo
    }

    func testAbreAsSecoesEVoltaAoInicio() {
        let app = iniciar()
        abrirInicio(app)
        for (id, titulo) in [
            ("transcricao", "Quem transcreve"), ("resumo", "Resumo"), ("icloud", "iCloud"),
            ("equipes", "Equipes"), ("armazenamento", "Armazenamento"), ("lixeira", "Apagadas recentemente"),
            ("privacidade", "Privacidade"), ("sobre", "Sobre")
        ] {
            abrir(id, titulo: titulo, no: app)
            app.navigationBars[titulo].buttons.firstMatch.tap()
            XCTAssertTrue(app.navigationBars["Ajustes"].exists)
        }
    }

    func testApagarERestaurarPelaLixeira() {
        let app = iniciar()
        let titulo = apagarConversa(no: app)
        abrirInicio(app)
        abrir("lixeira", titulo: "Apagadas recentemente", no: app)
        let restaurar = app.buttons["Restaurar \(titulo)"]
        XCTAssertTrue(restaurar.waitForExistence(timeout: 5))
        restaurar.tap()
        XCTAssertTrue(app.staticTexts["Nenhuma conversa apagada"].waitForExistence(timeout: 5))
        app.navigationBars["Apagadas recentemente"].buttons.firstMatch.tap()
        // O botão só existe depois que a volta para Ajustes termina; tocar antes falhava às vezes.
        XCTAssertTrue(app.navigationBars["Ajustes"].waitForExistence(timeout: 5))
        let concluir = app.buttons["Concluir"]
        XCTAssertTrue(concluir.waitForExistence(timeout: 5))
        concluir.tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(identifier: titulo).firstMatch.waitForExistence(timeout: 5))
    }

    func testEsvaziarPedeConfirmacao() {
        let app = iniciar()
        _ = apagarConversa(no: app)
        abrirInicio(app)
        abrir("lixeira", titulo: "Apagadas recentemente", no: app)
        let esvaziar = app.buttons["Esvaziar lixeira"]
        XCTAssertTrue(esvaziar.waitForExistence(timeout: 5))
        esvaziar.tap()
        let apagar = app.buttons["Apagar todas para sempre"]
        XCTAssertTrue(apagar.waitForExistence(timeout: 5))
        apagar.tap()
        XCTAssertTrue(app.staticTexts["Nenhuma conversa apagada"].waitForExistence(timeout: 5))
    }

    func testCodigoInvalidoMostraErroJuntoDoCampo() {
        let app = iniciar()
        abrirInicio(app)
        abrir("equipes", titulo: "Equipes", no: app)
        app.buttons["Entrar com código"].tap()
        let campo = app.textFields["codigo-equipe"]
        XCTAssertTrue(campo.waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["enviar-codigo-equipe"].isEnabled)
        campo.tap()
        campo.typeText("ab3cd2")
        let erro = app.staticTexts["erro-codigo-equipe"]
        XCTAssertTrue(erro.waitForExistence(timeout: 5))
        XCTAssertEqual(campo.value as? String, "AB3CD2")
        XCTAssertTrue(app.buttons["enviar-codigo-equipe"].isEnabled)
    }
}
