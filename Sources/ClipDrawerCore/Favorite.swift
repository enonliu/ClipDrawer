import Foundation

public struct Favorite: FolderRecord {
    public enum Kind: String, Codable, Sendable { case text, image }

    public var id: UUID
    public var kind: Kind
    public var name: String
    public var text: String?
    public var width: Int?
    public var height: Int?
    public var order: Double
    public var createdAt: Date
    /// Fingerprint of the history entry it was starred from, so the star there shows as filled.
    public var fingerprint: String?

    public init(id: UUID = UUID(), kind: Kind, name: String = "", text: String? = nil,
                width: Int? = nil, height: Int? = nil, order: Double,
                createdAt: Date = Date(), fingerprint: String? = nil) {
        self.id = id
        self.kind = kind
        self.name = name
        self.text = text
        self.width = width
        self.height = height
        self.order = order
        self.createdAt = createdAt
        self.fingerprint = fingerprint
    }
}
