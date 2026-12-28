import Foundation
import XCTest
@testable import VowriteMac

private struct Row: Identifiable {
    let id = UUID()
    let text: String
}

final class HistorySelectionTests: XCTestCase {
    func testFilteredSelection() {
        let records = [Row(text: "apple"), Row(text: "apricot"), Row(text: "pear")]
        let matches = records.filter { $0.text.hasPrefix("ap") }
        let narrow = matches.filter { $0.text == "apple" }
        var selection = HistorySelection()
        selection.selectAll(matches)
        XCTAssertEqual(selection.ids, [records[0].id, records[1].id])
        selection.retainVisible(narrow)
        let targets = selection.targets(in: narrow)
        XCTAssertEqual(targets.map(\.id), [records[0].id], "Hidden records must survive")
        XCTAssertEqual(selection.ids, [records[0].id])
        selection.retainVisible(records)
        XCTAssertEqual(selection.ids, [records[0].id], "Clearing search must not restore hidden selections")
        selection.selectAll(records)
        XCTAssertEqual(selection.targets(in: narrow).count, 1, "Protect deletion before view reconciliation")
        let pending = selection.targets(in: matches).map(\.id)
        XCTAssertEqual(selection.confirmedTargets(in: matches, pending: pending).count, pending.count)
        XCTAssertTrue(selection.confirmedTargets(in: narrow, pending: pending).isEmpty)
        XCTAssertTrue(selection.confirmedTargets(in: Array(records.suffix(2)), pending: pending).isEmpty)
        selection.retainVisible([Row]())
        XCTAssertTrue(selection.ids.isEmpty)
    }
}
