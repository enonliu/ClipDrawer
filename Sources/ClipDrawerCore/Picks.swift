import Foundation

/// The entries picked to be dragged out together, in the order they were picked.
public struct Picks: Equatable, Sendable {
    /// Whether a click picks an entry instead of copying it.
    public private(set) var isOn = false
    public private(set) var ids: [UUID] = []
    /// The last entry that was picked, from where ⇧-click goes on.
    private var anchor: UUID?

    public init() {}

    public mutating func begin() { isOn = true }

    public mutating func end() { self = Picks() }

    /// Picks an entry, or puts it back.
    public mutating func toggle(_ id: UUID) {
        isOn = true
        if let index = ids.firstIndex(of: id) {
            ids.remove(at: index)
            if anchor == id { anchor = ids.last }
        } else {
            ids.append(id)
            anchor = id
        }
    }

    /// Picks everything from the last picked entry to this one. `list` is what is shown and can be picked, from top to bottom.
    public mutating func extend(to id: UUID, in list: [UUID]) {
        guard let anchor, let from = list.firstIndex(of: anchor), let to = list.firstIndex(of: id) else {
            if !ids.contains(id) { toggle(id) }
            return
        }
        for other in from <= to ? Array(list[from...to]) : list[to...from].reversed() where !ids.contains(other) { ids.append(other) }
        self.anchor = id
    }

    /// Forgets entries that are gone.
    public mutating func keep(only list: [UUID]) {
        guard !ids.isEmpty else { return }
        let known = Set(list)
        ids.removeAll { !known.contains($0) }
        if let last = anchor, !known.contains(last) { anchor = ids.last }
    }
}
