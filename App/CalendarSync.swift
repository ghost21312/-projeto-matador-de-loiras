import SwiftUI
import EventKit

/// Integração com o app Calendário: agenda do MDL num calendário próprio e compromissos do iPhone na Agenda.
enum CalendarSync {
    static let store = EKEventStore()
    static let key = "mdl.calendarID"
    static var authorized: Bool { EKEventStore.authorizationStatus(for: .event) == .fullAccess }

    static func requestAccess() async -> Bool {
        (try? await store.requestFullAccessToEvents()) ?? false
    }

    /// Recria o calendário "MDL" com todas as atividades recorrentes da agenda.
    @discardableResult
    static func sync(_ db: Database) async throws -> Int {
        guard await requestAccess() else { throw NSError(domain: "Calendário", code: 1, userInfo: [NSLocalizedDescriptionKey: "Permita o acesso ao Calendário nos Ajustes do iPhone."]) }
        if let id = UserDefaults.standard.string(forKey: key), let old = store.calendar(withIdentifier: id) { try? store.removeCalendar(old, commit: true) }
        let calendar = EKCalendar(for: .event, eventStore: store)
        calendar.title = "MDL"
        calendar.cgColor = UIColor(red: 0.29, green: 0.75, blue: 0.42, alpha: 1).cgColor
        guard let source = store.defaultCalendarForNewEvents?.source ?? store.sources.first(where: { $0.sourceType == .local || $0.sourceType == .calDAV }) else {
            throw NSError(domain: "Calendário", code: 2, userInfo: [NSLocalizedDescriptionKey: "Nenhuma conta de calendário disponível no iPhone."])
        }
        calendar.source = source
        try store.saveCalendar(calendar, commit: true)
        UserDefaults.standard.set(calendar.calendarIdentifier, forKey: key)
        let cal = Calendar.current
        let today = cal.startOfDay(for: .now)
        var count = 0
        for slot in db.slots {
            let event = EKEvent(eventStore: store)
            event.calendar = calendar
            event.title = slot.title
            if let only = slot.onlyDate {
                guard let start = cal.date(byAdding: .minute, value: slot.start, to: cal.startOfDay(for: only)), start > .now else { continue }
                event.startDate = start
            } else {
                // Primeira ocorrência a partir de hoje.
                guard let first = (0..<7).compactMap({ cal.date(byAdding: .day, value: $0, to: today) }).first(where: { slot.applies($0, calendar: cal) }),
                      let start = cal.date(byAdding: .minute, value: slot.start, to: first) else { continue }
                event.startDate = start
                let days = slot.days.compactMap { EKWeekday(rawValue: $0) }.map { EKRecurrenceDayOfWeek($0) }
                event.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: .weekly, interval: 1, daysOfTheWeek: days, daysOfTheMonth: nil, monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: nil))
            }
            event.endDate = event.startDate.addingTimeInterval(Double(max(5, slot.duration)) * 60)
            try store.save(event, span: .futureEvents, commit: false)
            count += 1
        }
        try store.commit()
        return count
    }

    /// Compromissos do iPhone (fora do calendário Medellin) num dia.
    static func events(on day: Date) -> [EKEvent] {
        guard authorized else { return [] }
        let cal = Calendar.current
        let start = cal.startOfDay(for: day)
        guard let end = cal.date(byAdding: .day, value: 1, to: start) else { return [] }
        let mine = UserDefaults.standard.string(forKey: key)
        let calendars = store.calendars(for: .event).filter { $0.calendarIdentifier != mine }
        guard !calendars.isEmpty else { return [] }
        return store.events(matching: store.predicateForEvents(withStart: start, end: end, calendars: calendars)).sorted { $0.startDate < $1.startDate }
    }
}
