import XCTest

final class DailyFlow: XCTestCase {
    var app: XCUIApplication!
    var shot = 0

    func tap(_ query: XCUIElement, _ name: String = "", timeout: TimeInterval = 8) {
        XCTAssertTrue(query.waitForExistence(timeout: timeout), name)
        query.tap()
    }
    func next(_ title: String = "Continuar") { tap(app.buttons[title], title) }
    /// Digita num campo garantindo o foco do teclado (o simulador às vezes demora a entregar o foco).
    func type(_ field: String, _ text: String) {
        let f = app.textFields[field]
        tap(f, field)
        for _ in 0..<3 {
            if (f.value(forKey: "hasKeyboardFocus") as? Bool) == true { break }
            Thread.sleep(forTimeInterval: 0.7)
            f.tap()
        }
        f.typeText(text)
    }
    /// Toque tolerante para o passeio de capturas: rola se precisar e segue se não achar.
    @discardableResult func visit(_ query: XCUIElement) -> Bool {
        for _ in 0..<3 {
            if query.waitForExistence(timeout: 2), query.isHittable { query.tap(); return true }
            app.swipeUp()
        }
        return false
    }
    /// Resposta no chat: espera a próxima pergunta aparecer antes de tocar.
    func say(_ id: String) {
        Thread.sleep(forTimeInterval: 0.5)
        let e = app.buttons[id]
        XCTAssertTrue(e.waitForExistence(timeout: 8), id)
        if !e.isHittable { app.swipeUp() }
        e.tap()
    }
    func back() {
        let b = app.navigationBars.buttons.element(boundBy: 0)
        if b.waitForExistence(timeout: 2) { b.tap() }
    }
    /// Fecha a folha mais à frente (quando há duas, o último botão é o da folha de cima).
    func dismiss(_ title: String) {
        let all = app.buttons.matching(identifier: title)
        guard all.firstMatch.waitForExistence(timeout: 2) else { return }
        let hittable = all.allElementsBoundByIndex.filter(\.isHittable)
        (hittable.last ?? all.firstMatch).tap()
        Thread.sleep(forTimeInterval: 0.6)
    }

    func testOnboardingTrainingPersistenceAndNavigation() {
        app = XCUIApplication()
        app.launchArguments = ["-mdl-ui-testing", "-mdl-demo-chat"]
        app.launch()
        // Tela de entrada: entrar na conta ou começar do zero.
        if app.buttons["comecar"].waitForExistence(timeout: 10) {
            capture("Boas-vindas")
            if visit(app.buttons["entrar-conta"]) { capture("Entrar na conta"); dismiss("Fechar") }
            tap(app.buttons["comecar"], "comecar")
        }
        // Onboarding: uma captura por etapa.
        XCTAssertTrue(app.textFields["nome"].waitForExistence(timeout: 10))
        capture("Onboarding · Nome")
        type("nome", "Arthur")
        next("Confirmar")
        capture("Onboarding · IA")
        tap(app.buttons["later"], "IA depois")
        type("Idade", "19"); type("Altura", "178"); type("Peso", "72")
        tap(app.buttons["chip.Masculino"])
        app.swipeDown()
        capture("Onboarding · Corpo")
        next()
        tap(app.buttons["option.Moderado (3–5 treinos/sem)"]); capture("Onboarding · Atividade"); next()
        tap(app.buttons["option.Ganhar massa muscular"]); capture("Onboarding · Objetivo"); next()
        XCTAssertTrue(app.staticTexts["1.743"].waitForExistence(timeout: 6), "TMB Mifflin–St Jeor")
        Thread.sleep(forTimeInterval: 1.5)
        capture("Onboarding · Gasto calórico")
        next("Usar essa meta")
        capture("Onboarding · Seção concluída")
        next("Vamos lá")
        tap(app.buttons["split.ppl"]); capture("Onboarding · Divisão de treino"); next()
        capture("Onboarding · Dias de treino"); next()
        next("Vamos lá")
        capture("Onboarding · Sono"); next()
        capture("Onboarding · Refeições"); next()
        // Conversa da rotina (estilo WhatsApp)
        say("chip.Bora")
        say("chip.Negócio próprio ou projeto"); say("send")
        say("skip")                                   // como é o trabalho
        say("chip.Conseguir clientes"); say("send")
        say("chip.Estudo por conta (código, vídeos, cursos)"); say("send")
        capture("Onboarding · Conversa da rotina")
        say("skip")                                   // o que estuda
        say("skip")                                   // o que já faz
        say("chip.Ler"); say("chip.Correr"); say("send")
        say("skip")                                   // fim de semana
        say("skip")                                   // relações
        say("chip.Juntar reserva"); say("send")
        say("chip.Café (limite)"); say("chip.Água"); say("send")
        XCTAssertTrue(app.staticTexts["Sua semana"].waitForExistence(timeout: 10), "revisão da rotina")
        capture("Onboarding · Rotina montada")
        next()
        next("Vamos lá")
        capture("Onboarding · Notas das áreas"); next()
        capture("Onboarding · Fotos"); next()
        capture("Onboarding · Permissões"); next()
        capture("Onboarding · Plano")
        app.swipeUp(); capture("Onboarding · Plano (fim)")
        next("Começar a usar")

        let coffee = app.buttons["Adicionar Café"]
        XCTAssertTrue(coffee.waitForExistence(timeout: 10))
        Thread.sleep(forTimeInterval: 1.5) // transição do onboarding para as abas
        coffee.tap()
        if !app.staticTexts["1/4 porções"].waitForExistence(timeout: 6) {
            print("MDL_TREE_BEGIN\n" + app.debugDescription + "\nMDL_TREE_END")
            XCTFail("registro do café")
        }
        app.terminate()
        app.launch()
        XCTAssertTrue(app.staticTexts["1/4 porções"].waitForExistence(timeout: 10))
        capture("Hoje")
        app.swipeUp(); capture("Hoje (rolado)"); app.swipeDown()

        tab("Treino")
        XCTAssertTrue(app.navigationBars["Treino"].waitForExistence(timeout: 6))
        capture("Treino · Rotinas")
        app.swipeUp(); capture("Treino · Mapa muscular"); app.swipeDown()
        tap(app.buttons["Iniciar treino"].firstMatch, "Treinar agora")
        tap(app.buttons["Marcar série 1"].firstMatch, "Marcar série")
        capture("Treino · Em andamento")
        tap(app.buttons["Finalizar"])
        capture("Treino · Treino curto")
        tap(app.buttons["Salvar mesmo assim"], "pergunta de treino curto")
        XCTAssertTrue(app.staticTexts["Treino concluído"].waitForExistence(timeout: 6))
        capture("Treino · Resumo")
        tap(app.buttons["Fechar"])

        tab("Nutrição")
        XCTAssertTrue(app.staticTexts["de 2.370 kcal"].waitForExistence(timeout: 6), "meta calórica do onboarding")
        capture("Nutrição · Hoje")
        // Busca de alimentos (TACO): "arroz" → colher de sopa → adicionar.
        tap(app.buttons["Adicionar refeição"].firstMatch, "Adicionar refeição")
        type("busca-alimento", "arroz")
        capture("Nutrição · Busca")
        tap(app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'Arroz, tipo 1, cozido'")).firstMatch, "resultado arroz")
        tap(app.buttons["chip.colher de sopa (25 g)"], "medida colher")
        capture("Nutrição · Quantidade")
        tap(app.buttons["adicionar-porcao"], "adicionar")
        XCTAssertTrue(app.staticTexts["32 kcal"].waitForExistence(timeout: 6), "almoço com 1 colher de arroz (32 kcal)")
        capture("Nutrição · Depois de adicionar")
        tab("Agenda")
        XCTAssertTrue(app.navigationBars["Agenda"].waitForExistence(timeout: 6))
        capture("Agenda")
        tab("Início")
        tap(app.buttons["Grupo e ranking"], "grupo")
        XCTAssertTrue(app.navigationBars["Grupo"].waitForExistence(timeout: 6))
        capture("Grupo")
        dismiss("Fechar")
        tour()
        // O Leo sozinho, grande: no fundo do app e num fundo magenta (para recortar).
        for (arg, name) in [("-mdl-mascot", "Leo · Mascote"), ("-mdl-mascot-key", "Leo · Mascote (recorte)")] {
            app.terminate()
            app.launchArguments = ["-mdl-ui-testing", arg]
            app.launch()
            Thread.sleep(forTimeInterval: 2)
            capture(name)
        }
    }

    /// Abas da barra nativa (Início, Agenda, Treino, Nutrição).
    func tab(_ title: String) {
        let b = app.tabBars.buttons[title]
        if b.waitForExistence(timeout: 6) { b.tap() } else if app.buttons[title].exists { app.buttons[title].firstMatch.tap() }
    }

    /// Passeio pelas telas internas só para capturas (não falha se algo não abrir).
    func tour() {
        tab("Início")
        capture("Hoje")
        let leo = app.tabBars.buttons.element(boundBy: 2)
        if leo.waitForExistence(timeout: 4) {
            leo.tap()
            Thread.sleep(forTimeInterval: 1.5)
            capture("Leo · Conversa")
            dismiss("Fechar")
        }
        tab("Agenda")
        if visit(app.buttons["Semana"]) { capture("Agenda · Semana") }
        if visit(app.buttons["Mês"]) { capture("Agenda · Mês") }
        tab("Nutrição")
        if visit(app.buttons["Plano"]) { capture("Nutrição · Plano") }
        if visit(app.buttons["Histórico"]) { capture("Nutrição · Histórico") }
        if visit(app.buttons["Adicionar refeição"]) { capture("Nutrição · Adicionar refeição"); dismiss("Cancelar"); app.swipeDown(velocity: .fast) }
        tab("Treino")
        if visit(app.buttons["Trocar divisão"]) { capture("Treino · Escolher divisão"); dismiss("Cancelar") }
        if visit(app.buttons["Nova rotina"]) {
            capture("Treino · Nova rotina")
            if visit(app.buttons["Adicionar exercícios"]) { Thread.sleep(forTimeInterval: 2); capture("Treino · Buscar exercícios"); dismiss("Cancelar") }
            dismiss("Cancelar")
        }
        tab("Início")
        if visit(app.buttons["Evolução"]) { capture("Evolução"); app.swipeUp(); capture("Evolução (rolado)"); back() }
        if visit(app.buttons["Escolher dia"]) { capture("Hoje · Escolher dia"); app.swipeDown(velocity: .fast) }
        let settings: [(String, String)] = [("Notificações e alarmes", "Configurações · Notificações e alarmes"), ("Inteligência artificial", "Configurações · IA"),
                                             ("Controle digital e foco", "Controle digital"), ("Atualizações", "Configurações · Atualizações"),
                                             ("Meus hábitos", "Configurações · Meus hábitos"), ("Aparência e autocuidado", "Aparência e autocuidado"),
                                             ("Financeiro e carreira", "Financeiro e carreira"), ("Comunicação", "Comunicação"),
                                             ("Progressão de 90 dias", "Progressão de 90 dias"), ("Registrar experiência", "Registrar experiência")]
        for (row, title) in settings {
            tab("Início")
            guard visit(app.buttons["Configurações"]) else { continue }
            if shot < 999, title == settings.first?.1 { capture("Configurações") }
            if visit(app.buttons[row]) { capture(title); back() }
            back()
        }
    }

    private func capture(_ title: String) {
        Thread.sleep(forTimeInterval: 0.9) // espera a animação terminar
        shot += 1
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = String(format: "%03d ", shot) + title
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
