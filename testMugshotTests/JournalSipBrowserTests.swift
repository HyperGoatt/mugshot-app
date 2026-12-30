import Foundation
import Testing
@testable import testMugshot

@MainActor
struct JournalSipBrowserTests {
    private func sip(at date: Date, name: String = "Cortado") -> JournalSip {
        let visit = Visit(
            cafeId: UUID(), userId: UUID(), createdAt: date, drinkType: .coffee,
            customDrinkType: name, notes: "Reading by the window", context: .home
        )
        return .local(visit, nil)
    }

    @Test func groupsByLocalDayAcrossMidnightAndSelectsTheLatestSip() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "America/New_York"))
        calendar.firstWeekday = 2
        let date = try #require(calendar.date(from: DateComponents(year: 2024, month: 3, day: 10)))
        let previous = sip(at: date.addingTimeInterval(-1))
        let early = sip(at: date.addingTimeInterval(60))
        let late = sip(at: date.addingTimeInterval(22 * 3600), name: "Pour over")
        let page = JournalCalendarPage(sips: [early, previous, late], month: nil, calendar: calendar)
        #expect(page.offset == 4)
        #expect(page.dates.count == 31)
        #expect(page.byDay[date]?.map(\.id) == [late.id, early.id])
        #expect(page.byDay.count == 2)
        #expect(page.dates[10] == calendar.date(byAdding: .day, value: 1, to: date))
    }

    @Test func skipsEmptyMonthsAndReconcilesARemovedSelection() throws {
        let calendar = Calendar(identifier: .gregorian)
        let first = try #require(calendar.date(from: DateComponents(year: 2024, month: 2, day: 1)))
        let last = try #require(calendar.date(byAdding: .month, value: 14, to: first))
        let entries = [sip(at: first), sip(at: last)]
        let latest = JournalCalendarPage(sips: entries, month: nil, calendar: calendar)
        #expect(latest.previous == first)
        #expect(latest.next == nil)
        let past = JournalCalendarPage(sips: entries, month: first, calendar: calendar)
        #expect(past.dates.count == 29)
        #expect(past.previous == nil)
        #expect(past.next == last)
        let changed = JournalCalendarPage(sips: [entries[1]], month: first, calendar: calendar)
        #expect(changed.month == last)
        #expect(changed.previous == nil)
    }

    @Test func combinesSearchTermsAcrossFieldsWithoutChangingTheCard() {
        let row = sip(at: .now)
        #expect(row.matches("WINDOW   cortado"))
        #expect(!row.matches("window chai"))
        #expect(row.drink == "Cortado")
        #expect(!row.place.contains("window"))
        #expect(JournalTabView.JournalFilter.home.includes(row.context))
        #expect(!JournalTabView.JournalFilter.cafe.includes(row.context))
        #expect(JournalTabView.JournalFilter.recipes.includes(.recipe))
        #expect(JournalTabView.JournalFilter.all.includes(.elsewhere))
    }
}
