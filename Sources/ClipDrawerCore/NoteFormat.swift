import Foundation

/// How parts of a note look. The note itself stays a plain text file, exactly as typed, that any app can open;
/// this is kept beside it and can be lost without losing a word. Positions count UTF-16 units.
public struct NoteFormat: Codable, Equatable, Sendable {
    public struct Marks: OptionSet, Codable, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let bold = Marks(rawValue: 1)
        public static let italic = Marks(rawValue: 2)
        public static let underline = Marks(rawValue: 4)
        public static let strikethrough = Marks(rawValue: 8)
        public static let code = Marks(rawValue: 16)
    }

    /// What a whole line is. Lists are `Item`s instead.
    public enum Block: String, Codable, Sendable {
        case heading1, heading2, heading3, quote, code
        /// A row, with tabs between its cells.
        case table

        public var isHeading: Bool { [.heading1, .heading2, .heading3].contains(self) }
    }

    public enum Color: String, Codable, Sendable { case orange, blue }

    public struct Style: Codable, Equatable, Sendable {
        public var marks: Marks
        public var color: Color?
        public var link: String?
        public var block: Block?

        public init(marks: Marks = [], color: Color? = nil, link: String? = nil, block: Block? = nil) {
            self.marks = marks
            self.color = color
            self.link = link
            self.block = block
        }

        public var isPlain: Bool { self == Style() }
    }

    public struct Run: Codable, Equatable, Sendable {
        public var start: Int
        public var length: Int
        public var style: Style
        public var end: Int { start + length }

        public init(start: Int, length: Int, style: Style) {
            self.start = start
            self.length = length
            self.style = style
        }
    }

    /// A line that is a list item: where it starts, and the kind of marker of each level around it.
    public struct Item: Codable, Equatable, Sendable {
        public var start: Int
        public var levels: [String]

        public init(start: Int, levels: [String]) {
            self.start = start
            self.levels = levels
        }
    }

    public var runs: [Run]
    public var items: [Item]

    public init(runs: [Run] = [], items: [Item] = []) {
        self.runs = runs
        self.items = items
    }

    public var isEmpty: Bool { runs.isEmpty && items.isEmpty }

    /// Moves the format along after the text was changed by something that knows nothing about it, such as another app.
    public func adapted(from old: String, to new: String) -> NoteFormat {
        if old == new || isEmpty { return self }
        let a = Array(old.utf16), b = Array(new.utf16)
        var prefix = 0
        while prefix < min(a.count, b.count), a[prefix] == b[prefix] { prefix += 1 }
        // Half a character is not the same character.
        if prefix > 0, UTF16.isLeadSurrogate(a[prefix - 1]) { prefix -= 1 }
        var suffix = 0
        while suffix < min(a.count, b.count) - prefix, a[a.count - 1 - suffix] == b[b.count - 1 - suffix] { suffix += 1 }
        if suffix > 0, UTF16.isTrailSurrogate(a[a.count - suffix]) { suffix -= 1 }

        // Everything between the common beginning and end counts as replaced. What was typed at the edge of a run is outside it.
        let changedEnd = a.count - suffix, shift = b.count - a.count
        func start(_ position: Int) -> Int {
            position >= changedEnd ? position + shift : position <= prefix ? position : changedEnd + shift
        }
        func end(_ position: Int) -> Int {
            position <= prefix ? position : position >= changedEnd ? position + shift : prefix
        }
        return NoteFormat(
            runs: runs.map { run in
                let from = start(run.start)
                return Run(start: from, length: end(run.end) - from, style: run.style)
            },
            items: items.map { Item(start: start($0.start), levels: $0.levels) }
        ).valid(for: new)
    }

    /// Without the parts that do not fit the text.
    func valid(for text: String) -> NoteFormat {
        let string = text as NSString
        var result = NoteFormat(), position = 0
        for var run in runs {
            let end = min(run.end, string.length)
            run.start = max(run.start, position)
            run.length = end - run.start
            guard run.length > 0, !run.style.isPlain else { continue }
            position = end
            result.runs.append(run)
        }
        var next = 0
        for item in items where item.start >= next && item.start < string.length && !item.levels.isEmpty {
            let line = string.paragraphRange(for: NSRange(location: item.start, length: 0))
            guard line.location == item.start, StyledText.storedMarker(in: string, line: line) != nil else { continue }
            next = NSMaxRange(line)
            result.items.append(item)
        }
        return result
    }
}

/// A note the way the text view holds it, where a list marker is set off by tabs: "\t•\ttext". The file has "• text".
public struct StyledText: Equatable, Sendable {
    public var string: String
    public var runs: [NoteFormat.Run]
    public var items: [NoteFormat.Item]

    public init(string: String, runs: [NoteFormat.Run], items: [NoteFormat.Item]) {
        self.string = string
        self.runs = runs
        self.items = items
    }

    public init(text: String, format: NoteFormat) {
        let format = format.valid(for: text)
        let source = text as NSString
        let changes = format.items.map { item -> Change in
            let line = source.paragraphRange(for: NSRange(location: item.start, length: 0))
            let marker = Self.storedMarker(in: source, line: line)!
            return Change(range: marker, replacement: "\t\(source.substring(with: marker).trimmingCharacters(in: .whitespaces))\t")
        }
        self.init(source, format.runs, format.items, changes)
    }

    /// The text for the file, and its format.
    public func stored() -> (text: String, format: NoteFormat) {
        let source = string as NSString
        // An item whose marker was deleted is an ordinary line. Tabs somebody typed in one stay as they are.
        let kept = items.compactMap { item -> (item: NoteFormat.Item, marker: NSRange)? in
            guard !item.levels.isEmpty, item.start < source.length else { return nil }
            let line = source.paragraphRange(for: NSRange(location: item.start, length: 0))
            let marker = source.range(of: Self.shownMarker, options: .regularExpression, range: line)
            return marker.location == item.start ? (item, marker) : nil
        }
        let changes = kept.map { item, marker in
            let indent = String(repeating: "    ", count: item.levels.count - 1)
            return Change(range: marker, replacement: indent + source.substring(with: marker).trimmingCharacters(in: .whitespaces) + " ")
        }
        let result = StyledText(source, runs, kept.map(\.item), changes)
        var format = NoteFormat(items: result.items)
        // The text view splits runs where it changes fonts, for example between Latin and Chinese.
        for run in result.runs where run.length > 0 && !run.style.isPlain {
            if let last = format.runs.last, last.end == run.start, last.style == run.style {
                format.runs[format.runs.count - 1].length += run.length
            } else {
                format.runs.append(run)
            }
        }
        return (result.string, format)
    }

    private static let shownMarker = "\\A\\t[^\\t\\n]{1,4}\\t"

    static func storedMarker(in text: NSString, line: NSRange) -> NSRange? {
        let range = text.range(of: "\\A *[^\\s]{1,4} ", options: .regularExpression, range: line)
        return range.location == NSNotFound ? nil : range
    }

    private struct Change {
        var range: NSRange
        var replacement: String
        var growth: Int { replacement.utf16.count - range.length }
    }

    /// Replaces the markers, which come in order, and moves everything after them.
    private init(_ source: NSString, _ runs: [NoteFormat.Run], _ items: [NoteFormat.Item], _ changes: [Change]) {
        let result = NSMutableString(string: source as String)
        for change in changes.reversed() { result.replaceCharacters(in: change.range, with: change.replacement) }
        func moved(_ position: Int) -> Int {
            var shift = 0
            for change in changes {
                if position <= change.range.location { break }
                let end = change.range.location + change.range.length
                // Within a marker there is nothing to format.
                if position < end { return change.range.location + shift }
                shift += change.growth
            }
            return position + shift
        }
        self.init(
            string: result as String,
            runs: runs.map { run in
                let start = moved(run.start)
                return NoteFormat.Run(start: start, length: moved(run.end) - start, style: run.style)
            },
            items: items.map { NoteFormat.Item(start: moved($0.start), levels: $0.levels) })
    }
}
