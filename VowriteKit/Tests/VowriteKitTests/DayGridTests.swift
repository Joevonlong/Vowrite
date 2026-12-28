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
    }
}
