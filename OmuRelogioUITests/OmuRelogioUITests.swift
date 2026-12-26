import XCTest

final class OmuRelogioUITests: XCTestCase {
    @MainActor
    private func abrirApp(extra: [String] = []) -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = [
            "-OmuTesteRelogio",
            "-OmuLimparRelogioTeste",
            "-OmuGravadorSimulado",
            "-OmuSemTransporteRelogio",
        ] + extra
        app.launch()
        return app
    }

    @MainActor
    private func rolarAte(_ elemento: XCUIElement, em app: XCUIApplication, limite: Int = 8) {
        for _ in 0..<limite {
            if elemento.exists && elemento.isHittable { return }
            app.swipeUp()
        }
    }

    @MainActor
    private func esperarTempoMinimo(em app: XCUIApplication) {
        let relogio = app.staticTexts["Gravando"]
        XCTAssertTrue(relogio.waitForExistence(timeout: 5))
        let predicado = NSPredicate(format: "NOT (value IN %@)", ["", "0 segundos", "1 segundo"])
        let expectativa = XCTNSPredicateExpectation(predicate: predicado, object: relogio)
        XCTAssertEqual(XCTWaiter.wait(for: [expectativa], timeout: 10), .completed)
    }

    @MainActor
    private func tocarBotaoDeConfirmacao(_ titulo: String, em app: XCUIApplication) {
        let alerta = app.alerts.firstMatch
        if alerta.waitForExistence(timeout: 2), alerta.buttons[titulo].exists {
            alerta.buttons[titulo].tap()
            return
        }
        let folha = app.sheets.firstMatch
        if folha.exists, folha.buttons[titulo].exists {
            folha.buttons[titulo].tap()
            return
        }
        let botoes = app.buttons.matching(NSPredicate(format: "label == %@", titulo)).allElementsBoundByIndex
        guard let alvo = botoes.last else {
            XCTFail("Botão de confirmação '\(titulo)' não encontrado")
            return
        }
        alvo.tap()
    }

    @MainActor
    func testGravarMarcarPausarContinuarConcluirEVerEmRecentes() {
        let app = abrirApp()
        let gravar = app.buttons["Gravar conversa"]
        XCTAssertTrue(gravar.waitForExistence(timeout: 20))
        gravar.tap()

        let marcar = app.buttons["Marcar este momento"]
        XCTAssertTrue(marcar.waitForExistence(timeout: 10))
        marcar.tap()
        XCTAssertTrue(app.staticTexts["Momento marcado"].waitForExistence(timeout: 5))

        app.buttons["Pausar"].tap()
        XCTAssertTrue(app.buttons["Continuar"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["Descartar"].exists)

        app.buttons["Continuar"].tap()
        XCTAssertTrue(app.buttons["Pausar"].waitForExistence(timeout: 5))

        esperarTempoMinimo(em: app)
        app.buttons["Concluir"].tap()

        XCTAssertTrue(gravar.waitForExistence(timeout: 15))
        let recentes = app.staticTexts["Recentes"]
        rolarAte(recentes, em: app)
        XCTAssertTrue(recentes.waitForExistence(timeout: 5))

        let item = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Esperando o iPhone"))
            .firstMatch
        rolarAte(item, em: app)
        XCTAssertTrue(item.exists)
    }

    @MainActor
    func testDescartarPedeConfirmacaoESome() {
        let app = abrirApp()
        let gravar = app.buttons["Gravar conversa"]
        XCTAssertTrue(gravar.waitForExistence(timeout: 20))
        gravar.tap()

        let pausar = app.buttons["Pausar"]
        XCTAssertTrue(pausar.waitForExistence(timeout: 10))
        pausar.tap()

        let descartar = app.buttons["Descartar"]
        XCTAssertTrue(descartar.waitForExistence(timeout: 5))
        descartar.tap()

        XCTAssertTrue(app.staticTexts["Descartar a gravação?"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.staticTexts["Não dá para desfazer."].exists)
        tocarBotaoDeConfirmacao("Descartar", em: app)

        let dica = app.staticTexts["Toque na bola para gravar. A transcrição volta do iPhone."]
        XCTAssertTrue(dica.waitForExistence(timeout: 10))
        XCTAssertFalse(app.staticTexts["Recentes"].exists)
    }

    @MainActor
    func testAbrirConversaProntaMostraOTexto() {
        let app = abrirApp(extra: ["-OmuSementeDoRelogio", "-OmuAbrirRecente", "2"])
        XCTAssertTrue(app.staticTexts["Combinado com a gráfica"].waitForExistence(timeout: 20))
        XCTAssertTrue(
            app.staticTexts["Prova de cor na terça e entrega na sexta, com o papel que já está em estoque."]
                .exists
        )

        let fala = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "A prova de cor chega na terça de manhã."))
            .firstMatch
        rolarAte(fala, em: app)
        XCTAssertTrue(fala.exists)
        XCTAssertFalse(app.buttons["Mandar de novo"].exists)
    }

    @MainActor
    func testApagarPedeConfirmacaoSoQuandoNaoChegouAoIPhone() {
        let appNaoSalva = abrirApp(extra: ["-OmuSementeDoRelogio", "-OmuAbrirRecente", "0"])
        let apagarNaoSalva = appNaoSalva.buttons["Apagar do relógio"]
        XCTAssertTrue(appNaoSalva.staticTexts["Esperando o iPhone"].waitForExistence(timeout: 20))
        rolarAte(apagarNaoSalva, em: appNaoSalva)
        XCTAssertTrue(apagarNaoSalva.exists)
        apagarNaoSalva.tap()

        XCTAssertTrue(appNaoSalva.staticTexts["Apagar esta gravação?"].waitForExistence(timeout: 5))
        XCTAssertTrue(
            appNaoSalva.staticTexts["Ela ainda não chegou ao iPhone. Não dá para desfazer."].exists
        )
        tocarBotaoDeConfirmacao("Apagar", em: appNaoSalva)

        XCTAssertTrue(appNaoSalva.buttons["Gravar conversa"].waitForExistence(timeout: 10))
        let esperando = appNaoSalva.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "Esperando o iPhone"))
            .firstMatch
        XCTAssertFalse(esperando.exists)
        appNaoSalva.terminate()

        let appSalva = abrirApp(extra: ["-OmuSementeDoRelogio", "-OmuAbrirRecente", "1"])
        let apagarSalva = appSalva.buttons["Apagar do relógio"]
        XCTAssertTrue(appSalva.staticTexts["O iPhone está ouvindo"].waitForExistence(timeout: 20))
        rolarAte(apagarSalva, em: appSalva)
        XCTAssertTrue(apagarSalva.exists)
        apagarSalva.tap()

        XCTAssertTrue(appSalva.buttons["Gravar conversa"].waitForExistence(timeout: 10))
        XCTAssertFalse(appSalva.staticTexts["Apagar esta gravação?"].exists)
        let ouvindo = appSalva.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "O iPhone está ouvindo"))
            .firstMatch
        XCTAssertFalse(ouvindo.exists)
    }

    @MainActor
    func testMandarDeNovoSoApareceNaFalhaSemEstarSalva() {
        let appSalva = abrirApp(extra: ["-OmuSementeDoRelogio", "-OmuAbrirRecente", "4"])
        XCTAssertTrue(appSalva.staticTexts["Falta transcrever"].waitForExistence(timeout: 20))
        XCTAssertFalse(appSalva.buttons["Mandar de novo"].exists)
        appSalva.terminate()

        let appNaoSalva = abrirApp(extra: ["-OmuSementeDoRelogio", "-OmuAbrirRecente", "5"])
        XCTAssertTrue(appNaoSalva.staticTexts["Não deu certo"].waitForExistence(timeout: 20))
        let mandarDeNovo = appNaoSalva.buttons["Mandar de novo"]
        rolarAte(mandarDeNovo, em: appNaoSalva)
        XCTAssertTrue(mandarDeNovo.waitForExistence(timeout: 5))
    }
}
