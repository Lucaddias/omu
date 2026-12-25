import XCTest

final class GravacaoUITests: XCTestCase {
    @MainActor
    private func gravar() throws -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        app.launchArguments = ["-OmuTeste", "-OmuSemente", "padrao", "-OmuGravadorSimulado", "-OmuSemAbertura"]
        app.launch()
        let entrada = app.buttons["Gravar conversa"]
        XCTAssertTrue(entrada.waitForExistence(timeout: 20))
        entrada.tap()
        XCTAssertTrue(app.staticTexts["Gravando"].waitForExistence(timeout: 10))
        return app
    }

    @MainActor
    func testGravarMarcarAnotarPausarMinimizarConcluirEAbrir() throws {
        let app = try gravar()
        app.buttons["gravacao.marcar"].tap()
        XCTAssertTrue(app.buttons["Desfazer"].waitForExistence(timeout: 5))
        app.buttons["Desfazer"].tap()

        app.buttons["gravacao.anotar"].tap()
        let texto = app.textFields["gravacao.textoDaNota"]
        XCTAssertTrue(texto.waitForExistence(timeout: 5))
        XCTAssertTrue(app.keyboards.firstMatch.waitForExistence(timeout: 5))
        texto.typeText("Prazo de sexta\n")
        let notas = app.buttons["gravacao.notas"]
        XCTAssertTrue(notas.waitForExistence(timeout: 5))
        notas.tap()
        let nota = app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Prazo de sexta")).firstMatch
        XCTAssertTrue(nota.waitForExistence(timeout: 5))
        app.buttons["Fechar"].tap()

        app.buttons["gravacao.pausa"].tap()
        XCTAssertTrue(app.staticTexts["Pausado"].waitForExistence(timeout: 5))
        app.buttons["gravacao.minimizar"].tap()
        let reabrir = app.buttons["Abrir gravação"]
        XCTAssertTrue(reabrir.waitForExistence(timeout: 5))
        reabrir.tap()
        XCTAssertTrue(app.staticTexts["Pausado"].waitForExistence(timeout: 5))
        app.buttons["gravacao.pausa"].tap()
        XCTAssertTrue(app.staticTexts["Gravando"].waitForExistence(timeout: 5))

        // O gesto volta à biblioteca sem encerrar o áudio.
        let centro = app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.37))
        centro.press(forDuration: 0.1, thenDragTo: app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.69)))
        XCTAssertTrue(reabrir.waitForExistence(timeout: 5))
        reabrir.tap()

        app.buttons["gravacao.anotar"].tap()
        XCTAssertTrue(texto.waitForExistence(timeout: 5))
        texto.typeText("Rascunho preservado")
        app.buttons["Fechar nota"].tap()

        app.buttons["gravacao.concluir"].tap()
        XCTAssertTrue(app.staticTexts["Conversa guardada"].waitForExistence(timeout: 10))
        app.buttons["Abrir"].tap()
        let secaoDeNotas = app.buttons["Notas"].firstMatch
        XCTAssertTrue(secaoDeNotas.waitForExistence(timeout: 10))
        secaoDeNotas.tap()
        let salva = app.buttons.matching(NSPredicate(format: "label CONTAINS %@", "Rascunho preservado")).firstMatch
        XCTAssertTrue(salva.waitForExistence(timeout: 5))
    }

    @MainActor
    func testDescartarEDesfazer() throws {
        let app = try gravar()
        app.buttons["gravacao.opcoes"].tap()
        app.buttons["Descartar gravação"].tap()
        let desfazer = app.buttons["Desfazer"]
        XCTAssertTrue(desfazer.waitForExistence(timeout: 10))
        desfazer.tap()
        let conversa = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label BEGINSWITH %@", "Conversa de ")).firstMatch
        XCTAssertTrue(conversa.waitForExistence(timeout: 10))
    }

    @MainActor
    func testSeisNotasMantemOsControlesVisiveis() throws {
        let app = try gravar()
        let marcar = app.buttons["gravacao.marcar"]
        app.buttons["gravacao.anotar"].tap()
        let texto = app.textFields["gravacao.textoDaNota"]
        XCTAssertTrue(texto.waitForExistence(timeout: 5))
        texto.typeText("Confirmar a proposta e revisar o orçamento antes da próxima reunião.")
        app.buttons["gravacao.salvarNota"].tap()

        for _ in 0..<5 {
            XCTAssertTrue(marcar.isHittable)
            marcar.tap()
        }
        XCTAssertTrue(app.buttons["gravacao.notas"].label.contains("6 notas"))
        for id in ["gravacao.pausa", "gravacao.concluir", "gravacao.marcar", "gravacao.anotar",
                   "gravacao.minimizar", "gravacao.opcoes", "gravacao.notas"] {
            XCTAssertEqual(app.buttons.matching(identifier: id).count, 1)
            XCTAssertTrue(app.buttons[id].isHittable, id)
        }
    }
}
