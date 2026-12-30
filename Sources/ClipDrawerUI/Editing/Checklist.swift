import AppKit
import ClipDrawerCore

/// Boxes to tick at the start of lines. They are characters of the text, so the note reads well in any app.
/// In the view a tab stands on either side, like around the marker of any other list.
@MainActor
enum Checklist {
    static let open = "☐", done = "☑"

    /// Counts the boxes at the start of lines, in the text as it is stored. Nil without any.
    static func progress(of text: String) -> (done: Int, all: Int)? {
        guard text.contains(open) || text.contains(done) else { return nil }
        let boxes = text.split(whereSeparator: \.isNewline).compactMap { $0.first { !$0.isWhitespace } }.map(String.init)
        let ticked = boxes.count { $0 == done }, all = ticked + boxes.count { $0 == open }
        return all > 0 ? (ticked, all) : nil
    }

    struct Line {
        /// With its line break, if it has one.
        var range: NSRange
        /// The box with the tabs around it.
        var marker: NSRange
        var isDone: Bool
        /// From the box to the line break.
        var content: NSRange
    }

    static func line(at location: Int, in source: NSAttributedString) -> Line? {
        let text = source.string as NSString
        guard location <= text.length else { return nil }
        let range = text.paragraphRange(for: NSRange(location: location, length: 0))
        guard range.length > 0,
              let style = source.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle,
              !style.textLists.isEmpty else { return nil }
        let marker = text.range(of: "\\A\\t[\(open)\(done)]\\t", options: .regularExpression, range: range)
        guard marker.location != NSNotFound else { return nil }
        var end = 0
        text.getParagraphStart(nil, end: nil, contentsEnd: &end, for: range)
        return Line(range: range, marker: marker, isDone: text.substring(with: marker).contains(done),
                    content: NSRange(location: NSMaxRange(marker), length: end - NSMaxRange(marker)))
    }

    static func marker(done isDone: Bool) -> String { "\t\(isDone ? done : open)\t" }

    /// The box itself is the marker, whatever AppKit would number the line with.
    static func list(done isDone: Bool) -> NSTextList { NSTextList(markerFormat: .init(rawValue: isDone ? done : open), options: 0) }

    /// In a font whose boxes are plain and of one size. The one macOS picks may show the ticked box as a picture.
    static let markerFont = NSFont(name: "Apple Symbols", size: 19) ?? RichText.bodyFont

    /// Makes the boxes of the lines in `range` look like boxes. The tabs keep the usual font, for what is typed after them.
    static func style(_ text: NSMutableAttributedString, in range: NSRange) {
        var location = range.location
        while location < min(NSMaxRange(range), text.length) {
            if let line = line(at: location, in: text) {
                text.addAttribute(.font, value: markerFont, range: NSRange(location: line.marker.location + 1, length: 1))
                for key in [NSAttributedString.Key.strikethroughStyle, .underlineStyle, .link, .foregroundColor] {
                    text.removeAttribute(key, range: line.marker)
                }
            }
            location = NSMaxRange((text.string as NSString).paragraphRange(for: NSRange(location: location, length: 0)))
        }
    }
}

extension FocusingTextView {
    private var plainParagraph: NSParagraphStyle { defaultParagraphStyle ?? NSParagraphStyle() }

    private var plainTyping: [NSAttributedString.Key: Any] { [.font: RichText.bodyFont, .paragraphStyle: plainParagraph] }

    private func checkStyle(like style: NSParagraphStyle?, done: Bool) -> NSParagraphStyle {
        let lists = style?.textLists ?? []
        return RichText.listStyle(lists.dropLast() + [Checklist.list(done: done)], plainParagraph)
    }

    var lineAtInsertion: (isEmpty: Bool, isAtEnd: Bool) {
        let text = string as NSString, selection = selectedRange()
        var start = 0, end = 0
        text.getLineStart(&start, end: nil, contentsEnd: &end, for: NSRange(location: selection.location, length: 0))
        return (start == end && selection.length == 0, NSMaxRange(selection) == end)
    }

    /// Lets the empty line with the insertion point be ordinary text.
    func makePlain() {
        let location = selectedRange().location, text = string as NSString
        if let textStorage, location < text.length, text.character(at: location) == 10 {
            let range = NSRange(location: location, length: 1)
            if shouldChangeText(in: range, replacementString: nil) {
                textStorage.setAttributes(plainTyping, range: range)
                didChangeText()
            }
        }
        typingAttributes = plainTyping
    }

    /// Lists, headings and the like are whole lines, so what they are pasted into is divided there.
    func onLinesOfItsOwn(_ content: NSAttributedString) -> NSAttributedString {
        func isLine(_ location: Int) -> Bool {
            let attributes = content.attributes(at: location, effectiveRange: nil)
            return NoteText.block(attributes) != nil || (attributes[.paragraphStyle] as? NSParagraphStyle)?.textLists.isEmpty == false
        }
        guard content.length > 0 else { return content }
        let text = string as NSString, range = rangeForUserTextChange
        let result = NSMutableAttributedString(attributedString: content), lineBreak = NSAttributedString(string: "\n", attributes: plainTyping)
        if NSMaxRange(range) < text.length, text.character(at: NSMaxRange(range)) != 10, !content.string.hasSuffix("\n"), isLine(content.length - 1) {
            result.append(lineBreak)
        }
        if range.location > 0, text.character(at: range.location - 1) != 10, isLine(0) { result.insert(lineBreak, at: 0) }
        return result
    }

    /// Replaces text as one step that can be undone.
    private func replace(_ range: NSRange, with content: NSAttributedString) -> Bool {
        breakUndoCoalescing()
        guard let textStorage, shouldChangeText(in: range, replacementString: content.string) else { return false }
        textStorage.replaceCharacters(in: range, with: content)
        didChangeText()
        breakUndoCoalescing()
        return true
    }

    /// Ticks the box of a line, or takes the tick away. What is done is struck through.
    func toggleCheck(at location: Int) {
        guard let textStorage, let line = Checklist.line(at: location, in: textStorage) else { return }
        let isDone = !line.isDone, selection = selectedRange()
        let result = NSMutableAttributedString(attributedString: textStorage.attributedSubstring(from: line.range))
        result.replaceCharacters(in: NSRange(location: 1, length: 1), with: isDone ? Checklist.done : Checklist.open)
        let style = checkStyle(like: result.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle, done: isDone)
        result.addAttribute(.paragraphStyle, value: style, range: NSRange(location: 0, length: result.length))
        let content = NSRange(location: line.marker.length, length: line.content.length)
        if isDone {
            result.addAttribute(.strikethroughStyle, value: NSUnderlineStyle.single.rawValue, range: content)
        } else {
            result.removeAttribute(.strikethroughStyle, range: content)
        }
        guard replace(line.range, with: result) else { return }
        setSelectedRange(selection)
    }

    /// Return starts the next line with an open box, or ends the list on an empty line.
    func continueChecklist() -> Bool {
        let selection = selectedRange()
        guard let textStorage, let line = Checklist.line(at: selection.location, in: textStorage) else { return false }
        if line.content.length == 0 { return removeBox(line) }
        // In front of the text the box stays where it is.
        let start = max(selection.location, line.content.location)
        let replaced = NSRange(location: start, length: max(NSMaxRange(selection) - start, 0))
        // The rest of a line that is done stays done.
        let isDone = line.isDone && NSMaxRange(replaced) < NSMaxRange(line.content)
        let old = textStorage.attribute(.paragraphStyle, at: line.range.location, effectiveRange: nil) as? NSParagraphStyle
        var attributes = plainTyping
        attributes[.paragraphStyle] = checkStyle(like: old, done: isDone)
        let next = NSMutableAttributedString(string: "\n" + Checklist.marker(done: isDone), attributes: attributes)
        next.addAttribute(.paragraphStyle, value: old ?? plainParagraph, range: NSRange(location: 0, length: 1))
        Checklist.style(next, in: NSRange(location: 1, length: next.length - 1))
        guard replace(replaced, with: next) else { return true }
        setSelectedRange(NSRange(location: start + next.length, length: 0))
        if isDone { attributes[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
        typingAttributes = attributes
        scrollRangeToVisible(selectedRange())
        return true
    }

    /// Backspace right after a box makes an ordinary line of it.
    func deleteBox() -> Bool {
        let selection = selectedRange()
        guard selection.length == 0, let textStorage, let line = Checklist.line(at: selection.location, in: textStorage),
              selection.location == line.content.location else { return false }
        return removeBox(line)
    }

    private func removeBox(_ line: Checklist.Line) -> Bool {
        guard let textStorage else { return false }
        let result = NSMutableAttributedString(attributedString: textStorage.attributedSubstring(from: line.range))
        result.deleteCharacters(in: NSRange(location: 0, length: line.marker.length))
        let all = NSRange(location: 0, length: result.length)
        result.addAttribute(.paragraphStyle, value: plainParagraph, range: all)
        if line.isDone { result.removeAttribute(.strikethroughStyle, range: all) }
        guard replace(line.range, with: result) else { return true }
        setSelectedRange(NSRange(location: line.range.location, length: 0))
        typingAttributes = plainTyping
        return true
    }

    /// Where characters of one line are drawn. `firstRect(forCharacterRange:)` may give the whole line.
    func frame(of range: NSRange) -> NSRect? {
        var found: NSRect?
        if let manager = textLayoutManager, let content = manager.textContentManager,
           let start = content.location(content.documentRange.location, offsetBy: range.location),
           let end = content.location(start, offsetBy: range.length), let area = NSTextRange(location: start, end: end) {
            manager.ensureLayout(for: area)
            if let paragraph = manager.textLayoutFragment(for: start) {
                let index = content.offset(from: paragraph.rangeInElement.location, to: start)
                if let line = paragraph.textLineFragments.first(where: { NSLocationInRange(index, $0.characterRange) }) {
                    let bounds = line.typographicBounds
                    let left = line.locationForCharacter(at: index).x, right = line.locationForCharacter(at: index + range.length).x
                    found = NSRect(x: paragraph.layoutFragmentFrame.minX + bounds.minX + left, y: paragraph.layoutFragmentFrame.minY + bounds.minY,
                                   width: right - left, height: bounds.height)
                }
            }
        } else if textLayoutManager == nil, let layoutManager, let textContainer {
            found = layoutManager.boundingRect(forGlyphRange: layoutManager.glyphRange(forCharacterRange: range, actualCharacterRange: nil), in: textContainer)
        }
        return found?.offsetBy(dx: textContainerOrigin.x, dy: textContainerOrigin.y)
    }

    /// Where the box at a point is, in the text.
    func box(at point: NSPoint) -> Int? {
        guard let textStorage, textStorage.length > 0,
              let line = Checklist.line(at: characterIndexForInsertion(at: point), in: textStorage) else { return nil }
        guard let frame = frame(of: NSRange(location: line.marker.location + 1, length: 1)) else { return nil }
        return frame.insetBy(dx: -5, dy: -2).contains(point) ? line.range.location : nil
    }
}
