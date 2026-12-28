import SQLite3
import SwiftData
import XCTest
@testable import VowriteKit

final class DictationStatsTests: XCTestCase {
    private let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)

    override func tearDown() {
        try? FileManager.default.removeItem(at: directory)
        super.tearDown()
    }

    func testCounting() {
        for (text, expected) in [
            ("春雨落下。", 4), ("Fresh bread, please!", 3), ("Grüne Bäume blühen.", 3),
            ("ネコが眠る。", 5), ("今天meet Anna，明日OK！", 7), ("コーヒー・茶", 5),
            ("！。，— …?!\n", 0), ("", 0), ("\t　 ", 0), ("𠮷野家", 3)
        ] {
            XCTAssertEqual(DictationStats.wordCount(text), expected, text)
        }
    }

    func testMidnightTravelAndDuplicateAfterRestart() throws {
        let utc = try XCTUnwrap(TimeZone(secondsFromGMT: 0))
        let west = try XCTUnwrap(TimeZone(secondsFromGMT: -3600))
        let end = try XCTUnwrap(ISO8601DateFormatter().date(from: "2026-03-01T00:00:02Z"))
        let before = StatsSnapshot.day(end.addingTimeInterval(-5), zone: utc)
        let after = StatsSnapshot.day(end, zone: utc)
        XCTAssertEqual(before, 20260228)
        XCTAssertEqual(after, 20260301)
        let stamp = RecordingStamp(day: after)
        let writer = DictationStats(directory: directory)
        writer.refresh()
        writer.record(RecordingStamp(day: before), text: "昨日", duration: 1.5)
        writer.record(stamp, text: "Hallo Welt", duration: 5)
        writer.flush()
        let reopened = DictationStats(directory: directory)
        reopened.record(RecordingStamp(id: stamp.id, day: StatsSnapshot.day(end, zone: west)),
                        text: "Duplicate", duration: 5)
        reopened.flush()
        let snapshot = reopened.latest
        XCTAssertEqual(snapshot.startDay, writer.latest.startDay)
        XCTAssertEqual(snapshot.day(before).seconds, 1.5)
        XCTAssertEqual(snapshot.day(after).seconds, 5)
        XCTAssertEqual(snapshot.day(20260302).words, 0)
        XCTAssertEqual(snapshot.days(in: before...after).count, 2)
        XCTAssertEqual(snapshot.month(containing: 20260320).dictations, 1)
        XCTAssertEqual(snapshot.total.words, 4)
        XCTAssertEqual(snapshot.total.dictations, 2)
        XCTAssertEqual(snapshot.total.seconds, 6.5)
    }

    func testTwoWritersShareReceipts() {
        let app = DictationStats(directory: directory)
        let keyboard = DictationStats(directory: directory)
        for _ in 0..<12 {
            let stamp = RecordingStamp()
            app.record(stamp, text: "一", duration: 2)
            keyboard.record(stamp, text: "一", duration: 2)
        }
        keyboard.flush()
        app.refresh()
        app.flush()
        XCTAssertEqual(app.latest.total.dictations, 12)
        XCTAssertEqual(app.latest.total.seconds, 24)
    }

    func testExpiryBeforeCommitRollsBackDailyRowAndReceipt() {
        let stamp = RecordingStamp()
        let expired = expectation(description: "Expire after SQLite has updated both tables")
        let writer = DictationStats(directory: directory) { lifetime in
            lifetime.cancel()
            expired.fulfill()
        }
        let reader = DictationStats(directory: directory)
        reader.refresh()
        reader.flush()
        writer.record(stamp, text: "晚风", duration: 3)
        writer.flush()
        wait(for: [expired], timeout: 1)
        reader.refresh()
        reader.flush()
        XCTAssertEqual(reader.latest.total.dictations, 0)
        XCTAssertEqual(reader.latest.total.words, 0)
        XCTAssertEqual(reader.latest.total.seconds, 0)
        for _ in 0..<2 { reader.record(stamp, text: "晚风", duration: 3) }
        reader.flush()
        XCTAssertEqual(reader.latest.total.dictations, 1)
        XCTAssertEqual(reader.latest.total.words, 2)
        XCTAssertEqual(reader.latest.total.seconds, 3)
    }

    func testFailedDailyWriteRollsBackReceipt() throws {
        let stats = DictationStats(directory: directory)
        stats.refresh()
        stats.flush()
        var db: OpaquePointer?
        XCTAssertEqual(sqlite3_open(directory.appendingPathComponent("stats.sqlite").path, &db), SQLITE_OK)
        defer { sqlite3_close(db) }
        let sql = "CREATE TRIGGER fail BEFORE INSERT ON daily BEGIN SELECT RAISE(FAIL,'test'); END;"
        XCTAssertEqual(sqlite3_exec(db, sql, nil, nil, nil), SQLITE_OK)
        let stamp = RecordingStamp()
        stats.record(stamp, text: "Testing", duration: 1)
        stats.flush()
        XCTAssertEqual(stats.latest.total.dictations, 0)
        XCTAssertEqual(sqlite3_exec(db, "DROP TRIGGER fail", nil, nil, nil), SQLITE_OK)
        for _ in 0..<2 { stats.record(stamp, text: "Testing", duration: 1) }
        stats.flush()
        XCTAssertEqual(stats.latest.total.dictations, 1)
    }

    @MainActor func testWordFrequencyAcrossBatches() async throws {
        let container = try ModelContainer(for: DictationRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        for _ in 0..<260 {
            container.mainContext.insert(DictationRecord(rawTranscript: "Wolken und Regen, Wolken.",
                polishedText: "Clouds", duration: 1, detectedLanguage: nil))
        }
        try container.mainContext.save()
        let words = try await DictationStats.frequentWords(in: container, limit: 1)
        XCTAssertEqual(words.map(\.word), ["wolken"])
        XCTAssertEqual(words.first?.count, 520)
    }

    @MainActor func testUpgradeKeepsHistoryAndOnlyUsesItForWords() async throws {
        let legacy = VowriteStorage.defaults
        let domain = UserDefaults.argumentDomain
        let original = legacy.volatileDomain(forName: domain)
        defer { legacy.setVolatileDomain(original, forName: domain) }
        legacy.setVolatileDomain(["totalWords": 12345, "totalDictations": 10, "totalDictationTime": 75], forName: domain)
        let container = try ModelContainer(for: DictationRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = container.mainContext
        let old = DictationRecord(rawTranscript: "The lantern and Lantern. 这个 的 了 茶", polishedText: "Edited",
                                  duration: 20, detectedLanguage: nil)
        context.insert(old)
        try context.save()
        let stats = DictationStats(directory: directory)
        stats.refresh()
        stats.flush()
        XCTAssertEqual(stats.latest.startDay, StatsSnapshot.day())
        XCTAssertEqual(stats.latest.total.words, 0)
        XCTAssertEqual(stats.latest.total.dictations, 0)
        XCTAssertEqual(stats.latest.total.seconds, 0)
        let words = try await DictationStats.frequentWords(in: container)
        XCTAssertEqual(words.map(\.word), ["lantern"])
        XCTAssertEqual(words.first?.count, 2)
        XCTAssertEqual(try context.fetch(FetchDescriptor<DictationRecord>()).map(\.id), [old.id])
        XCTAssertEqual(legacy.integer(forKey: "totalWords"), 12345)
    }

    @MainActor func testFillersUseRawContextPerRecord() async throws {
        let container = try ModelContainer(for: DictationRecord.self,
            configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        for text in ["Uh, um, erm, HMM, meeting", "um", "Um, 明天开会", "Wir treffen uns um drei Uhr", "um 9 Uhr"] {
            container.mainContext.insert(DictationRecord(rawTranscript: text, polishedText: "Um sieben Uhr",
                                                         duration: 1, detectedLanguage: nil))
        }
        try container.mainContext.save()
        let words = try await DictationStats.frequentWords(in: container, limit: 50)
        let counts = Dictionary(uniqueKeysWithValues: words.map { ($0.word, $0.count) })
        XCTAssertEqual(counts["um"], 2)
        XCTAssertEqual(counts["meeting"], 1)
        XCTAssertTrue(["uh", "erm", "hmm", "sieben"].allSatisfy { counts[$0] == nil })
    }
}
