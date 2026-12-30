import AppKit
import ClipDrawerCore
import SwiftUI

/// Conversion between stored clipboard data and editable text.
@MainActor
enum RichText {
    struct Content {
        var text: String
        var rtf: Data?
        var html: Data?
    }

    /// Editors show everything in the system font, large enough to read. What a text is saved with is another matter:
    /// each part keeps the font it came with, as `savedFont`, and gets it back when saved.
    static let size: CGFloat = 15
    static let bodyFont = NSFont.systemFont(ofSize: size)
    static let savedFont = NSAttributedString.Key("clipdrawer.savedFont")
    /// Where the system font has no glyph, AppKit puts in another font and leaves the one asked for here.
    private static let askedFont = NSAttributedString.Key("NSOriginalFont")

    /// The font of text written here. Every Mac app and Word knows it; the system font's private name would not travel.
    static let baseFont = NSFont(name: "Helvetica", size: 14) ?? .systemFont(ofSize: 14)
    /// Dark enough for a white page; the dark theme shows them lighter.
    static func color(_ color: NoteFormat.Color) -> NSColor {
        switch color {
        case .orange: NSColor(srgbRed: 0.78, green: 0.5, blue: 0, alpha: 1)
        case .blue: NSColor(srgbRed: 0.18, green: 0.435, blue: 0.91, alpha: 1)
        }
    }

    static let bullet = "\t•\t"

    static func load(text: String, rtf: Data?, html: Data?) -> NSAttributedString {
        if let rtf, let rich = NSAttributedString(rtf: rtf, documentAttributes: nil), rich.length > 0 { return rich }
        if let html, let rich = attributed(html: html), rich.length > 0 { return rich }
        return NSAttributedString(string: text, attributes: [.font: baseFont])
    }

    static func listStyle(_ lists: [NSTextList], _ base: NSParagraphStyle) -> NSParagraphStyle {
        let style = base.mutableCopy() as! NSMutableParagraphStyle
        let indent = CGFloat(lists.count - 1) * 20
        style.textLists = lists
        style.tabStops = [NSTextTab(textAlignment: .left, location: 11 + indent), NSTextTab(textAlignment: .natural, location: 28 + indent)]
        style.headIndent = 28 + indent
        return style
    }

    static func systemFont(_ size: CGFloat, bold: Bool, italic: Bool, code: Bool = false) -> NSFont {
        let font = code ? NSFont.monospacedSystemFont(ofSize: size, weight: .regular) : .systemFont(ofSize: size)
        var traits: NSFontDescriptor.SymbolicTraits = []
        if bold { traits.insert(.bold) }
        if italic { traits.insert(.italic) }
        return traits.isEmpty ? font : NSFont(descriptor: font.fontDescriptor.withSymbolicTraits(traits), size: size) ?? font
    }

    static func font(in attributes: [NSAttributedString.Key: Any]) -> NSFont {
        attributes[askedFont] as? NSFont ?? attributes[.font] as? NSFont ?? bodyFont
    }

    static func has(_ trait: NSFontTraitMask, _ attributes: [NSAttributedString.Key: Any]) -> Bool {
        NSFontManager.shared.traits(of: font(in: attributes)).contains(trait)
    }

    static func set(_ font: NSFont, in attributes: inout [NSAttributedString.Key: Any]) {
        attributes[.font] = font
        attributes[askedFont] = nil
    }

    /// For the editor: the same text in the system font. Headings stay larger.
    static func shown(_ stored: NSAttributedString) -> NSAttributedString {
        mapped(stored) { attributes in
            let font = font(in: attributes)
            attributes[savedFont] = font
            set(systemFont(max(size, font.pointSize), bold: has(.boldFontMask, attributes), italic: has(.italicFontMask, attributes)),
                in: &attributes)
        }
    }

    /// For saving: the original fonts again, bold and italic as they are now.
    static func stored(_ shown: NSAttributedString) -> NSAttributedString {
        let manager = NSFontManager.shared
        return mapped(shown) { attributes in
            var font = attributes[savedFont] as? NSFont ?? baseFont
            for trait in [NSFontTraitMask.boldFontMask, .italicFontMask] {
                let wanted = has(trait, attributes)
                if manager.traits(of: font).contains(trait) == wanted { continue }
                font = wanted ? manager.convert(font, toHaveTrait: trait) : manager.convert(font, toNotHaveTrait: trait)
            }
            set(font, in: &attributes)
            attributes[savedFont] = nil
        }
    }

    private static func mapped(_ source: NSAttributedString,
                               _ change: (inout [NSAttributedString.Key: Any]) -> Void) -> NSAttributedString {
        let result = NSMutableAttributedString(attributedString: source)
        source.enumerateAttributes(in: NSRange(location: 0, length: source.length)) { attributes, range, _ in
            var changed = attributes
            change(&changed)
            result.setAttributes(changed, range: range)
        }
        return result
    }

    static func content(of source: NSAttributedString) -> Content {
        let range = NSRange(location: 0, length: source.length)
        // List markers are part of the text, set off by tabs in the view only.
        let text = NoteText.read(source).stored().text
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

/// A text view with what a formatting toolbar needs. Subclasses and callers decide what is loaded and saved.
@MainActor
public class RichTextSession: ObservableObject {
    @Published var isDirty = false
    /// Tells the toolbar to look at the selection again.
    @Published var selectionChanges = 0
    /// Owned by the session so its text can outlive the view.
    let view: FocusingTextView
    let scroll: NSScrollView
    /// Its own. The window's would keep every text that was ever edited, and ⌘Z in one would replay typing from another.
    let undoManager = UndoManager()
    /// Of text without any format.
    let plainAttributes: [NSAttributedString.Key: Any]
    var hasChecklists: Bool { view.hasChecklists }

    init(paragraph: NSParagraphStyle? = nil, hasChecklists: Bool = false) {
        var attributes: [NSAttributedString.Key: Any] = [.font: RichText.bodyFont]
        attributes[.paragraphStyle] = paragraph
        plainAttributes = attributes
        scroll = FocusingTextView.inScrollView()
        view = scroll.documentView as! FocusingTextView
        view.isRichText = true
        view.hasChecklists = hasChecklists
        view.importsGraphics = false
        view.allowsUndo = true
        // Shows colors chosen for a white page legibly in the dark theme, without changing them.
        view.usesAdaptiveColorMappingForDarkAppearance = true
        view.insertionPointColor = NSColor(DS.Palette.amber)
        view.typingAttributes = attributes
        // Not menu or button shortcuts: two editors can be open, and only the one with the keyboard is meant.
        view.formatShortcut = { [weak self] key in
            switch key {
            case "b": self?.toggle(.boldFontMask)
            case "i": self?.toggle(.italicFontMask)
            case "u": self?.toggle(.underlineStyle)
            default: return false
            }
            return true
        }
    }

    func show(_ content: NSAttributedString) {
        view.textStorage?.setAttributedString(content)
        if content.length == 0 { view.typingAttributes = plainAttributes }
    }

    // MARK: Formatting

    func isOn(_ trait: NSFontTraitMask) -> Bool {
        RichText.has(trait, attributes)
    }

    func isOn(_ key: NSAttributedString.Key) -> Bool { (attributes[key] as? Int ?? 0) != 0 }

    var isList: Bool { !((attributes[.paragraphStyle] as? NSParagraphStyle)?.textLists ?? []).isEmpty && !isChecklist }

    var isChecklist: Bool {
        guard hasChecklists, let storage = view.textStorage else { return false }
        return Checklist.line(at: view.selectedRange().location, in: storage) != nil
    }

    var link: String { (attributes[.link] as? URL)?.absoluteString ?? attributes[.link] as? String ?? "" }

    /// What the start of the selection looks like, or what typing would.
    private var attributes: [NSAttributedString.Key: Any] {
        let range = view.selectedRange()
        guard range.length > 0, let storage = view.textStorage else { return view.typingAttributes }
        return storage.attributes(at: range.location, effectiveRange: nil)
    }

    func toggle(_ trait: NSFontTraitMask) {
        let on = isOn(trait)
        change { attributes in
            let bold = trait == .boldFontMask ? !on : RichText.has(.boldFontMask, attributes)
            let italic = trait == .italicFontMask ? !on : RichText.has(.italicFontMask, attributes)
            let font = RichText.systemFont(RichText.font(in: attributes).pointSize, bold: bold, italic: italic, code: NoteText.isCode(attributes))
            RichText.set(font, in: &attributes)
        }
    }

    func toggle(_ key: NSAttributedString.Key) {
        let on = isOn(key)
        change { $0[key] = on ? nil : NSUnderlineStyle.single.rawValue }
    }

    /// Shows what is written as Markdown the way it is meant, in the selected lines or else everywhere.
    func formatMarkdown() {
        guard let storage = view.textStorage, storage.length > 0 else { return }
        let selection = view.selectedRange(), text = storage.string as NSString
        let range = selection.length > 0 ? text.paragraphRange(for: selection) : NSRange(location: 0, length: text.length)
        let old = storage.attributedSubstring(from: range), new = NoteText.formattingMarkdown(in: old)
        guard new.string != old.string || NoteText.read(new).stored().format != NoteText.read(old).stored().format else { return NSSound.beep() }
        view.breakUndoCoalescing()
        guard view.shouldChangeText(in: range, replacementString: new.string) else { return }
        storage.replaceCharacters(in: range, with: new)
        view.didChangeText()
        view.breakUndoCoalescing()
        view.setSelectedRange(NSRange(location: range.location + new.length - (new.string.hasSuffix("\n") ? 1 : 0), length: 0))
        selectionChanges += 1
    }

    func setColor(_ color: NSColor?) { change { $0[.foregroundColor] = color } }

    /// Without a selection this formats everything, which is what one wants after pasting.
    func clearFormatting() {
        let plain = plainAttributes
        if view.selectedRange().length == 0 {
            view.setSelectedRange(NSRange(location: 0, length: view.textStorage?.length ?? 0))
        }
        change { attributes in
            let paragraph = attributes[.paragraphStyle] as? NSParagraphStyle
            attributes = plain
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
        if hasChecklists { Checklist.style(storage, in: range) }
        storage.endEditing()
        view.didChangeText()
        selectionChanges += 1
    }

    /// With `boxes` the lines get boxes to tick instead of bullets.
    func toggleList(boxes: Bool = false) {
        guard let storage = view.textStorage else { return }
        let text = storage.string as NSString
        let selected = view.selectedRange()
        let range = text.paragraphRange(for: selected)
        let remove = boxes ? isChecklist : isList
        let result = NSMutableAttributedString(attributedString: storage.attributedSubstring(from: range))
        let list = boxes ? Checklist.list(done: false) : NSTextList(markerFormat: .disc, options: 0)
        let base = plainAttributes[.paragraphStyle] as? NSParagraphStyle ?? NSParagraphStyle()
        let style = remove ? base : RichText.listStyle([list], base)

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
            if hasChecklists, let line = Checklist.line(at: start, in: result), line.isDone {
                result.removeAttribute(.strikethroughStyle, range: line.content)
            }
            if marker.location != NSNotFound { result.deleteCharacters(in: marker) }
            if !remove {
                var attributes = start < result.length ? result.attributes(at: start, effectiveRange: nil) : view.typingAttributes
                attributes[.link] = nil
                result.insert(NSAttributedString(string: boxes ? Checklist.marker(done: false) : RichText.bullet, attributes: attributes), at: start)
            }
        }
        result.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: result.length))
        if boxes && !remove { Checklist.style(result, in: NSRange(location: 0, length: result.length)) }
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

/// Edits a copied text.
@MainActor
public final class TextEditSession: RichTextSession {
    let itemID: UUID
    let hasOriginal: Bool
    let source: String

    init(item: ClipItem, content: NSAttributedString) {
        itemID = item.id
        hasOriginal = item.originalText != nil
        source = [item.sourceName.map { L("来自 \($0)", "From \($0)") }, DateLabel.ago(item.copiedAt, now: Date())]
            .compactMap { $0 }.joined(separator: " · ")
        super.init()
        show(RichText.shown(content))
    }

    var content: RichText.Content { RichText.content(of: RichText.stored(view.textStorage ?? NSTextStorage())) }
}
