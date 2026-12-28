import Combine
import Foundation
import NaturalLanguage
import SQLite3
import SwiftData

/// Local Gregorian YYYYMMDD keys stay on their original days when travelling.
public struct StatsSnapshot: Equatable, Sendable {
    public struct Totals: Equatable, Sendable {
        public fileprivate(set) var words = 0
        public fileprivate(set) var dictations = 0
        public fileprivate(set) var seconds: TimeInterval = 0
    }

    public static func day(_ date: Date = Date(), zone: TimeZone = .current) -> Int {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return parts.year! * 10000 + parts.month! * 100 + parts.day!
    }

    public fileprivate(set) var startDay: Int?
    fileprivate var rows: [Int: Totals] = [:]
    public init() {}
    public func day(_ key: Int) -> Totals { rows[key] ?? Totals() }
    public func days(in range: ClosedRange<Int>) -> [Int: Totals] { rows.filter { range.contains($0.key) } }
    public func month(containing day: Int) -> Totals {
        let first = day / 100 * 100
        return sum(days(in: first+1...first+31))
    }
    public var total: Totals { sum(rows) }

    private func sum(_ days: [Int: Totals]) -> Totals {
        days.values.reduce(into: Totals()) {
            $0.words += $1.words
            $0.dictations += $1.dictations
            $0.seconds += $1.seconds
        }
    }
}

/// Captured once, before recognition. A retry may replace its request ID but never this stamp.
public struct RecordingStamp: Codable, Sendable {
    let id: UUID
    let day: Int
    public init(id: UUID = UUID(), day: Int = StatsSnapshot.day()) {
        self.id = id
        self.day = day
    }
}

public final class DictationStats: @unchecked Sendable {
    public static let shared: DictationStats = {
        #if os(iOS)
        let root = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: VowriteStorage.appGroupID)
        #else
        let root = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
        #endif
        return DictationStats(directory: root?.appendingPathComponent("Vowrite"))
    }()

    private let file: URL?
    private let queue = DispatchQueue(label: "com.vowrite.stats", qos: .utility)
    private let snapshots = CurrentValueSubject<StatsSnapshot, Never>(StatsSnapshot())
    public var updates: AnyPublisher<StatsSnapshot, Never> { snapshots.eraseToAnyPublisher() }
    public var latest: StatsSnapshot { snapshots.value }

    private let beforeCommit: ((Progress) -> Void)?

    init(directory: URL?, beforeCommit: ((Progress) -> Void)? = nil) {
        file = directory?.appendingPathComponent("stats.sqlite")
        self.beforeCommit = beforeCommit
    }

    public func refresh() { enqueue() }

    public func record(_ stamp: RecordingStamp, text: String, duration: TimeInterval) {
        guard duration.isFinite, duration >= 0 else { return }
        enqueue {
            // Only UUIDs and numbers enter SQL. No transcript or history reference is stored.
            let words = Self.wordCount(text)
            return """
            INSERT OR IGNORE INTO receipts VALUES ('\(stamp.id.uuidString)');
            INSERT INTO daily SELECT \(stamp.day), \(words), 1, \(duration) WHERE changes() = 1
              ON CONFLICT(day) DO UPDATE SET words=words+excluded.words,
                recordings=recordings+1, seconds=seconds+excluded.seconds;
            """
        }
    }

    private func enqueue(statement: @escaping () -> String = { "" }) {
        let today = StatsSnapshot.day()
        queue.asyncExpiring(reason: "Dictation statistics") { [self] lifetime in
            let changes = statement()
            guard let file, !lifetime.isCancelled else { return }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            var handle: OpaquePointer?
            let status = sqlite3_open(file.path, &handle)
            guard let db = handle else { return }
            defer { withExtendedLifetime(lifetime) { sqlite3_close(db) } } // Rolls back both writes on any error.
            guard status == SQLITE_OK else { return }
            // Keep the normal one-second contention budget, but release promptly on expiry.
            let context = Unmanaged.passUnretained(lifetime).toOpaque()
            sqlite3_busy_handler(db, { pointer, count in
                guard let pointer, count < 200,
                      !Unmanaged<Progress>.fromOpaque(pointer).takeUnretainedValue().isCancelled else { return 0 }
                sqlite3_sleep(5)
                return 1
            }, context)
            sqlite3_commit_hook(db, { pointer in
                guard let pointer else { return 1 }
                return Unmanaged<Progress>.fromOpaque(pointer).takeUnretainedValue().isCancelled ? 1 : 0
            }, context)
            let sql = """
            BEGIN IMMEDIATE;
            CREATE TABLE IF NOT EXISTS origin(id INTEGER PRIMARY KEY, day INTEGER NOT NULL);
            INSERT OR IGNORE INTO origin VALUES(1, \(today));
            CREATE TABLE IF NOT EXISTS receipts(id TEXT PRIMARY KEY) WITHOUT ROWID;
            CREATE TABLE IF NOT EXISTS daily(day INTEGER PRIMARY KEY, words INTEGER, recordings INTEGER, seconds REAL);
            \(changes)
            """
            guard !lifetime.isCancelled, sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else { return }
            beforeCommit?(lifetime)
            guard !lifetime.isCancelled, sqlite3_exec(db, "COMMIT", nil, nil, nil) == SQLITE_OK else { return }
            var query: OpaquePointer?
            let read = "SELECT origin.day, daily.* FROM origin LEFT JOIN daily ON 1 WHERE origin.id=1"
            guard sqlite3_prepare_v2(db, read, -1, &query, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(query) }
            var result = StatsSnapshot()
            while !lifetime.isCancelled {
                switch sqlite3_step(query) {
                case SQLITE_ROW:
                    result.startDay = Int(sqlite3_column_int(query, 0))
                    guard sqlite3_column_type(query, 1) != SQLITE_NULL else { continue }
                    result.rows[Int(sqlite3_column_int(query, 1))] = .init(
                        words: Int(sqlite3_column_int64(query, 2)), dictations: Int(sqlite3_column_int64(query, 3)),
                        seconds: sqlite3_column_double(query, 4))
                case SQLITE_DONE: snapshots.send(result); return
                default: return
                }
            }
        }
    }

    func flush() { queue.sync {} }

    public static func wordCount(_ text: String) -> Int {
        var count = 0
        var other = ""
        for character in text {
            switch character.unicodeScalars.first!.value {
            case 0x3400...0x4DBF, 0x4E00...0x9FFF, 0xF900...0xFAFF, 0x20000...0x323AF,
                 0x3041...0x3096, 0x309D...0x309F, 0x30A1...0x30FA, 0x30FC...0x30FF,
                 0x31F0...0x31FF, 0xFF66...0xFF9D, 0x3005, 0x3007:
                count += 1
                other.append(" ")
            default: other.append(character)
            }
        }
        let tokenizer = NLTokenizer(unit: .word)
        tokenizer.string = other
        tokenizer.enumerateTokens(in: other.startIndex..<other.endIndex) { range, _ in
            if other[range].contains(where: { $0.isLetter || $0.isNumber }) { count += 1 }
            return true
        }
        return count
    }

    private static let stopWords = Set("""
    这个 那个 这些 那些 我们 你们 他们 她们 它们 自己 什么 怎么 为什么 这里 那里 就是 还是 不是
    因为 所以 但是 然后 如果 可以 已经 一个 没有 还有 一些 这样 那样 时候 现在 以及 而且 或者
    the an and or to of in on for by with at from as is am are was were be been being have has had
    that this these those it its you your we our he she they their my me us them not do does did will
    would can could should but so if then when what how which who there here into about just also
    der die das den dem des ein eine einen einer einem eines und oder aber mit von zu für auf im am
    ist sind war sein hat haben ich du er sie es wir ihr sich nicht auch als wie dass bei aus nach
    です ます これ それ あれ いる ある する した ない から まで ので そして こと もの この その
    """.split(whereSeparator: \.isWhitespace).map(String.init))

    /// Use a private context and bounded batches, including history predating the first stats row.
    public static func frequentWords(in container: ModelContainer, limit: Int = 10) async throws -> [(word: String, count: Int)] {
        let worker = Task.detached(priority: .utility) {
            let context = ModelContext(container)
            let tokenizer = NLTokenizer(unit: .word)
            var counts: [String: Int] = [:]
            try context.enumerate(FetchDescriptor<DictationRecord>(), batchSize: 128) { record in
                try Task.checkCancellation()
                let text = record.rawTranscript
                // Classify only records containing "um", without letting the filler itself bias detection.
                var german: Bool?
                tokenizer.string = text
                tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
                    let word = text[range].lowercased()
                    if word.count > 1, word.contains(where: \.isLetter), !stopWords.contains(word) {
                        if word == "uh" || word == "erm" || word == "hmm" { return true }
                        if word == "um" {
                            if german == nil {
                                let context = text.replacingOccurrences(of: #"(?i)\bum\b"#, with: " ", options: .regularExpression)
                                german = NLLanguageRecognizer.dominantLanguage(for: context) == .german ||
                                    context.range(of: #"(?i)\b(ich|wir|der|die|das|und|ist|treffen|morgen|uhr|heute|bitte)\b"#,
                                                  options: .regularExpression) != nil
                            }
                            if german != true { return true }
                        }
                        counts[word, default: 0] += 1
                    }
                    return true
                }
            }
            return counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
                .prefix(max(0, limit)).map { (word: $0.key, count: $0.value) }
        }
        return try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
    }
}

public extension DispatchQueue {
    /// Use a serial background queue. Expiration can arrive before the first callback or during work.
    func asyncExpiring(reason: String, _ work: @escaping (Progress) -> Void) {
        async {
            let lifetime = Progress(totalUnitCount: 1)
            #if os(iOS)
            let done = DispatchSemaphore(value: 0)
            let writing = DispatchGroup()
            ProcessInfo.processInfo.performExpiringActivity(withReason: reason) { expired in
                defer { done.signal() }
                if expired {
                    lifetime.cancel()
                    // The initial callback may never run. Wait only for work already in flight.
                    _ = writing.wait(timeout: .now() + .milliseconds(50))
                } else {
                    writing.enter()
                    defer { writing.leave() }
                    if !lifetime.isCancelled { work(lifetime) }
                }
            }
            done.wait()
            #else
            work(lifetime)
            #endif
        }
    }
}
