import XCTest
@testable import Core

final class CheckInTests: XCTestCase {
    func testDueEveryFifteenDays() {
        var care = Care()
        XCTAssertTrue(care.checkInPending(at: .now))
        let cal = Calendar(identifier: .gregorian)
        let start = cal.date(from: DateComponents(year: 2026, month: 12, day: 1, hour: 10))!
        care.checkIns = [CheckInRecord(date: start, weight: 80)]
        XCTAssertFalse(care.checkInPending(at: cal.date(byAdding: .day, value: 14, to: start)!, calendar: cal))
        XCTAssertTrue(care.checkInPending(at: cal.date(byAdding: .day, value: 15, to: start)!, calendar: cal))
    }
    func testPhotosCountAsFirstCheckIn() {
        var care = Care()
        care.bodyRecords = [BodyRecord(date: .now, photo: "a.jpg", kind: "frente")]
        XCTAssertFalse(care.checkInPending(at: .now))
    }
}
