import SwiftData
import XCTest
@testable import VowriteKit

final class HistoryBrowserTests: XCTestCase {
    func testDayTitleIncludesYearOnlyOutsideCurrentYear() throws {
        let calendar = Calendar(identifier: .gregorian)
        let record = DictationRecord(rawTranscript: "a", polishedText: "b", duration: 1, detectedLanguage: nil)
        let year = calendar.component(.year, from: record.createdAt)
        XCTAssertFalse(HistoryEntry(record).dayTitle.contains(String(year)))
        record.createdAt = try XCTUnwrap(calendar.date(byAdding: .year, value: -1, to: record.createdAt))
        XCTAssertTrue(HistoryEntry(record).dayTitle.contains(String(year - 1)))
    }

    @MainActor func testVisibleDeletionAndSearch() async throws {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        let store = try ModelContainer(for: DictationRecord.self, configurations: config)
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let now = Date()
        for index in 0..<5 {
            let item = DictationRecord(rawTranscript: index == 0 ? "Ocean" : "raw", polishedText: index == 4 ? "ocean" : "result",
                                       duration: 2, detectedLanguage: nil)
            item.createdAt = Calendar.current.date(byAdding: .day, value: index == 4 ? -1 : 0, to: now)!
            store.mainContext.insert(item)
        }
        try store.mainContext.save()
        let groups = try await HistoryFilter().load(store)
        XCTAssertEqual(groups.map(\.count), [4, 1])
        let results = try await HistoryFilter(query: "ocean").load(store)
        XCTAssertEqual(results.map(\.count), [1, 1])
        let visible = Set(groups[0].prefix(3).map(\.id))
        let start = groups[0][0].day
        func remove(_ ids: Set<UUID>) throws -> Bool {
            try HistoryFilter.remove(ids, visible: visible, container: store, start: start, defaults: defaults)
        }
        XCTAssertFalse(try remove(Set(groups[0].map(\.id))))
        XCTAssertTrue(try remove(visible))
        XCTAssertFalse(try remove(visible))
        let remaining = try await HistoryFilter(day: StatsSnapshot.day(now)).load(store)
        XCTAssertEqual(remaining.first?.map(\.id), [groups[0][3].id])
        XCTAssertEqual(defaults.dictionary(forKey: HistoryFilter.deletionKey) as? [String: Int], [String(StatsSnapshot.day(now)): 3])
    }
}

extension HistoryBrowserTests {
    @MainActor func testDeletedTranslationDetachesBeforeRetry() throws {
        let store = try ModelContainer(for: DictationRecord.self, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = store.mainContext
        let failed = DictationRecord(rawTranscript: "source", polishedText: "source", duration: 1, detectedLanguage: nil)
        context.insert(failed)
        try context.save()
        let id = failed.id
        XCTAssertTrue(try HistoryFilter.remove([id], visible: [id], container: store, start: nil))
        XCTAssertTrue(failed.modelContext == nil || failed.isDeleted, "Engine still holds a live record")
        XCTAssertEqual(try ModelContext(store).fetchCount(FetchDescriptor<DictationRecord>()), 0)
    }
}
