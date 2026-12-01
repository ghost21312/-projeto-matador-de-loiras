import XCTest

final class DailyFlow: XCTestCase {
    func testOnboardingCoffeePersistenceAndNavigation() {
        let app = XCUIApplication()
        app.launchArguments = ["-mdl-ui-testing"]
        app.launch()
        XCTAssertTrue(app.buttons["Responder perguntas"].waitForExistence(timeout: 10))
        capture("01 Boas-vindas")
        app.buttons["Responder perguntas"].tap()
        // Etapas 1 a 8; escolhas feitas como uma pessoa faria.
        let picks: [Int: [String]] = [3: ["chip.Almoço", "chip.Jantar"], 4: ["chip.Trabalho", "chip.Academia", "chip.Leitura"], 6: ["chip.Café", "chip.Água", "chip.Leitura"]]
        let shots: [Int: String] = [1: "02 Sobre você", 2: "03 Sono", 4: "04 Atividades", 5: "05 Metas", 6: "06 Hábitos", 7: "07 Fotos", 8: "08 Permissões"]
        for step in 1...8 {
            for id in picks[step] ?? [] {
                let chip = app.buttons[id]
                XCTAssertTrue(chip.waitForExistence(timeout: 6), id)
                chip.tap()
            }
            if let name = shots[step] { capture(name) }
            let button = app.buttons["Continuar"]
            XCTAssertTrue(button.waitForExistence(timeout: 10))
            button.tap()
        }
        XCTAssertTrue(app.buttons["Concluir"].waitForExistence(timeout: 10))
        capture("09 Seu plano")
        app.buttons["Concluir"].tap()
        let coffee = app.buttons["Adicionar Café"]
        XCTAssertTrue(coffee.waitForExistence(timeout: 10))
        coffee.tap()
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["1/4 porções"].waitForExistence(timeout: 10))
        app.swipeUp()
        capture("10 Hoje (rolado)")
        app.swipeDown()
        capture("Hoje")
        for label in ["Evolução","Nutrição","Agenda","Controle"] {
            app.tabBars.buttons[label].tap()
            XCTAssertTrue(app.navigationBars[label].waitForExistence(timeout: 6))
            capture(label)
        }
        app.buttons["Iniciar foco"].tap()
        XCTAssertTrue(app.buttons["Encerrar sessão"].waitForExistence(timeout:6))
        app.terminate()
        app.launch()
        app.tabBars.buttons["Controle"].tap()
        XCTAssertTrue(app.buttons["Encerrar sessão"].waitForExistence(timeout:6))
        app.buttons["Encerrar sessão"].tap()
        app.tabBars.buttons["Nutrição"].tap()
        app.buttons["Plano"].tap()
        let input=app.textFields["Energia em kcal"]
        input.tap()
        input.typeText("2400")
        app.buttons["Salvar meta"].tap()
        XCTAssertTrue(app.staticTexts["de 2.400 kcal"].waitForExistence(timeout:6))
        app.terminate()
        app.launch()
        app.tabBars.buttons["Nutrição"].tap()
        XCTAssertTrue(app.staticTexts["de 2.400 kcal"].waitForExistence(timeout:6))
    }
    private func capture(_ title: String) {
        Thread.sleep(forTimeInterval: 0.8) // espera a animação terminar
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name=title
        shot.lifetime = .keepAlways
        add(shot)
    }
}
