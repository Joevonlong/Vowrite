// From VowriteMac: cat Sources/Views/HistorySelection.swift Tests/HistorySelectionTests.swift | swift -
import Foundation

private struct Row: Identifiable {
    let id = UUID()
    let text: String
}

private func testFilteredSelection() {
    let records = [Row(text: "apple"), Row(text: "apricot"), Row(text: "pear")]
    let matches = records.filter { $0.text.hasPrefix("ap") }
    let narrow = matches.filter { $0.text == "apple" }
    var selection = HistorySelection()
    selection.selectAll(matches)
    precondition(selection.ids == [records[0].id, records[1].id])
    selection.retainVisible(narrow)
    let targets = selection.targets(in: narrow)
    print("Selected after narrowing: \(selection.ids.count), deletion targets: \(targets.count)")
    precondition(targets.map(\.id) == [records[0].id], "Hidden records must survive")
    precondition(selection.ids == [records[0].id])
    selection.retainVisible(records)
    precondition(selection.ids == [records[0].id], "Clearing search must not restore hidden selections")
    selection.selectAll(records)
    precondition(selection.targets(in: narrow).count == 1, "Protect deletion before view reconciliation")
    let pending = selection.targets(in: matches).map(\.id)
    precondition(selection.confirmedTargets(in: matches, pending: pending).count == pending.count)
    precondition(selection.confirmedTargets(in: narrow, pending: pending).isEmpty)
    precondition(selection.confirmedTargets(in: Array(records.suffix(2)), pending: pending).isEmpty)
    selection.retainVisible([Row]())
    precondition(selection.ids.isEmpty)
    print("History selection passed")
}

testFilteredSelection()
