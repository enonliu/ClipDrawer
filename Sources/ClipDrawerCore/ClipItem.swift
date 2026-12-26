import Foundation

/// One entry of the clipboard history. Images and rich text live in files next to the index.
public struct ClipItem: Codable, Identifiable, Equatable, Sendable {
    public enum Kind: String, Codable, Sendable { case text, image, files }

    public var id: UUID
    public var kind: Kind
    /// Of a very long text only the beginning. `HistoryStore.text(of:)` has all of it.
    public var text: String?
    /// The whole text is in a file next to the index, so that it need not stay in memory.
    public var isCut: Bool?
    public var hasRTF: Bool
    public var hasHTML: Bool
    public var paths: [String]
    public var width: Int?
    public var height: Int?
    public var sourceBundleID: String?
    public var sourceName: String?
    public var copiedAt: Date
    public var fingerprint: String
    /// The text as it was copied, once it has been edited here.
    public var originalText: String?

    public func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if q.isEmpty { return true }
        return ([text, sourceName].compactMap { $0 } + paths)
            .contains { $0.range(of: q, options: [.caseInsensitive, .diacriticInsensitive]) != nil }
    }
}

/// What was read from the pasteboard, before it is stored.
public struct ClipPayload: Sendable {
    public var kind: ClipItem.Kind
    public var text: String?
    public var rtf: Data?
    public var html: Data?
    public var png: Data?
    public var paths: [String]
    public var width: Int?
    public var height: Int?
    public var sourceBundleID: String?
    public var sourceName: String?

    public init(text: String, rtf: Data? = nil, html: Data? = nil) {
        kind = .text
        self.text = text
        self.rtf = rtf
        self.html = html
        paths = []
    }

    public init(png: Data, width: Int, height: Int) {
        kind = .image
        self.png = png
        self.width = width
        self.height = height
        paths = []
    }

    public init(paths: [String]) {
        kind = .files
        self.paths = paths
    }

    /// Copying the same thing twice moves the old entry up instead of adding a second one.
    public var fingerprint: String {
        let data: Data
        switch kind {
        case .text: data = Data((text ?? "").utf8)
        case .image: data = png ?? Data()
        case .files: data = Data(paths.joined(separator: "\n").utf8)
        }
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        data.withUnsafeBytes { bytes in
            for byte in bytes { hash = (hash ^ UInt64(byte)) &* 0x100_0000_01b3 }
        }
        return "\(kind.rawValue)-\(data.count)-\(String(hash, radix: 16))"
    }
}
