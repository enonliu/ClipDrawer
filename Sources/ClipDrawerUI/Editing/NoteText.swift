import AppKit
import ClipDrawerCore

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
            let marks = run.style.marks
            attributes[.font] = RichText.systemFont(RichText.size, bold: marks.contains(.bold), italic: marks.contains(.italic))
            if marks.contains(.underline) { attributes[.underlineStyle] = NSUnderlineStyle.single.rawValue }
            if marks.contains(.strikethrough) { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
            attributes[.foregroundColor] = run.style.color.map(RichText.color)
            attributes[.link] = run.style.link.flatMap { URL(string: $0) }
            result.addAttributes(attributes, range: NSRange(location: run.start, length: run.length))
        }
        for item in styled.items {
            let lists = item.levels.map { NSTextList(markerFormat: .init(rawValue: $0), options: 0) }
            let range = (styled.string as NSString).paragraphRange(for: NSRange(location: item.start, length: 0))
            result.addAttribute(.paragraphStyle, value: RichText.listStyle(lists, paragraph), range: range)
            // The box in the text decides, since another app may have changed it.
            if let line = Checklist.line(at: item.start, in: result) {
                result.addAttribute(.paragraphStyle, value: RichText.listStyle(lists.dropLast() + [Checklist.list(done: line.isDone)], paragraph), range: range)
                Checklist.style(result, in: range)
            }
        }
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
        if RichText.has(.boldFontMask, attributes) { style.marks.insert(.bold) }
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

    /// What to paste into a note, or nil for plain text. The format counts only when it belongs to exactly the plain text:
    /// web pages often have other spaces and dashes in the formatted version, which would break a command.
    static func pasted(from pasteboard: NSPasteboard) -> NSAttributedString? {
        func rich(_ type: NSPasteboard.PasteboardType) -> Data? {
            pasteboard.data(forType: type).flatMap { $0.count <= 1_000_000 ? $0 : nil }
        }
        guard let plain = pasteboard.string(forType: .string), !plain.isEmpty else { return nil }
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
