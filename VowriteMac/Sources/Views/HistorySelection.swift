import Foundation

struct HistorySelection {
    var ids = Set<UUID>()

    mutating func selectAll<Row: Identifiable>(_ visible: [Row]) where Row.ID == UUID {
        ids = Set(visible.map(\.id))
    }

    mutating func retainVisible<Row: Identifiable>(_ visible: [Row]) where Row.ID == UUID {
        ids.formIntersection(visible.map(\.id))
    }

    func targets<Row: Identifiable>(in visible: [Row]) -> [Row] where Row.ID == UUID {
        visible.filter { ids.contains($0.id) }
    }

    // Reject a stale confirmation even if the new selection has the same size.
    func confirmedTargets<Row: Identifiable>(in visible: [Row], pending: [UUID]) -> [Row] where Row.ID == UUID {
        let current = targets(in: visible)
        return current.map(\.id) == pending ? current : []
    }
}
