import SwiftUI
import XCTest
@testable import VowriteKit

final class DayGridTests: XCTestCase {
    #if os(macOS)
    func testMacWeekColumnsAndNavigation() {
        XCTAssertEqual(MacGrid.weeks(532), 21)
        for width in 300...800 {
            let columns = MacGrid.weeks(CGFloat(width)) + 1
            XCTAssertLessThanOrEqual(CGFloat(columns) * MacGrid.pitch, CGFloat(width))
        }
        XCTAssertEqual(MacGrid.steps, [.leftArrow: -7, .rightArrow: 7, .upArrow: -1, .downArrow: 1])
    }
    #endif

    func testFixedScaleExcludesEmptyDays() {
        let scale = DayScale(Array(1...13) + [0, 0, 0])
        XCTAssertEqual([0, 1, 499, 500, 999, 1000, 1499, 1500].map(scale.level), [0, 1, 1, 2, 2, 3, 3, 4])
    }

    func testFourteenActiveDaysUseSortedQuartilesIncludingTies() {
        let scale = DayScale(Array((0...14).reversed()))
        XCTAssertEqual(scale.cuts, [4, 8, 11])
        XCTAssertEqual([0, 3, 4, 8, 11].map(scale.level), [0, 1, 2, 3, 4])
        XCTAssertEqual(DayScale(Array(repeating: 3, count: 14)).level(3), 4)
    }

    func testWeeksAndMonthSelection() throws {
        let calendar = Calendar(identifier: .gregorian)
        let now = try XCTUnwrap(calendar.date(from: DateComponents(year: 2027, month: 1, day: 2)))
        let days = GridDays(startDay: 20261025, now: now)
        XCTAssertEqual(StatsSnapshot.day(days.monday), 20261019)
        XCTAssertEqual(days.week(days.adding(1, to: days.start)), 1)
        XCTAssertEqual(days.months.map { StatsSnapshot.day(days.selection(for: $0)) },
                       [20270102, 20261201, 20261101, 20261025])
        let fresh = GridDays(startDay: nil, now: now)
        XCTAssertEqual(fresh.start, fresh.today)
        XCTAssertEqual(fresh.week(fresh.today), 0)
        XCTAssertEqual(fresh.columns(visible: 7), -6...0)
        XCTAssertEqual(days.columns(visible: 7), 0...10)
    }

    func testTodayEndsGridAcrossClockChangesAndNewYear() throws {
        let calendar = Calendar(identifier: .gregorian)
        for (start, end, monday) in [(20260323, 20260329, 20260323), (20261019, 20261025, 20261019),
                                     (20261019, 20261026, 20261026), (20261228, 20270104, 20270104)] {
            let now = try XCTUnwrap(calendar.date(from: DateComponents(year: end / 10000, month: end / 100 % 100, day: end % 100)))
            let days = GridDays(startDay: start, now: now)
            for visible in [7, 12, 21] {
                let columns = days.columns(visible: visible)
                XCTAssertEqual(columns.count, visible)
                XCTAssertEqual(days.rows(in: columns.upperBound), end == monday ? 1 : 7)
                XCTAssertEqual(days.rows(in: columns.upperBound - 1), 7)
                XCTAssertEqual(StatsSnapshot.day(days.adding(columns.upperBound * 7, to: days.monday)), monday)
                XCTAssertEqual(days.week(days.today), start == monday ? 0 : 1)
            }
        }
    }

    func testScrollTargetKeepsSelectionVisibleAndReturnsToToday() throws {
        let now = try XCTUnwrap(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2027, month: 1, day: 4)))
        let days = GridDays(startDay: 20260601, now: now)
        for visible in [7, 12, 21] {
            XCTAssertEqual(days.trailingWeek(for: days.start, visible: visible), visible - 1)
            XCTAssertEqual(days.trailingWeek(for: days.today, visible: visible), 31)
            XCTAssertEqual(days.trailingWeek(for: days.adding(-7, to: days.today), visible: visible), 31)
        }
    }

    func testMonthHeadersSkipShortLeadingAndTrailingSpans() throws {
        let now = try XCTUnwrap(Calendar(identifier: .gregorian).date(from: DateComponents(year: 2027, month: 1, day: 4)))
        let days = GridDays(startDay: nil, now: now)
        let columns = days.columns(visible: 7) // Nov 23, Nov 30, Dec 7 ... Jan 4
        XCTAssertEqual(columns.filter { days.labelsMonth(at: $0, in: columns) }, [-4])
        let history = GridDays(startDay: 20260601, now: now)
        let viewport = 19...30 // Oct 12 through Dec 28
        XCTAssertEqual(viewport.filter { history.labelsMonth(at: $0, in: viewport) }, [19, 22, 27])
    }
}
