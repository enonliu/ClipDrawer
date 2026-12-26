import AppKit
import ClipDrawerCore

/// Conversion between stored clipboard data and editable text.
@MainActor
enum RichText {
    struct Content {
        var text: String
        var rtf: Data?
        var html: Data?
    }

    /// A font every Mac app and Word knows. The system font's private name would not travel.
    static let baseFont = NSFont(name: "Helvetica", size: 14) ?? .systemFont(ofSize: 14)
    static let bullet = "\t•\t"

    static func load(text: String, rtf: Data?, html: Data?) -> NSAttributedString {
        if let rtf, let rich = NSAttributedString(rtf: rtf, documentAttributes: nil), rich.length > 0 { return rich }
        if let html, let rich = attributed(html: html), rich.length > 0 { return rich }
        return NSAttributedString(string: text, attributes: [.font: baseFont])
    }

    static func content(of source: NSAttributedString) -> Content {
        let range = NSRange(location: 0, length: source.length)
        // List markers are part of the text, set off by tabs.
        let text = source.string
            .replacingOccurrences(of: "(?m)^\\t([^\\t\\n]{1,4})\\t", with: "$1 ", options: .regularExpression)
            .replacingOccurrences(of: "\u{FFFC}", with: "")
        return Content(
            text: text,
            rtf: try? source.data(from: range, documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]),
            html: try? source.data(from: range, documentAttributes: [
                .documentType: NSAttributedString.DocumentType.html,
                .characterEncoding: String.Encoding.utf8.rawValue,
            ]))
    }

    private static func attributed(html: Data) -> NSAttributedString? {
        guard let source = String(data: html, encoding: .utf8) else { return nil }
        return try? NSAttributedString(
            data: Data(withoutExternalContent(source).utf8),
            options: [.documentType: NSAttributedString.DocumentType.html,
                      .characterEncoding: String.Encoding.utf8.rawValue],
            documentAttributes: nil)
    }

    /// The HTML importer loads whatever a page refers to. ClipDrawer stays offline, so those parts go.
    static func withoutExternalContent(_ html: String) -> String {
        var result = html
        for pattern in [
            "(?is)<(script|style|iframe|object|video|audio|svg|picture|template)\\b.*?</\\1\\s*>",
            "(?is)<(script|style|iframe|object|video|audio|svg|picture|source|img|link|base|embed|input|frame|meta|image)\\b[^>]*>",
            "(?i)\\s(background|src|srcset|poster)\\s*=\\s*(\"[^\"]*\"|'[^']*'|[^\\s>]+)",
            "(?i)(url|image-set|image)\\s*\\([^)]*\\)",
            "(?i)@import[^;]*;?",
        ] {
            result = result.replacingOccurrences(of: pattern, with: "", options: .regularExpression)
        }
        return result
    }
}

@MainActor
public final class TextEditSession: ObservableObject {
    let itemID: UUID
    let hasOriginal: Bool
    let source: String
    let initial: NSAttributedString
    @Published var isDirty = false
    /// Tells the toolbar to look at the selection again.
    @Published var selectionChanges = 0
    /// Owned by the session so its text outlives the view when the drawer closes.
    let view: NSTextView
    let scroll: NSScrollView

    init(item: ClipItem, content: NSAttributedString) {
        itemID = item.id
        hasOriginal = item.originalText != nil
        source = [item.sourceName.map { "来自 \($0)" }, DateLabel.ago(item.copiedAt, now: Date())]
            .compactMap { $0 }.joined(separator: " · ")
        initial = content
        scroll = NSTextView.scrollableTextView()
        view = scroll.documentView as! NSTextView
        view.isRichText = true
        view.importsGraphics = false
        view.allowsUndo = true
        // Shows colors chosen for a white page legibly in the dark theme, without changing them.
        view.usesAdaptiveColorMappingForDarkAppearance = true
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticSpellingCorrectionEnabled = false
        view.textStorage?.setAttributedString(content)
        if content.length == 0 { view.typingAttributes = [.font: RichText.baseFont] }
    }

    var content: RichText.Content { RichText.content(of: view.textStorage ?? NSTextStorage()) }

    // MARK: Formatting

    func isOn(_ trait: NSFontTraitMask) -> Bool {
        guard let font = attributes[.font] as? NSFont else { return false }
        return NSFontManager.shared.traits(of: font).contains(trait)
    }

    func isOn(_ key: NSAttributedString.Key) -> Bool { (attributes[key] as? Int ?? 0) != 0 }

    var isList: Bool { !((attributes[.paragraphStyle] as? NSParagraphStyle)?.textLists ?? []).isEmpty }

    var link: String { (attributes[.link] as? URL)?.absoluteString ?? attributes[.link] as? String ?? "" }

    /// What the start of the selection looks like, or what typing would.
    private var attributes: [NSAttributedString.Key: Any] {
        let range = view.selectedRange()
        guard range.length > 0, let storage = view.textStorage else { return view.typingAttributes }
        return storage.attributes(at: range.location, effectiveRange: nil)
    }

    func toggle(_ trait: NSFontTraitMask) {
        let manager = NSFontManager.shared, on = isOn(trait)
        change { attributes in
            let font = attributes[.font] as? NSFont ?? RichText.baseFont
            attributes[.font] = on ? manager.convert(font, toNotHaveTrait: trait) : manager.convert(font, toHaveTrait: trait)
        }
    }

    func toggle(_ key: NSAttributedString.Key) {
        let on = isOn(key)
        change { $0[key] = on ? nil : NSUnderlineStyle.single.rawValue }
    }

    func setColor(_ color: NSColor?) { change { $0[.foregroundColor] = color } }

    /// Without a selection this formats everything, which is what one wants after pasting.
    func clearFormatting() {
        if view.selectedRange().length == 0 {
            view.setSelectedRange(NSRange(location: 0, length: view.textStorage?.length ?? 0))
        }
        change { attributes in
            let paragraph = attributes[.paragraphStyle] as? NSParagraphStyle
            attributes = [.font: RichText.baseFont]
            // A list keeps its bullets: they are content, not decoration.
            if let paragraph, !paragraph.textLists.isEmpty { attributes[.paragraphStyle] = paragraph }
        }
    }

    /// Returns nil for something that is not a web or mail address.
    static func url(from text: String) -> URL? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        if text.range(of: "^(https?://|mailto:)", options: [.regularExpression, .caseInsensitive]) != nil {
            return URL(string: text)
        }
        if text.contains("@"), !text.contains("/") { return URL(string: "mailto:\(text)") }
        return text.contains(".") ? URL(string: "https://\(text)") : nil
    }

    func setLink(_ url: URL?) {
        guard view.selectedRange().length > 0 else { return }
        change { $0[.link] = url }
    }

    private func change(_ update: (inout [NSAttributedString.Key: Any]) -> Void) {
        let range = view.selectedRange()
        guard range.length > 0, let storage = view.textStorage else {
            var typing = view.typingAttributes
            update(&typing)
            view.typingAttributes = typing
            selectionChanges += 1
            return
        }
        guard view.shouldChangeText(in: range, replacementString: nil) else { return }
        storage.beginEditing()
        var runs: [(NSRange, [NSAttributedString.Key: Any])] = []
        storage.enumerateAttributes(in: range) { attributes, run, _ in runs.append((run, attributes)) }
        for (run, attributes) in runs {
            var changed = attributes
            update(&changed)
            storage.setAttributes(changed, range: run)
        }
        storage.endEditing()
        view.didChangeText()
        selectionChanges += 1
    }

    func toggleList() {
        guard let storage = view.textStorage else { return }
        let text = storage.string as NSString
        let selected = view.selectedRange()
        let range = text.paragraphRange(for: selected)
        let remove = isList
        let result = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: range))
        let list = NSTextList(markerFormat: .disc, options: 0)
        let style = NSMutableParagraphStyle()
        if !remove {
            style.textLists = [list]
            style.tabStops = [NSTextTab(textAlignment: .left, location: 11), NSTextTab(textAlignment: .natural, location: 28)]
            style.headIndent = 28
        }

        var starts: [Int] = []
        var location = 0
        let content = result.string as NSString
        repeat {
            starts.append(location)
            location = NSMaxRange(content.paragraphRange(for: NSRange(location: location, length: 0)))
        } while location < content.length
        // From the end, so earlier positions stay valid.
        for start in starts.reversed() {
            let current = result.string as NSString
            let paragraph = current.paragraphRange(for: NSRange(location: start, length: 0))
            let marker = current.range(of: "^\\t[^\\t\\n]{1,4}\\t", options: .regularExpression, range: paragraph)
            if marker.location != NSNotFound { result.deleteCharacters(in: marker) }
            if !remove {
                var attributes = start < result.length ? result.attributes(at: start, effectiveRange: nil) : view.typingAttributes
                attributes[.link] = nil
                result.insert(NSAttributedString(string: RichText.bullet, attributes: attributes), at: start)
            }
        }
        result.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: result.length))
        guard view.shouldChangeText(in: range, replacementString: result.string) else { return }
        storage.replaceCharacters(in: range, with: result)
        view.didChangeText()
        view.typingAttributes[.paragraphStyle] = style
        // The end of what was selected, without a final line break.
        let end = range.location + result.length - (result.string.hasSuffix("\n") ? 1 : 0)
        view.setSelectedRange(selected.length == 0 ? NSRange(location: end, length: 0)
            : NSRange(location: range.location, length: end - range.location))
        selectionChanges += 1
    }
}
