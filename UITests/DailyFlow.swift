import XCTest

final class DailyFlow: XCTestCase {
    func testOnboardingCoffeePersistenceAndNavigation() {
        let app = XCUIApplication()
        app.launch()
        app.buttons["Começar"].tap()
        for index in 0..<6 {
            let button = app.buttons["Continuar"]
            XCTAssertTrue(button.waitForExistence(timeout: 10))
            if index == 0 { capture("Dados pessoais") }
            if !button.isHittable { app.swipeUp() }
            button.tap()
        }
        app.buttons["Salvar"].tap()
        let coffee = app.buttons["Adicionar Café"]
        XCTAssertTrue(coffee.waitForExistence(timeout: 10))
        coffee.tap()
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["1/4 porções"].waitForExistence(timeout: 10))
        capture("Hoje")
        for label in ["Evolução","Nutrição","Agenda","Controle"] {
            app.tabBars.buttons[label].tap()
            XCTAssertTrue(app.navigationBars[label].waitForExistence(timeout: 6))
            capture(label)
        }
    }
    private func capture(_ title: String) {
        let shot = XCTAttachment(screenshot:XCUIScreen.main.screenshot())
        shot.name=title
        shot.lifetime = .keepAlways
        add(shot)
    }
}
