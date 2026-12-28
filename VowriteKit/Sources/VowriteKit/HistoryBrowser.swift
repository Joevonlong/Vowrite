import Foundation
import SwiftData
public enum HistoryTarget: Equatable { case day(Int), search(String), entry(UUID), all }
// Keep SwiftData objects in their own context. Only immutable rows cross to the UI.
public struct HistoryEntry: Identifiable, Sendable {
    public let id: UUID
    public let date: Date
    public let day: Int
    public let text, raw: String
    public let duration: TimeInterval
    public let translation: Bool
    public var dayTitle: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: interfaceText("zh_CN", "en_US"))
        formatter.calendar = Calendar(identifier: .gregorian)
        let current = formatter.calendar.isDate(date, equalTo: Date(), toGranularity: .year)
        formatter.dateFormat = current ? interfaceText("M 月 d 日，EEE", "EEE, MMM d")
            : interfaceText("y 年 M 月 d 日，EEE", "EEE, MMM d, y")
        return formatter.string(from: date)
    }
    public init(_ record: DictationRecord) {
        id = record.id
        date = record.createdAt
        day = StatsSnapshot.day(date)
        text = record.polishedText
        raw = record.rawTranscript
        duration = record.duration
        translation = record.wasTranslation == true
    }
}
public struct HistoryFilter: Equatable {
    public var day: Int?
    public var query = ""
    public var revision = 0
    public init(day: Int? = nil, query: String = "", revision: Int = 0) {
        self.day = day
        self.query = query
        self.revision = revision
    }
    public nonisolated func load(_ container: ModelContainer) async throws -> [[HistoryEntry]] {
        if !query.isEmpty { try await Task.sleep(for: .milliseconds(200)) }
        let context = ModelContext(container)
        let request = FetchDescriptor<DictationRecord>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        var groups = [[HistoryEntry]]()
        try context.enumerate(request) { record in
            try Task.checkCancellation()
            if !query.isEmpty && !record.rawTranscript.localizedStandardContains(query)
                && !record.polishedText.localizedStandardContains(query) { return }
            let entry = HistoryEntry(record)
            if let day, entry.day != day { return }
            if groups.last?.first?.day != entry.day { groups.append([]) }
            groups[groups.count - 1].append(entry)
        }
        return groups
    }
    public static let deletionKey = "historyDeletedCounts"
    @MainActor public static func remove(_ pending: Set<UUID>, visible: Set<UUID>, container: ModelContainer,
                       start: Int?, defaults: UserDefaults = .standard) throws -> Bool {
        guard !pending.isEmpty, pending.isSubset(of: visible) else { return false }
        // The engine holds failed translations in the main context until retry.
        let context = container.mainContext
        guard !context.hasChanges else { return false }
        let ids = Array(pending)
        let matches = try context.fetch(FetchDescriptor<DictationRecord>(predicate: #Predicate { ids.contains($0.id) }))
        guard matches.count == ids.count else { return false }
        var counts = defaults.dictionary(forKey: deletionKey) as? [String: Int] ?? [:]
        for record in matches {
            let day = StatsSnapshot.day(record.createdAt)
            if let start, day >= start { counts[String(day), default: 0] += 1 }
            context.delete(record)
        }
        do { try context.save() }
        catch { context.rollback(); throw error }
        defaults.set(counts, forKey: deletionKey)
        return true
    }
}
