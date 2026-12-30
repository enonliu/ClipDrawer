import AppKit
import ClipDrawerCore

/// Draws the ground of code blocks and the bar beside quotes, which belong to whole lines and not to their characters.
final class NoteBlocks: NSObject, NSTextLayoutManagerDelegate {
    func textLayoutManager(_ manager: NSTextLayoutManager, textLayoutFragmentFor location: any NSTextLocation,
                           in element: NSTextElement) -> NSTextLayoutFragment {
        let text = (element as? NSTextParagraph)?.attributedString
        let name = text.flatMap { $0.length > 0 ? $0.attribute(.noteBlock, at: 0, effectiveRange: nil) as? String : nil }
        guard let block = name.flatMap(NoteFormat.Block.init), block == .code || block == .quote else {
            return NSTextLayoutFragment(textElement: element, range: element.elementRange)
        }
        let fragment = NoteBlockFragment(textElement: element, range: element.elementRange)
        fragment.block = block
        return fragment
    }
}

private final class NoteBlockFragment: NSTextLayoutFragment {
    var block = NoteFormat.Block.code

    /// Across the whole text, whatever the length of the line. From the corner of this fragment.
    private var ground: CGRect {
        let width = textLayoutManager?.textContainer?.size.width ?? layoutFragmentFrame.width
        let padding = textLayoutManager?.textContainer?.lineFragmentPadding ?? 0
        return CGRect(x: padding - layoutFragmentFrame.minX, y: 0, width: block == .quote ? 3 : max(width - 2 * padding, 0),
                      height: layoutFragmentFrame.height)
    }

    override var renderingSurfaceBounds: CGRect { super.renderingSurfaceBounds.union(ground) }

    override func draw(at point: CGPoint, in context: CGContext) {
        context.saveGState()
        context.setFillColor(CGColor(srgbRed: 0.5, green: 0.5, blue: 0.5, alpha: block == .quote ? 0.55 : 0.16))
        context.fill(ground.offsetBy(dx: point.x, dy: point.y))
        context.restoreGState()
        super.draw(at: point, in: context)
    }
}
