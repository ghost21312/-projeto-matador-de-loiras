import XCTest
@testable import Core
final class ScoreTests: XCTestCase {
    let date = Date(timeIntervalSince1970: 1750000000)
    func testWeightedPartialAndLimit() {
        let a = Habit(name:"A",symbol:"",unit:"",goal:2,area:2,weight:2)
        let b = Habit(name:"B",symbol:"",unit:"",goal:1,area:1)
        var d = Day(plan:[a,b,Seeds.habits.first{$0.limit}!])
        d.entries.append(Entry(habit:a.id,time:date))
        XCTAssertEqual(d.earned,1)
        XCTAssertEqual(d.possible,3)
        d.reduced = true
        XCTAssertEqual(d.earned,2)
        d.entries.removeLast()
        XCTAssertEqual(d.earned,0)
    }
    func testRestAndSnapshots() throws {
        var db = Database()
        db.first = date
        db.habits = []
        XCTAssertNil(db.consistency(7,ending:date))
        db.snapshot(through:date)
        db.habits = Seeds.habits
        XCTAssertTrue(db.day(date).plan.isEmpty)
        XCTAssertTrue(db.day(date.addingTimeInterval(-86400)).plan.isEmpty)
        let copy = try JSONDecoder().decode(Database.self,from:JSONEncoder().encode(db))
        XCTAssertEqual(copy.days.count,1)
    }
    func testAreasIndependent() {
        XCTAssertEqual(Database.smooth([4,2],[8,0])[0],5.2,accuracy:0.000001)
        XCTAssertEqual(Database.smooth([4,2],[8,0])[1],1.4,accuracy:0.000001)
        XCTAssertEqual(Database.smooth([4],[11]),[4])
        XCTAssertEqual(Database.smooth([4],[]),[4])
    }
    func testOvernightCivilKeys() {
        var cal = Calendar(identifier:.gregorian)
        cal.timeZone = TimeZone(secondsFromGMT:0)!
        XCTAssertNotEqual(Database.key(date,cal),Database.key(date.addingTimeInterval(86400),cal))
    }
    func testAgenda() {
        for s in Seeds.slots { XCTAssertFalse(Seeds.slots.contains(where:s.overlaps)) }
    }
}
extension ScoreTests {
    func testHairCycle() {
        var care=Care()
        XCTAssertEqual(care.next(date),date)
        care.visits.append(.init(date:date,trim:false))
        let trim=Calendar.current.date(byAdding:.day,value:14,to:date)!
        XCTAssertEqual(care.next(date),trim)
        care.visits.append(.init(date:trim,trim:true))
        XCTAssertEqual(care.next(date),Calendar.current.date(byAdding:.day,value:29,to:date))
    }
    func testSevenDayWindow() {
        var db=Database()
        let cal=Calendar.current
        db.first=cal.date(byAdding:.day,value:-10,to:date)
        let h=Habit(name:"Leitura",symbol:"book",unit:"páginas",goal:1,area:2)
        db.habits=[h];db.snapshot(through:date)
        let key=Database.key(date,cal)
        db.days[key]?.entries=[Entry(habit:h.id,time:date,quantity:3)]
        XCTAssertEqual(db.consistency(7,ending:date)!,1.0/7,accuracy:0.0001)
        XCTAssertEqual(db.consistency(90,ending:date)!,1.0/11,accuracy:0.0001)
    }
}
extension ScoreTests {
    func testProgressionDependsOnRecoveryAndWeek() {
        var p=Progression()
        XCTAssertNil(p.suggested(day:7,consistency:1,now:date))
        XCTAssertNil(p.suggested(day:12,consistency:0.79,now:date))
        XCTAssertEqual(p.suggested(day:8,consistency:0.8,now:date),1)
        p.recovered=false
        XCTAssertNil(p.suggested(day:35,consistency:1,now:date))
        p.recovered=true
        p.postponedUntil=date.addingTimeInterval(3600)
        XCTAssertNil(p.suggested(day:15,consistency:1,now:date))
    }
    func testSalesAndIncomeAreIndependent(){
        var ledger=Ledger()
        ledger.opening=10
        ledger.entries=[LedgerEntry(kind:"Proposta",amount:100),LedgerEntry(kind:"Receita",amount:20),LedgerEntry(kind:"Despesa",amount:5)]
        XCTAssertEqual(ledger.balance,25)
    }
    func testFocusCapsElapsedTime(){
        var s=FocusSession(start:date,minutes:5)
        XCTAssertEqual(s.elapsed(at:date.addingTimeInterval(400)),300)
        s.stopped=date.addingTimeInterval(18)
        XCTAssertEqual(s.elapsed(at:date.addingTimeInterval(400)),18)
        XCTAssertFalse(s.active(at:date.addingTimeInterval(20)))
    }
}
extension ScoreTests{
    func testNutritionEstimateRequiresSufficientInputs(){
        XCTAssertNil(NutritionTarget.estimate(age:19,height:0,weight:75,coefficient:5,activity:1.2))
        XCTAssertNil(NutritionTarget.estimate(age:19,height:180,weight:75,coefficient:0,activity:1.2))
        XCTAssertEqual(NutritionTarget.estimate(age:30,height:180,weight:75,coefficient:5,activity:1.2),2076)
    }
}
extension ScoreTests{
    func testSpecificDateConflictAndDifferentWeek(){
        var a=Slot(title:"A",start:600,duration:30,days:[1,2,3,4,5,6,7]);a.onlyDate=date
        var b=Slot(title:"B",start:610,duration:10,days:a.days)
        XCTAssertTrue(a.overlaps(b))
        b.onlyDate=Calendar.current.date(byAdding:.day,value:7,to:date)
        XCTAssertFalse(a.overlaps(b))
    }
}
extension ScoreTests {
    func testEveryWeekdayHasWakeAndSleep() {
        for weekday in 1...7 {
            let titles=Seeds.slots.filter{$0.days.contains(weekday)}.map(\.title)
            XCTAssertTrue(titles.contains("Água e cama"),"dia \(weekday) sem horário de acordar")
            XCTAssertTrue(titles.contains("Dormir"),"dia \(weekday) sem horário de dormir")
        }
        for s in Seeds.slots { XCTAssertLessThanOrEqual(s.start+s.duration,1440) }
    }
}
