import Foundation

public enum TodoGroup: String, Codable, CaseIterable, Sendable { case inbox, today, waiting, later }

public struct Todo: FolderRecord {
    public var id: UUID
    public var title: String
    public var group: TodoGroup
    public var order: Double
    /// A calendar day, "2026-12-26", without a time or time zone.
    public var due: String?
    public var createdAt: Date
    /// When the title, group or date last changed. Missing until the first change.
    public var editedAt: Date?
    public var doneAt: Date?
    /// Finished rounds of the focus timer. Missing until the first one.
    public var rounds: Int?

    public init(id: UUID = UUID(), title: String, group: TodoGroup = .inbox, order: Double,
                due: String? = nil, createdAt: Date = Date(), doneAt: Date? = nil) {
        self.id = id
        self.title = title
        self.group = group
        self.order = order
        self.due = due
        self.createdAt = createdAt
        self.doneAt = doneAt
    }

    public var lastEdited: Date { editedAt ?? createdAt }

    /// Applies a change made by the user, and stamps it when the title, group or date really changed.
    /// Reordering and checking off are not edits.
    public mutating func edit(at now: Date = Date(), _ change: (inout Todo) -> Void) {
        let before = self
        change(&self)
        if title != before.title || group != before.group || due != before.due { editedAt = now }
    }

    /// True when the day has come and the item is still waiting in another group.
    public func shouldMoveToToday(_ today: String) -> Bool {
        guard doneAt == nil, group != .today, let due else { return false }
        return due <= today
    }

    /// Taking a due item out of Today drops its date; otherwise it would jump straight back.
    public mutating func move(to newGroup: TodoGroup, today: String) {
        if newGroup != .today, let due, due <= today { self.due = nil }
        group = newGroup
    }

    public mutating func setDue(_ day: String?, today: String) {
        due = day
        guard let day else { return }
        if day <= today {
            group = .today
        } else if group == .today {
            group = .later
        }
    }

    /// A to-do is one line, so copied text is flattened.
    public static func title(from text: String) -> String {
        let flat = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return String(flat.prefix(500))
    }
}

public enum Day {
    public static func string(_ date: Date, calendar: Calendar = .current) -> String {
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        let c = gregorian.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    public static func date(_ string: String, calendar: Calendar = .current) -> Date? {
        let parts = string.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        var gregorian = Calendar(identifier: .gregorian)
        gregorian.timeZone = calendar.timeZone
        return gregorian.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    public static func adding(_ days: Int, to date: Date, calendar: Calendar = .current) -> String {
        string(calendar.date(byAdding: .day, value: days, to: date) ?? date, calendar: calendar)
    }
}
