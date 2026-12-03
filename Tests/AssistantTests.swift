import XCTest
@testable import Core

final class AssistantTests: XCTestCase {
    func testDecodeRoutineProposalAndApply() throws {
        let json = """
        {"reply":"Montei!","proposal":{"type":"routine","title":"Corrida diária","blocks":[{"title":"Corrida","start":390,"duration":60,"days":[],"alarm":true,"emoji":"🏃"},{"title":"x","start":5000,"duration":10,"days":[1]}]}}
        """
        let r = try JSONDecoder().decode(AssistantReply.self, from: Data(json.utf8))
        XCTAssertEqual(r.proposal?.blocks?.count, 1)
        XCTAssertEqual(r.proposal?.blocks?.first?.days, Array(1...7))
        var a = LifePlanAnswers(); a.wake = 360; a.sleep = 22 * 60
        a.activities = [PlanBlock(title: "corrida", start: 400, duration: 30, days: [2])]
        let out = Assistant.apply(r.proposal!, to: a)
        XCTAssertEqual(out.activities.count, 1)
        XCTAssertEqual(out.activities[0].start, 390)
        XCTAssertNil(try JSONDecoder().decode(AssistantReply.self, from: Data(#"{"reply":"Que horas?","proposal":{"type":"routine","blocks":[]}}"#.utf8)).proposal)
    }
    func testWorkoutMatchesDatabase() {
        let db = [ExerciseInfo(id: "Incline_Dumbbell_Press", n: "Incline Dumbbell Press", pt: "Supino inclinado com halteres", p: ["chest"], s: [], e: "", c: "", i: 0),
                  ExerciseInfo(id: "Barbell_Curl", n: "Barbell Curl", pt: "Rosca direta", p: ["biceps"], s: [], e: "", c: "", i: 0)]
        let p = AssistantProposal(type: "workout", title: "PPL do Theo", routines: [AssistantRoutine(name: "Push", detail: nil, exercises: [
            AssistantExercise(name: "Supino inclinado", en: "Incline Dumbbell Press", group: "Peito", sets: 3, reps: 12, weight: 14, rest: 90),
            AssistantExercise(name: "Exercício inventado", en: "Zzz Qqq", group: "Peito", sets: 4, reps: 10)])])
        let r = Assistant.routines(p, db: db)
        XCTAssertEqual(r[0].exercises[0].exercise, "Incline_Dumbbell_Press")
        XCTAssertEqual(r[0].exercises[0].sets.first?.weight, 14)
        XCTAssertTrue(r[0].exercises[1].exercise.hasPrefix("custom:"))
        XCTAssertEqual(r[0].exercises[1].sets.count, 4)
    }

    func testRemoveAndEditProposalsSurvive() throws {
        let raw = #"{"reply":"ok","proposal":{"type":"remove","remove":["Teste"]}}"#
        XCTAssertEqual(try JSONDecoder().decode(AssistantReply.self, from: Data(raw.utf8)).proposal?.remove, ["Teste"])
        let edit = #"{"reply":"ok","proposal":{"type":"edit","ops":[{"op":"edit_block","target":"Academia","start":930,"days":[]}]}}"#
        let p = try JSONDecoder().decode(AssistantReply.self, from: Data(edit.utf8)).proposal
        XCTAssertEqual(p?.ops?.first?.start, 930)
        XCTAssertNil(p?.ops?.first?.days)
    }

    func testOneOffBlockKeepsDate() throws {
        let raw = #"{"reply":"ok","proposal":{"type":"routine","blocks":[{"title":"Cortar cabelo","start":975,"duration":40,"days":[],"date":"2026-12-02"}]}}"#
        let b = try JSONDecoder().decode(AssistantReply.self, from: Data(raw.utf8)).proposal?.blocks?.first
        XCTAssertEqual(b?.date, "2026-12-02")
        XCTAssertEqual(b?.days.count, 1)
        XCTAssertNotNil(b?.oneOffDate)
    }

    func testCheckInFeelingDecodesAndClamps() throws {
        let json = #"{"reply":"Valeu por contar!","proposal":null,"feeling":{"mood":7,"energy":2,"motivation":null,"summary":"Cansado mas firme","struggle":""}}"#
        let r = try JSONDecoder().decode(AssistantReply.self, from: Data(json.utf8))
        let c = try XCTUnwrap(r.feeling).record()
        XCTAssertEqual(c.mood, 5)
        XCTAssertEqual(c.energy, 2)
        XCTAssertNil(c.motivation)
        XCTAssertNil(c.struggle)
        XCTAssertEqual(c.summary, "Cansado mas firme")
        let plain = try JSONDecoder().decode(AssistantReply.self, from: Data(#"{"reply":"oi"}"#.utf8))
        XCTAssertNil(plain.feeling)
    }

    func testWeeklyHabitSurvivesMalformedBlocks() throws {
        let json = #"{"reply":"Bora!","proposal":{"type":"routine","blocks":[{"title":"Sair com amigos","days":[1,2,3,4,5,6,7],"perWeek":1},{"title":"Corrida","start":"6:30","days":[2,4]}],"habits":[{"name":"Ler","perWeek":3},{"name":"Água","goal":8,"unit":"copos"}]}}"#
        let r = try JSONDecoder().decode(AssistantReply.self, from: Data(json.utf8))
        let p = try XCTUnwrap(r.proposal)
        XCTAssertEqual(p.blocks?.map(\.title), ["Corrida"])
        XCTAssertEqual(p.blocks?.first?.start, 390)
        let friends = try XCTUnwrap(p.habits?.first { $0.name == "Sair com amigos" })
        XCTAssertEqual(friends.perWeek, 1)
        XCTAssertEqual(p.habits?.first { $0.name == "Ler" }?.perWeek, 3)
        XCTAssertNil(p.habits?.first { $0.name == "Água" }?.perWeek)
        XCTAssertTrue(Assistant.claimsChange("Prontinho, adicionei sair com amigos 1x por semana!"))
        XCTAssertFalse(Assistant.claimsChange("Que horas você quer correr?"))
    }

    func testWeeklyHabitScoresOnlyWhenDoneAndHidesAfterGoal() throws {
        var db = Database()
        let h = Habit(name: "Sair com amigos", symbol: "person.3.fill", unit: "vez", goal: 1, area: 4, perWeek: 1)
        db.habits = [h]
        var cal = Calendar(identifier: .gregorian); cal.firstWeekday = 1
        let mon = cal.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 12))!
        let wed = cal.date(byAdding: .day, value: 2, to: mon)!
        var day = Day(plan: [h])
        XCTAssertTrue(day.scored.isEmpty)               // não fazer hoje não tira ponto
        XCTAssertTrue(db.visible(h, on: mon, calendar: cal))
        day.entries.append(Entry(habit: h.id, time: mon, quantity: 1))
        XCTAssertEqual(day.scored.count, 1)             // fez: conta
        db.days[Database.key(mon, cal)] = day
        XCTAssertEqual(db.weekCount(h, on: wed, calendar: cal), 1)
        XCTAssertFalse(db.visible(h, on: wed, calendar: cal))   // meta da semana batida: some nos outros dias
        XCTAssertTrue(db.visible(h, on: mon, calendar: cal))
    }

    func testTimesAsTextKeepWhatThePersonSaid() throws {
        let json = #"{"reply":"Academia às 14:30","proposal":{"type":"edit","ops":[{"op":"edit_block","target":"Academia","start":"14:30"}],"blocks":[{"title":"Inglês","start":"19h","duration":45,"days":[2,4]}]}}"#
        let p = try XCTUnwrap(try JSONDecoder().decode(AssistantReply.self, from: Data(json.utf8)).proposal)
        XCTAssertEqual(p.ops?.first?.start, 870)
        XCTAssertEqual(p.blocks?.first?.start, 1140)
        XCTAssertEqual(ClockText.minutes("06:00"), 360)
        XCTAssertEqual(ClockText.minutes("14h30"), 870)
        XCTAssertEqual(ClockText.minutes("870"), 870)
        XCTAssertNil(ClockText.minutes("25:00"))
        // Minutos (formato antigo) continuam valendo.
        let old = #"{"reply":"ok","proposal":{"type":"edit","ops":[{"op":"set_wake","start":360}]}}"#
        XCTAssertEqual(try JSONDecoder().decode(AssistantReply.self, from: Data(old.utf8)).proposal?.ops?.first?.start, 360)
        XCTAssertFalse(Assistant.system.contains("930"))
    }

    func testNewOpsDecode() throws {
        let json = #"{"reply":"ok","proposal":{"type":"edit","ops":[{"op":"set_profile","target":"peso","value":"81,5"},{"op":"log_meal","meal":{"name":"Arroz","group":"Almoço","grams":150,"kcal":128,"protein":2.5,"carbs":28,"fat":0.2}},{"op":"invite","people":["Theo"],"start":"07:00","place":"Praia"},{"op":"set_reminder","target":"Academia","lead":20}]}}"#
        let ops = try XCTUnwrap(try JSONDecoder().decode(AssistantReply.self, from: Data(json.utf8)).proposal?.ops)
        XCTAssertEqual(ops.count, 4)
        XCTAssertEqual(ops[0].value, 81.5)
        XCTAssertEqual(ops[1].meal?.grams, 150)
        XCTAssertEqual(ops[2].people, ["Theo"]); XCTAssertEqual(ops[2].start, 420)
        XCTAssertEqual(ops[3].lead, 20)
        XCTAssertTrue(Assistant.system.contains("log_meal"))
    }
}
