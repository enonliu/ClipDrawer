import AppKit
import ClipDrawerCore

extension NSAttributedString.Key {
    /// The `NoteFormat.Block` a line is, by name.
    static let noteBlock = NSAttributedString.Key("clipdrawer.block")
    /// Set on code within a line.
    static let noteCode = NSAttributedString.Key("clipdrawer.code")
}

/// Conversion between a note and what the text view shows. Only what `NoteFormat` knows is kept.
@MainActor
enum NoteText {
    static let paragraph: NSParagraphStyle = {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = 5
        return style
    }()

    static func attributed(_ text: String, _ format: NoteFormat) -> NSAttributedString {
        let styled = StyledText(text: text, format: format)
        let result = NSMutableAttributedString(string: styled.string, attributes: [.font: RichText.bodyFont, .paragraphStyle: paragraph])
        for run in styled.runs {
            var attributes: [NSAttributedString.Key: Any] = [:]
            let marks = run.style.marks, block = run.style.block, isCode = marks.contains(.code) || block == .code
            let size = size(of: block) - (isCode ? 1.5 : 0)
            let bold = marks.contains(.bold) || block?.isHeading == true, italic = marks.contains(.italic)
            attributes[.font] = RichText.systemFont(size, bold: bold, italic: italic, code: isCode)
            if isCode || block?.isHeading == true {
                // For pasting into other apps, which do not know the system fonts.
                attributes[RichText.savedFont] = NSFont(name: isCode ? "Menlo" : bold ? "Helvetica-Bold" : "Helvetica", size: size - 1)
            }
            attributes[.noteBlock] = block?.rawValue
            if marks.contains(.code), block != .code {
                attributes[.noteCode] = true
                attributes[.backgroundColor] = codeGround
            }
            if marks.contains(.underline) { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            if marks.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            attributes[.foregroundColor] = run.style.color.map(RichText.color) ?? (block == .quote ? .secondaryLabelColor : nil)
            attributes[.link] = run.style.link.flatMap { URL(string: $0) }
            result.addAttributes(attributes, range: NSRange(location: run.start, length: run.length))
        }
        styleBlocks(result)
        // Items that follow each other share their lists, or Return would start counting again.
        var previous: (end: Int, levels: [String], lists: [NSTextList])?
        for item in styled.items {
            let range = (styled.string as NSString).paragraphRange(for: NSRange(location: item.start, length: 0))
            var lists: [NSTextList] = []
            if let previous, previous.end == range.location {
                lists = zip(zip(previous.levels, item.levels).prefix { $0 == $1 }, previous.lists).map(\.1)
            }
            for level in item.levels.dropFirst(lists.count) {
                let list = NSTextList(markerFormat: .init(rawValue: level), options: 0)
                if let number = Int((styled.string as NSString).substring(with: range).dropFirst().prefix { $0.isNumber }), level.contains("{decimal}") {
                    list.startingItemNumber = number
                }
                lists.append(list)
            }
            previous = (NSMaxRange(range), item.levels, lists)
            result.addAttribute(.paragraphStyle, value: RichText.listStyle(lists, paragraph), range: range)
            // The box in the text decides, since another app may have changed it.
            if let line = Checklist.line(at: item.start, in: result) {
                result.addAttribute(.paragraphStyle, value: RichText.listStyle(lists.dropLast() + [Checklist.list(done: line.isDone)], paragraph), range: range)
                Checklist.style(result, in: range)
            }
        }
        return result
    }

    // MARK: Blocks

    static let codeGround = NSColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: 0.2)

    static let betweenBlocks: CGFloat = 10

    private static func size(of block: NoteFormat.Block?) -> CGFloat {
        switch block {
        case .heading1: 22
        case .heading2: 19
        case .heading3: 16.5
        default: RichText.size
        }
    }

    nonisolated static func block(_ attributes: [NSAttributedString.Key: Any]) -> NoteFormat.Block? {
        (attributes[.noteBlock] as? String).flatMap(NoteFormat.Block.init)
    }

    static func isCode(_ attributes: [NSAttributedString.Key: Any]) -> Bool { attributes[.noteCode] != nil || block(attributes) == .code }

    /// Gives whole lines the room their kind needs, and the rows of each table the same columns.
    private static func styleBlocks(_ result: NSMutableAttributedString) {
        let text = result.string as NSString
        var location = 0, rows: [NSRange] = [], above: NoteFormat.Block?
        func finishTable() {
            guard !rows.isEmpty else { return }
            var widths: [CGFloat] = []
            for row in rows {
                var start = row.location
                for (column, cell) in text.substring(with: row).trimmingCharacters(in: .newlines).components(separatedBy: "\t").enumerated() {
                    let length = (cell as NSString).length
                    if column == widths.count { widths.append(0) }
                    widths[column] = max(widths[column], ceil(result.attributedSubstring(from: NSRange(location: start, length: length)).size().width))
                    start += length + 1
                }
            }
            let style = paragraph.mutableCopy() as! NSMutableParagraphStyle
            var position: CGFloat = 0
            style.tabStops = widths.dropLast().map { width in
                position += width + 20
                return NSTextTab(textAlignment: .left, location: position)
            }
            style.headIndent = 12
            for row in rows { result.addAttribute(.paragraphStyle, value: style, range: row) }
            rows = []
        }
        while location < text.length {
            let line = text.paragraphRange(for: NSRange(location: location, length: 0))
            location = NSMaxRange(line)
            let block = block(result.attributes(at: line.location, effectiveRange: nil)), before = above
            above = block
            if block == .table { rows.append(line); continue }
            finishTable()
            guard let block else { continue }
            let style = paragraph.mutableCopy() as! NSMutableParagraphStyle
            switch block {
            case .heading1, .heading2, .heading3: style.paragraphSpacing = 3
            case .quote: (style.firstLineHeadIndent, style.headIndent) = (14, 14)
            case .code: (style.firstLineHeadIndent, style.headIndent, style.tailIndent) = (10, 10, -10)
            case .table: break
            }
            // Their grounds would touch.
            if block == .code && before == .quote || block == .quote && before == .code { style.paragraphSpacingBefore = betweenBlocks }
            result.addAttribute(.paragraphStyle, value: style, range: line)
        }
        finishTable()
    }

    /// Lines that have a format already keep it.
    static func formattingMarkdown(in source: NSAttributedString) -> NSAttributedString {
        let text = source.string as NSString, result = NSMutableAttributedString()
        var plain = "", location = 0
        func finish() {
            if !plain.isEmpty {
                let (text, format) = Markdown.parse(plain)
                result.append(attributed(text, format))
            }
            plain = ""
        }
        while location < text.length {
            let line = text.paragraphRange(for: NSRange(location: location, length: 0))
            let content = source.attributedSubstring(from: line), styled = read(content)
            if styled.items.isEmpty, styled.runs.allSatisfy(\.style.isPlain) {
                plain += content.string
            } else {
                finish()
                result.append(content)
            }
            location = NSMaxRange(line)
        }
        finish()
        return result
    }

    static func read(_ source: NSAttributedString) -> StyledText {
        let string = source.string as NSString
        var result = StyledText(string: source.string, runs: [], items: [])
        source.enumerateAttributes(in: NSRange(location: 0, length: source.length)) { attributes, range, _ in
            result.runs.append(.init(start: range.location, length: range.length, style: style(attributes)))
        }
        var location = 0
        while location < string.length {
            if let paragraph = source.attribute(.paragraphStyle, at: location, effectiveRange: nil) as? NSParagraphStyle,
               !paragraph.textLists.isEmpty {
                result.items.append(.init(start: location, levels: paragraph.textLists.map(\.markerFormat.rawValue)))
            }
            location = NSMaxRange(string.paragraphRange(for: NSRange(location: location, length: 0)))
        }
        return result
    }

    private static func style(_ attributes: [NSAttributedString.Key: Any]) -> NoteFormat.Style {
        var style = NoteFormat.Style()
        style.block = block(attributes)
        if attributes[.noteCode] != nil { style.marks.insert(.code) }
        // A heading is always bold.
        if RichText.has(.boldFontMask, attributes), style.block?.isHeading != true { style.marks.insert(.bold) }
        if RichText.has(.italicFontMask, attributes) { style.marks.insert(.italic) }
        if (attributes[.underlineStyle] as? Int ?? 0) != 0 { style.marks.insert(.underline) }
        if (attributes[.strikethroughStyle] as? Int ?? 0) != 0 { style.marks.insert(.strikethrough) }
        style.color = (attributes[.foregroundColor] as? NSColor).flatMap(color)
        style.link = (attributes[.link] as? URL)?.absoluteString ?? attributes[.link] as? String
        return style
    }

    /// Other colors, such as the black that most apps put on everything, are not kept.
    private static func color(_ color: NSColor) -> NoteFormat.Color? {
        guard let color = color.usingColorSpace(.sRGB) else { return nil }
        return [NoteFormat.Color.orange, .blue].first { name in
            let known = RichText.color(name)
            return abs(known.redComponent - color.redComponent) < 0.02 && abs(known.greenComponent - color.greenComponent) < 0.02
                && abs(known.blueComponent - color.blueComponent) < 0.02
        }
    }

    /// What was copied from a note, as only notes know it.
    struct Copied: Codable {
        static let type = NSPasteboard.PasteboardType("com.enonliu.clipdrawer.note")
        var text: String
        var format: NoteFormat
    }

    /// What to paste into a note, or nil for plain text. Markdown is shown the way it is meant, and so is a document
    /// copied from a page. Otherwise the format counts only when it belongs to exactly the plain text:
    /// web pages often have other spaces and dashes in the formatted version, which would break a command.
    static func pasted(from pasteboard: NSPasteboard) -> NSAttributedString? {
        func rich(_ type: NSPasteboard.PasteboardType) -> Data? {
            pasteboard.data(forType: type).flatMap { $0.count <= 1_000_000 ? $0 : nil }
        }
        guard let plain = pasteboard.string(forType: .string), !plain.isEmpty else { return nil }
        if let copied = pasteboard.data(forType: Copied.type).flatMap({ try? JSONDecoder().decode(Copied.self, from: $0) }), copied.text == plain,
           !copied.format.isEmpty { return attributed(copied.text, copied.format) }
        if plain.utf16.count <= 200_000 {
            if Markdown.isLikely(plain) {
                let (text, format) = Markdown.parse(plain)
                return attributed(text, format)
            }
            if let html = rich(.html).flatMap({ String(data: $0, encoding: .utf8) }),
               let (text, format) = PageText.parse(html: html, plain: plain) { return attributed(text, format) }
        }
        let rtf = rich(.rtf), html = rtf == nil ? rich(.html) : nil
        guard rtf != nil || html != nil else { return nil }
        let source = RichText.load(text: plain, rtf: rtf, html: html)
        var (text, format) = read(source).stored()
        if text.hasSuffix("\n"), !plain.hasSuffix("\n") {
            let shorter = String(text.dropLast())
            format = format.adapted(from: text, to: shorter)
            text = shorter
        }
        guard !format.isEmpty, text == plain || source.string == plain else { return nil }
        return attributed(text, format)
    }
}
