import XCTest

final class DailyFlow: XCTestCase {
    var app: XCUIApplication!

    func tap(_ query: XCUIElement, _ name: String = "", timeout: TimeInterval = 8) {
        XCTAssertTrue(query.waitForExistence(timeout: timeout), name)
        query.tap()
    }
    func next(_ title: String = "Continuar") { tap(app.buttons[title], title) }
    func type(_ field: String, _ text: String) {
        let f = app.textFields[field]
        tap(f, field)
        f.typeText(text)
    }

    func testOnboardingTrainingPersistenceAndNavigation() {
        app = XCUIApplication()
        app.launchArguments = ["-mdl-ui-testing"]
        app.launch()
        // Nome
        type("nome", "Teste")
        capture("01 Nome")
        next("Confirmar")
        // IA (pula), corpo, atividade, objetivo
        tap(app.buttons["later"], "IA depois")
        type("Idade", "19"); type("Altura", "178"); type("Peso", "72")
        tap(app.buttons["chip.Masculino"])
        capture("02 Corpo")
        next()
        tap(app.buttons["option.Moderado (3–5 treinos/sem)"]); next()
        tap(app.buttons["option.Ganhar massa muscular"]); next()
        XCTAssertTrue(app.staticTexts["1.743"].waitForExistence(timeout: 6), "TMB Mifflin–St Jeor")
        capture("03 Gasto calórico")
        next("Usar essa meta")
        capture("04 Seção concluída")
        next("Vamos lá")
        tap(app.buttons["split.ppl"]); capture("05 Divisão de treino"); next()
        next()                    // dias de treino
        next("Vamos lá")
        next(); next()            // sono, refeições
        next("Vamos lá")
        tap(app.buttons["chip.Sim"]); capture("06 Trabalho"); next()
        tap(app.buttons["later"], "estudo depois")
        next("Vamos lá")
        tap(app.buttons["chip.Praia"]); next()
        next(); next()            // relações, finanças
        next("Vamos lá")
        next()                    // notas
        tap(app.buttons["chip.Café"]); next()
        capture("07 Fotos"); next()
        capture("08 Permissões"); next()
        capture("09 Plano")
        next("Começar a usar")

        let coffee = app.buttons["Adicionar Café"]
        XCTAssertTrue(coffee.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1.5) // transição do onboarding para as abas
        coffee.tap()
        capture("09b Depois do café")
        if !app.staticTexts["1/4 porções"].waitForExistence(timeout: 6) {
            print("MDL_TREE_BEGIN\n" + app.debugDescription + "\nMDL_TREE_END")
            XCTFail("registro do café")
        }
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["1/4 porções"].waitForExistence(timeout: 10))
        capture("10 Hoje")

        app.tabBars.buttons["Treino"].tap()
        XCTAssertTrue(app.navigationBars["Treino"].waitForExistence(timeout: 6))
        capture("11 Treino")
        tap(app.buttons["Iniciar treino"].firstMatch, "Iniciar treino")
        tap(app.buttons["Marcar série 1"].firstMatch, "Marcar série")
        capture("12 Treino em andamento")
        tap(app.buttons["Finalizar"])
        XCTAssertTrue(app.staticTexts["Treino concluído"].waitForExistence(timeout: 6))
        capture("13 Resumo do treino")
        tap(app.buttons["Fechar"])

        app.tabBars.buttons["Nutrição"].tap()
        XCTAssertTrue(app.staticTexts["de 2.970 kcal"].waitForExistence(timeout: 6), "meta calórica do onboarding")
        capture("14 Nutrição")
        for label in ["Agenda", "Grupo"] {
            app.tabBars.buttons[label].tap()
            XCTAssertTrue(app.navigationBars[label].waitForExistence(timeout: 6))
            capture("15 " + label)
        }
    }
    private func capture(_ title: String) {
        Thread.sleep(forTimeInterval: 0.9) // espera a animação terminar
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = title
        shot.lifetime = .keepAlways
        add(shot)
    }
}
