import Foundation

/// Says what some favorites are for. The tag lists its favorites, and not the other way around: versions
/// without tags write a favorite anew when it is renamed or moved, and would drop a field they do not know.
public struct FavoriteTag: FolderRecord {
    public var id: UUID
    public var name: String
    public var order: Double
    /// May still name favorites that are gone, so that a favorite brought back has its tags again.
    public var favorites: [UUID]

    public init(id: UUID = UUID(), name: String, order: Double, favorites: [UUID] = []) {
        self.id = id
        self.name = name
        self.order = order
        self.favorites = favorites
    }

    public mutating func set(_ favorite: UUID, _ isTagged: Bool) {
        if !isTagged { favorites.removeAll { $0 == favorite } } else if !favorites.contains(favorite) { favorites.append(favorite) }
    }

    public func isNamed(_ other: String) -> Bool { Self.key(name) == Self.key(other) }

    /// A name on one line and of a length that fits a label.
    public static func cleanName(_ typed: String) -> String {
        String(typed.split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(30))
    }

    static func key(_ name: String) -> String {
        name.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
    }
}

extension RecordFolder where Record == FavoriteTag {
    /// Two Macs may change the same tag at once, or each make one of the same name. Either way one tag
    /// is left, with the favorites of both.
    public func mergeDuplicates() throws {
        for file in jsonFiles() {
            guard let copy = read(file), Self.name(copy.id) != file.lastPathComponent else { continue }
            try write(merged(copy, into: read(self.file(copy.id, ext: "json")) ?? copy))
            try FileManager.default.removeItem(at: file)
        }
        var kept: [String: FavoriteTag] = [:]
        // Sorted the same way on every Mac, so all of them keep the same one.
        for tag in loadAll() {
            let key = FavoriteTag.key(tag.name)
            guard let first = kept[key] else { kept[key] = tag; continue }
            let both = merged(tag, into: first)
            if both != first { try write(both) }
            kept[key] = both
            try delete(tag.id) { try FileManager.default.removeItem(at: $0) }
        }
    }

    private func merged(_ tag: FavoriteTag, into other: FavoriteTag) -> FavoriteTag {
        var other = other
        for favorite in tag.favorites { other.set(favorite, true) }
        return other
    }
}
