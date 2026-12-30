import Foundation

/// Turns Markdown into a text without its signs and the format they stood for. Only what a note can show is known;
/// anything else stays as it was written.
public enum Markdown {
    /// Whether a text is clearly meant as Markdown. Commands and settings use many of the same signs, and must stay as typed.
    public static func isLikely(_ text: String) -> Bool {
        var certain = false, commands = false, weak: Set<String> = [], bullets = 0, numbers = 0, fence: Substring?
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map { $0.hasSuffix("\r") ? $0.dropLast() : $0 }
        if lines.first?.hasPrefix("#!") == true { return false }
        var previous: Substring = ""
        for line in lines {
            defer { previous = line }
            if let open = fence {
                if closes(line, open) { fence = nil; certain = true }
                continue
            }
            if let open = fenceStart(line) { fence = open.sign; continue }
            if matches(line, commandLine) { commands = true }
            if matches(line, "^#{2,6} +\\S") { weak.formUnion(["heading", "subheading"]) } else if matches(line, "^# +\\S") { weak.insert("heading") }
            if matches(line, "^\\s*[-*+] \\[[ xX]\\] ") { certain = true }
            if previous.contains("|"), isTableRule(line) { certain = true }
            if matches(line, "(^|[^!\\w])\\[[^\\]\\n]+\\]\\((https?://|mailto:|#|/|\\.)[^)\\s]*\\)") { certain = true }
            if matches(line, "(^|[^\\w*])\\*\\*[^\\s*/.][^*]*(?<![\\s/])\\*\\*(?![\\w*/.])") || matches(line, "\\p{Han}\\*\\*[^\\s*][^*]*\\*\\*") { certain = true }
            if matches(line, "^\\s*[-*+] +\\S") { bullets += 1 }
            if matches(line, "^\\s*\\d{1,3}[.)] +\\S") { numbers += 1 }
            if matches(line, "^> ?\\S") { weak.insert("quote") }
            if matches(line, "(^|[^`])`[^`]+`([^`]|$)") { weak.insert("code") }
            if matches(line, "(^|\\s)~~\\S.*\\S~~") { weak.insert("strike") }
        }
        if bullets > 1 { weak.insert("bullets") }
        if numbers > 1 { weak.insert("numbers") }
        return certain || !commands && weak.count > 1
    }

    /// Outside of a code block, such a line says that the text is a script or a file of settings.
    private static let commandLine = "^(?!\\s*[-*+] ).*[;{\\\\]\\s*$|^\\s*\\}|^\\s*(\\$|sudo|export|echo|cd|curl|npm|git|brew|import|def|const|let|var) +\\S"

    public static func parse(_ source: String) -> (text: String, format: NoteFormat) {
        var builder = NoteBuilder()
        var lines = source.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        let endsWithBreak = lines.count > 1 && lines.last == ""
        if endsWithBreak { lines.removeLast() }
        var index = 0
        /// How far the text of each open list item is indented, from the outside in.
        var levels: [Level] = []

        // Settings at the top of a file.
        if lines.first == "---", let end = lines.dropFirst().firstIndex(of: "---"), end > 1,
           lines[1..<end].allSatisfy({ $0.isEmpty || matches($0[...], "^(\\s|-|#|[\\w-]+:)") }) {
            for line in lines[1..<end] { builder.line([.init(line)], block: .code) }
            index = end + 1
        }

        while index < lines.count {
            let line = lines[index][...]
            index += 1
            if let open = fenceStart(line) {
                while index < lines.count, !closes(lines[index][...], open.sign) {
                    var code = lines[index][...]
                    for _ in 0..<open.indent where code.first == " " { code.removeFirst() }
                    builder.line([.init(String(code))], block: .code)
                    index += 1
                }
                index += 1
                continue
            }
            let content = line.trimmingCharacters(in: .whitespaces)
            if content.isEmpty { builder.line([]); continue }
            let indent = width(line.prefix { $0 == " " || $0 == "\t" })

            if index < lines.count, content.contains("|"), isTableRule(lines[index][...]),
               cells(content).count == cells(lines[index]).count {
                let count = cells(content).count
                builder.row(cells(content).map { inline($0, .init(marks: .bold)) })
                index += 1
                while index < lines.count, lines[index].contains("|"), !lines[index].trimmingCharacters(in: .whitespaces).isEmpty {
                    let row = cells(lines[index]) + Array(repeating: "", count: count)
                    builder.row(row.prefix(count).map { inline($0) })
                    index += 1
                }
                levels = []
                continue
            }
            if let parts = groups(content, "^(#{1,6})(?:[ \\t]+(.*?))?(?:[ \\t]+#+)?$"), !parts[1].isEmpty {
                builder.line(inline(parts[1]), block: [.heading1, .heading2, .heading3][min(parts[0].count, 3) - 1])
                levels = []
                continue
            }
            if matches(content[...], "^(\\*[ \\t]*){3,}$|^(-[ \\t]*){3,}$|^(_[ \\t]*){3,}$") {
                builder.line([.init(NoteBuilder.rule)])
                levels = []
                continue
            }
            if content.hasPrefix(">") {
                let quoted = content.replacingOccurrences(of: "^(>[ \\t]?)+", with: "", options: .regularExpression)
                    .replacingOccurrences(of: "^[-*+] +", with: "• ", options: .regularExpression)
                    .replacingOccurrences(of: "^#{1,6} +", with: "", options: .regularExpression)
                builder.line(inline(quoted), block: .quote)
                levels = []
                continue
            }
            if let item = groups(content, "^([-*+]|\\d{1,3}[.)])[ \\t]+(?:\\[([ xX])\\][ \\t]+)?(.*)$"), !item[2].isEmpty {
                while let last = levels.last, indent < last.text, levels.count > 1 || indent < last.start {
                    // An item as deep as this one, or a deeper one that ends here.
                    if indent >= last.start { break }
                    levels.removeLast()
                }
                let number = Int(item[0].dropLast())
                let kind: String = number == nil ? "" : "{decimal}\(item[0].suffix(1))"
                if let last = levels.last, indent < last.text {
                    let next = last.number.flatMap { number == nil ? nil : $0 + 1 }
                    levels[levels.count - 1] = Level(start: min(indent, last.start), text: indent + item[0].count + 1, kind: kind, number: next ?? number)
                } else if levels.count < 6 {
                    levels.append(Level(start: indent, text: indent + item[0].count + 1, kind: kind, number: number))
                }
                let box = item[1].isEmpty ? nil : item[1] == " " ? "☐" : "☑"
                var names = levels.enumerated().map { depth, level in level.kind.isEmpty ? NoteBuilder.bullets[min(depth, 2)].kind : level.kind }
                var marker = levels.last!.number.map { "\($0)\(kind.suffix(1))" } ?? NoteBuilder.bullets[min(names.count - 1, 2)].sign
                if let box { names[names.count - 1] = box; marker = box }
                if marker.count > 4 { marker = item[0] }
                builder.line(inline(item[2], .init(marks: box == "☑" ? .strikethrough : [])), item: (marker, names))
                continue
            }
            if index < lines.count, matches(lines[index][...], "^ {0,3}(=+|-{2,})\\s*$"), levels.isEmpty {
                builder.line(inline(content), block: lines[index].contains("=") ? .heading1 : .heading2)
                index += 1
                continue
            }
            // More text of a list item stays below it.
            if indent == 0 { levels = [] }
            builder.line([.init(String(line.prefix { $0 == " " || $0 == "\t" }))] + inline(content))
        }
        return builder.result(endsWithBreak: endsWithBreak)
    }

    private struct Level {
        var start: Int
        var text: Int
        var kind: String
        var number: Int?
    }

    // MARK: Lines

    private static func matches(_ line: Substring, _ pattern: String) -> Bool {
        line.range(of: pattern, options: .regularExpression) != nil
    }

    private static func matches(_ line: String, _ pattern: String) -> Bool { matches(line[...], pattern) }

    private static func groups(_ line: String, _ pattern: String) -> [String]? {
        let text = line as NSString
        guard let match = try? NSRegularExpression(pattern: pattern).firstMatch(in: line, range: NSRange(location: 0, length: text.length)) else { return nil }
        return (1..<match.numberOfRanges).map { match.range(at: $0).location == NSNotFound ? "" : text.substring(with: match.range(at: $0)) }
    }

    private static func width(_ indent: Substring) -> Int { indent.reduce(0) { $1 == "\t" ? ($0 / 4 + 1) * 4 : $0 + 1 } }

    private static func fenceStart(_ line: Substring) -> (sign: Substring, indent: Int)? {
        let indent = line.prefix { $0 == " " }, rest = line.dropFirst(indent.count)
        guard let first = rest.first, first == "`" || first == "~" else { return nil }
        let sign = rest.prefix { $0 == first }
        guard sign.count >= 3, !rest.dropFirst(sign.count).contains("`") else { return nil }
        return (sign, indent.count)
    }

    private static func closes(_ line: Substring, _ sign: Substring) -> Bool {
        let content = line.trimmingCharacters(in: .whitespaces)
        return content.count >= sign.count && content.allSatisfy { $0 == sign.first }
    }

    private static func isTableRule(_ line: Substring) -> Bool {
        line.contains("|") && matches(line, "^\\s*\\|?\\s*:?-+:?\\s*(\\|\\s*:?-+:?\\s*)*\\|?\\s*$")
    }

    private static func cells(_ line: String) -> [String] {
        var row = line.trimmingCharacters(in: .whitespaces)[...]
        if row.hasPrefix("|") { row = row.dropFirst() }
        var cells = [""], inCode = false, escaped = false
        for character in row {
            if escaped {
                cells[cells.count - 1] += character == "|" ? "|" : "\\\(character)"
                escaped = false
            } else if character == "\\" {
                escaped = true
            } else if character == "|", !inCode {
                cells.append("")
            } else {
                if character == "`" { inCode.toggle() }
                cells[cells.count - 1].append(character)
            }
        }
        if escaped { cells[cells.count - 1] += "\\" }
        if cells.count > 1, cells.last!.trimmingCharacters(in: .whitespaces).isEmpty { cells.removeLast() }
        return cells.map { $0.trimmingCharacters(in: .whitespaces) }
    }

    // MARK: Within a line

    static func inline(_ text: String, _ style: NoteFormat.Style = .init()) -> [NoteBuilder.Piece] {
        inline(Array(text), style)
    }

    private static func inline(_ text: [Character], _ style: NoteFormat.Style) -> [NoteBuilder.Piece] {
        var pieces: [NoteBuilder.Piece] = [], plain = "", index = 0
        func flush() {
            if !plain.isEmpty { pieces.append(.init(plain, style)) }
            plain = ""
        }
        func run(at start: Int) -> Int {
            var end = start
            while end < text.count, text[end] == text[start] { end += 1 }
            return end - start
        }
        while index < text.count {
            let character = text[index]
            if character == "\\", index + 1 < text.count, text[index + 1].isASCII, text[index + 1].isPunctuation || text[index + 1].isSymbol {
                plain.append(text[index + 1])
                index += 2
                continue
            }
            if character == "`" {
                let count = run(at: index)
                if let end = codeEnd(in: text, from: index + count, count: count) {
                    flush()
                    var code = String(text[(index + count)..<end])
                    if code.count > 2, code.hasPrefix(" "), code.hasSuffix(" ") { code = String(code.dropFirst().dropLast()) }
                    var marked = style
                    marked.marks.insert(.code)
                    pieces.append(.init(code, marked))
                    index = end + count
                } else {
                    plain += String(repeating: "`", count: count)
                    index += count
                }
                continue
            }
            if character == "*" || character == "_" || character == "~" {
                let count = run(at: index)
                if let marks = marks(character, count),
                   let end = closing(in: text, from: index + count, sign: character, count: count, before: index > 0 ? text[index - 1] : nil) {
                    flush()
                    var marked = style
                    marked.marks.formUnion(marks)
                    pieces += inline(Array(text[(index + count)..<end]), marked)
                    index = end + count
                } else {
                    plain += String(repeating: character, count: count)
                    index += count
                }
                continue
            }
            let isPicture = character == "!" && index + 1 < text.count && text[index + 1] == "["
            if character == "[" || isPicture, let link = link(in: text, from: isPicture ? index + 1 : index) {
                flush()
                var marked = style
                if link.address.range(of: "^(https?://|mailto:)", options: [.regularExpression, .caseInsensitive]) != nil { marked.link = link.address }
                pieces += inline(link.title.isEmpty && isPicture ? Array(link.address) : link.title, marked)
                index = link.end
                continue
            }
            if character == "<", let end = text[index...].firstIndex(of: ">") {
                let tag = String(text[(index + 1)..<end])
                if tag.range(of: "^(https?://|mailto:)\\S+$", options: .regularExpression) != nil {
                    flush()
                    var marked = style
                    marked.link = tag
                    pieces.append(.init(tag, marked))
                    index = end + 1
                    continue
                }
                if tag.range(of: "^br\\s*/?$", options: [.regularExpression, .caseInsensitive]) != nil {
                    plain += " "
                    index = end + 1
                    continue
                }
            }
            plain.append(character)
            index += 1
        }
        flush()
        return pieces
    }

    private static func marks(_ sign: Character, _ count: Int) -> NoteFormat.Marks? {
        if sign == "~" { return count == 2 ? .strikethrough : nil }
        return switch count {
        case 1: .italic
        case 2: .bold
        case 3: [.bold, .italic]
        default: nil
        }
    }

    private static func isWord(_ character: Character?) -> Bool {
        character.map { $0.isASCII && ($0.isLetter || $0.isNumber) } ?? false
    }

    /// Where the signs that end what `count` of them began start. Signs inside of a word, as in snake_case or 2*3*4, are none.
    private static func closing(in text: [Character], from start: Int, sign: Character, count: Int, before: Character?) -> Int? {
        guard start < text.count, !text[start].isWhitespace, sign == "~" || count > 1 && sign == "*" || !isWord(before) else { return nil }
        var index = start
        while index < text.count {
            if text[index] == "\\" { index += 2; continue }
            if text[index] == "`" {
                var length = 0
                while index + length < text.count, text[index + length] == "`" { length += 1 }
                index = codeEnd(in: text, from: index + length, count: length).map { $0 + length } ?? index + length
                continue
            }
            guard text[index] == sign else { index += 1; continue }
            var end = index
            while end < text.count, text[end] == sign { end += 1 }
            let length = end - index, next = end < text.count ? text[end] : nil
            let fits = length == count || length == 3 && count < 3
            if fits, index > start, !text[index - 1].isWhitespace, sign == "~" || count > 1 && sign == "*" || !isWord(next) { return end - count }
            index = end
        }
        return nil
    }

    private static func codeEnd(in text: [Character], from start: Int, count: Int) -> Int? {
        var index = start
        while index < text.count {
            guard text[index] == "`" else { index += 1; continue }
            var end = index
            while end < text.count, text[end] == "`" { end += 1 }
            if end - index == count { return index }
            index = end
        }
        return nil
    }

    /// `start` is at the opening bracket.
    private static func link(in text: [Character], from start: Int) -> (title: [Character], address: String, end: Int)? {
        func end(from start: Int, _ open: Character, _ close: Character) -> Int? {
            var depth = 0, index = start
            while index < text.count {
                if text[index] == "\\" { index += 2; continue }
                if text[index] == open { depth += 1 }
                if text[index] == close {
                    depth -= 1
                    if depth == 0 { return index }
                }
                index += 1
            }
            return nil
        }
        guard let title = end(from: start, "[", "]"), title + 1 < text.count, text[title + 1] == "(",
              let last = end(from: title + 1, "(", ")") else { return nil }
        // A title in quotes may follow the address.
        var address = String(text[(title + 2)..<last]).trimmingCharacters(in: .whitespaces)
        address = address.replacingOccurrences(of: "\\s+[\"'(].*$", with: "", options: .regularExpression)
        if address.hasPrefix("<"), address.hasSuffix(">") { address = String(address.dropFirst().dropLast()) }
        guard !address.isEmpty, !address.contains(where: \.isWhitespace) else { return nil }
        return (Array(text[(start + 1)..<title]), address, last + 1)
    }
}

/// Puts a formatted note together line by line, the way it is stored.
struct NoteBuilder {
    struct Piece: Equatable {
        var text: String
        var style: NoteFormat.Style
        init(_ text: String, _ style: NoteFormat.Style = .init()) {
            self.text = text
            self.style = style
        }
    }

    static let rule = String(repeating: "─", count: 16)
    static let bullets = [(sign: "•", kind: "{disc}"), (sign: "◦", kind: "{circle}"), (sign: "▪", kind: "{square}")]

    private(set) var text = ""
    private var length = 0
    private var format = NoteFormat()

    mutating func line(_ pieces: [Piece], block: NoteFormat.Block? = nil, item: (marker: String, levels: [String])? = nil) {
        if let item {
            format.items.append(.init(start: length, levels: item.levels))
            append(.init(String(repeating: "    ", count: item.levels.count - 1) + item.marker + " "))
        }
        for var piece in pieces {
            piece.style.block = block
            // The font of a heading is bold already.
            if block?.isHeading == true { piece.style.marks.remove(.bold) }
            if block == .code { piece.style = .init(block: .code) }
            append(piece)
        }
        append(.init("\n", .init(block: block)))
    }

    mutating func row(_ cells: [[Piece]]) {
        line(Array(cells.map { cell in cell.map { Piece($0.text.replacingOccurrences(of: "\t", with: " "), $0.style) } }
            .joined(separator: [Piece("\t")])), block: .table)
    }

    private mutating func append(_ piece: Piece) {
        let count = piece.text.utf16.count
        guard count > 0 else { return }
        if !piece.style.isPlain {
            if let last = format.runs.last, last.end == length, last.style == piece.style {
                format.runs[format.runs.count - 1].length += count
            } else {
                format.runs.append(.init(start: length, length: count, style: piece.style))
            }
        }
        text += piece.text
        length += count
    }

    func result(endsWithBreak: Bool) -> (text: String, format: NoteFormat) {
        let text = endsWithBreak || !text.hasSuffix("\n") ? text : String(text.dropLast())
        return (text, format.valid(for: text))
    }
}
