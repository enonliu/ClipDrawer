import Foundation

/// Reads what was copied from a page that shows a formatted document, such as rendered Markdown.
public enum PageText {
    /// Nil when the page has no headings, lists, tables or the like, or when it does not say exactly what the plain text says:
    /// pages may show other dashes and spaces, which would break a command.
    public static func parse(html: String, plain: String) -> (text: String, format: NoteFormat)? {
        var reader = Reader()
        reader.read(html)
        guard reader.hasStructure else { return nil }
        let result = reader.builder.result(endsWithBreak: false)
        let shown = letters(result.text), copied = letters(plain)
        if shown == copied { return result }
        // Pages leave labels of their buttons out of the plain text. That is fine as long as nothing copied is missing.
        guard shown.count <= copied.count + copied.count / 10 + 10 else { return nil }
        var rest = shown[...]
        for line in plain.split(whereSeparator: \.isNewline).map({ letters(String($0)) }) where !line.isEmpty {
            guard let found = rest.range(of: line) else { return nil }
            rest = rest[found.upperBound...]
        }
        return result
    }

    /// Spaces, line breaks and the markers of lists differ between apps.
    private static func letters(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).map { line in
            line.trimmingCharacters(in: .whitespaces)
                .replacingOccurrences(of: "^([-*+•◦▪‣○■☐☑]|\\d{1,3}[.)])\\s+", with: "", options: .regularExpression)
                .filter { !$0.isWhitespace && $0 != "─" && $0 != "\u{200B}" }
        }.joined()
    }

    private struct Reader {
        private struct Open {
            var name: String
            var style: NoteFormat.Style
            var block: NoteFormat.Block?
        }

        private struct List { var number: Int? }

        var builder = NoteBuilder()
        var hasStructure = false
        private var open: [Open] = []
        private var lists: [List] = []
        private var style = NoteFormat.Style()
        private var block: NoteFormat.Block?
        private var pieces: [NoteBuilder.Piece] = []
        /// Set from the start of an item until its first line is there.
        private var marker: (marker: String, levels: [String])?
        private var row: [[NoteBuilder.Piece]]?
        private var code: String?
        private var wantsGap = false

        private static let skipped: Set<String> = ["head", "style", "script", "title", "template", "svg"]
        private static let empty: Set<String> = ["br", "hr", "img", "input", "meta", "link", "wbr", "col", "source"]
        private static let paragraphs: Set<String> = ["p", "div", "section", "article", "header", "footer", "main", "body", "html", "figure", "dl", "dt", "dd"]

        mutating func read(_ html: String) {
            var rest = html[...]
            while !rest.isEmpty {
                guard rest.first == "<" else {
                    let end = rest.firstIndex(of: "<") ?? rest.endIndex
                    text(PageText.decoded(String(rest[..<end])))
                    rest = rest[end...]
                    continue
                }
                if rest.hasPrefix("<!--") {
                    rest = rest.range(of: "-->").map { rest[$0.upperBound...] } ?? ""
                    continue
                }
                guard let end = rest.firstIndex(of: ">") else { break }
                let tag = String(rest[rest.index(after: rest.startIndex)..<end])
                rest = rest[rest.index(after: end)...]
                let closing = tag.hasPrefix("/")
                let name = tag.drop { $0 == "/" }.prefix { $0.isLetter || $0.isNumber }.lowercased()
                if closing { close(name); continue }
                if Self.skipped.contains(name) {
                    rest = rest.range(of: "</\(name)", options: .caseInsensitive).map { rest[$0.lowerBound...] } ?? ""
                    continue
                }
                start(name, tag)
            }
            endLine()
        }

        private static func attribute(_ name: String, in tag: String) -> String? {
            guard let found = tag.range(of: "(?i)\\s\(name)\\s*=\\s*(\"[^\"]*\"|'[^']*'|[^\\s\"']+)", options: .regularExpression),
                  let equals = tag[found].firstIndex(of: "=") else { return nil }
            return PageText.decoded(tag[found][tag.index(after: equals)...].trimmingCharacters(in: CharacterSet(charactersIn: "\"' \n\t")))
        }

        private mutating func start(_ name: String, _ tag: String) {
            switch name {
            case "br":
                if code != nil { code! += "\n" } else if row != nil { text(" ") } else { endLine(evenEmpty: true) }
            case "hr":
                endLine()
                gap()
                builder.line([.init(NoteBuilder.rule)])
                wantsGap = true
            case "input" where Self.attribute("type", in: tag)?.lowercased() == "checkbox":
                guard var item = marker else { break }
                item.marker = tag.range(of: "(?i)\\schecked", options: .regularExpression) == nil ? "☐" : "☑"
                item.levels[item.levels.count - 1] = item.marker
                marker = item
                if item.marker == "☑" { style.marks.insert(.strikethrough) }
            default: break
            }
            guard !Self.empty.contains(name) else { return }
            open.append(Open(name: name, style: style, block: block))
            let css = Self.attribute("style", in: tag) ?? ""
            switch name {
            case "b", "strong", "th":
                if css.range(of: "font-weight:\\s*(normal|400)", options: .regularExpression) == nil { style.marks.insert(.bold) }
            case "i", "em": style.marks.insert(.italic)
            case "u", "ins": style.marks.insert(.underline)
            case "del", "s", "strike": style.marks.insert(.strikethrough)
            case "code", "kbd", "tt", "samp":
                style.marks.insert(.code)
                hasStructure = true
            case "a":
                if let address = Self.attribute("href", in: tag), address.range(of: "(?i)^(https?://|mailto:)", options: .regularExpression) != nil { style.link = address }
            case "span":
                if css.range(of: "font-weight:\\s*(bold|[6-9]00)", options: .regularExpression) != nil { style.marks.insert(.bold) }
                if css.range(of: "font-style:\\s*italic", options: .regularExpression) != nil { style.marks.insert(.italic) }
            case "h1", "h2", "h3", "h4", "h5", "h6":
                begin(gap: true)
                block = name == "h1" ? .heading1 : name == "h2" ? .heading2 : .heading3
                hasStructure = true
            case "blockquote":
                begin(gap: true)
                block = .quote
                hasStructure = true
            case "pre":
                begin(gap: true)
                code = ""
                hasStructure = true
            case "ul", "ol":
                begin(gap: lists.isEmpty)
                lists.append(List(number: name == "ol" ? Int(Self.attribute("start", in: tag) ?? "") ?? 1 : nil))
                hasStructure = true
            case "li":
                begin(gap: false)
                if lists.isEmpty { lists.append(List()) }
                let depth = lists.count - 1
                let levels = lists.enumerated().map { $1.number == nil ? NoteBuilder.bullets[min($0, 2)].kind : "{decimal}." }
                marker = (lists[depth].number.map { "\($0)." } ?? NoteBuilder.bullets[min(depth, 2)].sign, levels)
                if let number = lists[depth].number { lists[depth].number = number + 1 }
            case "table":
                begin(gap: true)
                hasStructure = true
            case "tr":
                endLine()
                row = []
            default:
                if Self.paragraphs.contains(name) { begin(gap: name == "p" && marker == nil && lists.isEmpty) }
            }
            if name == "td" || name == "th" {
                if row == nil { row = [] }
                pieces = []
            }
        }

        private mutating func close(_ name: String) {
            guard let index = open.lastIndex(where: { $0.name == name }) else { return }
            // Whatever was left open inside ends here too.
            for item in open[(index + 1)...].reversed() where ["td", "th", "tr", "pre", "li", "ul", "ol"].contains(item.name) { close(item.name) }
            switch name {
            case "td", "th":
                trimEnd()
                row?.append(pieces)
                pieces = []
            case "tr":
                if let cells = row, !cells.isEmpty { gap(); builder.row(cells) }
                row = nil
            case "pre":
                var lines = (code ?? "").components(separatedBy: "\n")
                code = nil
                if lines.first == "" { lines.removeFirst() }
                if lines.last == "" { lines.removeLast() }
                gap()
                for line in lines { builder.line([.init(line)], block: .code) }
                wantsGap = true
            case "ul", "ol":
                endLine()
                if !lists.isEmpty { lists.removeLast() }
                wantsGap = lists.isEmpty
            case "li":
                endLine()
                marker = nil
            case "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "table":
                endLine()
                if row == nil { wantsGap = lists.isEmpty }
            default:
                if Self.paragraphs.contains(name) {
                    endLine()
                    if name == "p", row == nil { wantsGap = lists.isEmpty }
                }
            }
            if let index = open.lastIndex(where: { $0.name == name }) {
                style = open[index].style
                block = open[index].block
                open.removeSubrange(index...)
            }
        }

        private mutating func text(_ string: String) {
            if code != nil { code! += string.replacingOccurrences(of: "\r\n", with: "\n"); return }
            // Between the cells of a table there is only the layout of the source.
            if row != nil, !open.contains(where: { $0.name == "td" || $0.name == "th" }) { return }
            var collapsed = ""
            var spaced = pieces.last.map { $0.text.hasSuffix(" ") } ?? true
            for character in string {
                if character.isWhitespace {
                    if !spaced { collapsed.append(" ") }
                    spaced = true
                } else {
                    collapsed.append(character)
                    spaced = false
                }
            }
            if !collapsed.isEmpty { pieces.append(.init(collapsed, style)) }
        }

        private mutating func trimEnd() {
            while let last = pieces.last {
                let text = last.text.replacingOccurrences(of: "\\s+$", with: "", options: .regularExpression)
                if !text.isEmpty { pieces[pieces.count - 1].text = text; return }
                pieces.removeLast()
            }
        }

        private mutating func begin(gap: Bool) {
            guard row == nil else { return }
            endLine()
            if gap { wantsGap = true }
        }

        private mutating func gap() {
            if wantsGap, !builder.text.isEmpty { builder.line([]) }
            wantsGap = false
        }

        private mutating func endLine(evenEmpty: Bool = false) {
            if row != nil {
                // Paragraphs in a cell go on the same line.
                if let last = pieces.last, !last.text.hasSuffix(" ") { pieces.append(.init(" ")) }
                return
            }
            trimEnd()
            guard !pieces.isEmpty || evenEmpty else { return }
            gap()
            if let item = marker, !pieces.isEmpty {
                builder.line(pieces, item: item)
                marker = nil
            } else if !lists.isEmpty, !pieces.isEmpty {
                builder.line([.init(String(repeating: "    ", count: lists.count))] + pieces)
            } else {
                builder.line(pieces, block: block)
            }
            pieces = []
        }
    }

    static func decoded(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = "", rest = text[...]
        while let start = rest.firstIndex(of: "&") {
            result += rest[..<start]
            rest = rest[start...]
            guard let end = rest.prefix(12).firstIndex(of: ";"), let character = character(rest[rest.index(after: start)..<end]) else {
                result.append("&")
                rest = rest.dropFirst()
                continue
            }
            result += character
            rest = rest[rest.index(after: end)...]
        }
        return result + rest
    }

    private static let names = ["amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "mdash": "—", "ndash": "–",
                                "hellip": "…", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”", "middot": "·", "bull": "•",
                                "copy": "©", "times": "×", "rarr": "→", "larr": "←"]

    private static func character(_ name: Substring) -> String? {
        guard name.hasPrefix("#") else { return names[String(name)] }
        let digits = name.dropFirst()
        let code = digits.first == "x" || digits.first == "X" ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
        guard let scalar = code.flatMap(Unicode.Scalar.init) else { return nil }
        return scalar == "\u{A0}" ? " " : String(scalar)
    }
}
