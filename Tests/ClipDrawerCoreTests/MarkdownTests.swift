import XCTest
@testable import ClipDrawerCore

final class MarkdownTests: XCTestCase {
    /// The styled parts as "style: text", which is easier to read than positions.
    private func described(_ note: (text: String, format: NoteFormat)) -> [String] {
        note.format.runs.map { run in
            var names = [run.style.block?.rawValue, run.style.link].compactMap { $0 }
            for (mark, name) in [(NoteFormat.Marks.bold, "bold"), (.italic, "italic"), (.underline, "underline"), (.strikethrough, "strike"), (.code, "mono")]
            where run.style.marks.contains(mark) { names.append(name) }
            let text = (note.text as NSString).substring(with: NSRange(location: run.start, length: run.length))
            return "\(names.joined(separator: " ")): \(text.replacingOccurrences(of: "\n", with: "¶"))"
        }
    }

    func testADocument() {
        let note = Markdown.parse("""
        # 标题 **一**
        正文有 **重点**、*强调*、~~旧的~~ 和 `run --refresh "a"`。

        ## Links ##
        See [the site](https://a.b/c_(d) "Title") or <https://e.f>.

        > quoted *text*
        > more

        ```sh
        # not a heading
          a **b** -- "c"

        ```
        ---
        end
        """)
        XCTAssertEqual(note.text, """
        标题 一
        正文有 重点、强调、旧的 和 run --refresh "a"。

        Links
        See the site or https://e.f.

        quoted text
        more

        # not a heading
          a **b** -- "c"

        \(NoteBuilder.rule)
        end
        """)
        XCTAssertEqual(described(note), [
            "heading1: 标题 一¶", "bold: 重点", "italic: 强调", "strike: 旧的", "mono: run --refresh \"a\"",
            "heading2: Links¶", "https://a.b/c_(d): the site", "https://e.f: https://e.f",
            "quote: quoted ", "quote italic: text", "quote: ¶more¶", "code: # not a heading¶  a **b** -- \"c\"¶¶",
        ])
    }

    func testLists() {
        let note = Markdown.parse("- a\n  - b\n    * c\n- d\n\n1. one\n1. two\n   - in\n1. three\n\n- [ ] open\n- [x] done\n")
        XCTAssertEqual(note.text, "• a\n    ◦ b\n        ▪ c\n• d\n\n1. one\n2. two\n    ◦ in\n3. three\n\n☐ open\n☑ done\n")
        XCTAssertEqual(note.format.items.map(\.levels), [
            ["{disc}"], ["{disc}", "{circle}"], ["{disc}", "{circle}", "{square}"], ["{disc}"],
            ["{decimal}."], ["{decimal}."], ["{decimal}.", "{circle}"], ["{decimal}."], ["☐"], ["☑"],
        ])
        XCTAssertEqual(described(note), ["strike: done"])
    }

    func testTables() {
        let note = Markdown.parse("| Name | 数量 |\n|:--|--:|\n| `a|b` | **2** |\n| x \\| y |\nend")
        XCTAssertEqual(note.text, "Name\t数量\na|b\t2\nx | y\t\nend")
        XCTAssertEqual(described(note).first, "table bold: Name")
        XCTAssertEqual(note.format.runs.map(\.style.block), Array(repeating: .table, count: note.format.runs.count))
    }

    func testSignsThatAreNoFormatStay() {
        for text in ["snake_case_name and 2*3*4", "a * b * c", "ls *.txt *.md", "**open", "`open", "[a] (b)", "[ ] x", "#tag", "a_b", "5 ~ 6 ~ 7", "--refresh", "C:\\dir"] {
            let note = Markdown.parse(text)
            XCTAssertEqual(note.text, text)
            XCTAssertEqual(described(note), [], text)
        }
        XCTAssertEqual(Markdown.parse("\\*a\\* \\# b").text, "*a* # b")
        XCTAssertEqual(described(Markdown.parse("***both*** **a *b***")), ["bold italic: both", "bold: a ", "bold italic: b"])
    }

    func testWhatIsStoredComesBackTheSame() {
        for source in ["# a\n\n- b **c**\n  1. d\n\n```\nx\n\ty\n```\n\n| a | b |\n|--|--|\n| 1 | 2 |", "- [x] **a** b\ntext", "> a\n"] {
            let note = Markdown.parse(source)
            let again = StyledText(text: note.text, format: note.format).stored()
            XCTAssertEqual(again.text, note.text)
            XCTAssertEqual(again.format, note.format)
        }
    }

    func testOnlyClearMarkdownIsTakenForIt() {
        for text in ["## Title\ntext", "# Title\n\n- a\n- b", "use **bold** here", "这是**重点**内容", "```\ncode\n```", "- [ ] todo", "a | b\n--|--\n1 | 2",
                     "see [x](https://a.b)", "1. a\n2. b\n\n> q", "# T\n\nuse `x`"] {
            XCTAssertTrue(Markdown.isLikely(text), text)
        }
        for text in ["pw: a*b*c**d**", "x**y**z", "# install\nsudo apt update", "#!/bin/sh\n## part\necho `date`", "# a comment", "- a\n- b", "run --refresh \"a\"",
                     "## part\nnpm run build", "ls **/*.txt **/*.md", "a_b_c __init__", "# one\nfoo() {\n  `x`\n}", "**", ""] {
            XCTAssertFalse(Markdown.isLikely(text), text)
        }
    }

    func testAPageThatShowsADocument() throws {
        let html = """
        <meta charset='utf-8'><!--StartFragment--><h2 style="x">Title &amp; more</h2>
        <p>Some <strong>bold</strong> and <code>a --b</code>,&nbsp;<a href="https://a.b/?x=1&amp;y=2">link</a>.</p>
        <ul class="t"><li><p>one</p></li><li>two<ol><li>deep</li><li>deeper</li></ol></li>
        <li><input type="checkbox" checked disabled> done</li></ul>
        <pre><code>x  --y
        <span>  z</span>
        </code></pre>
        <blockquote><p>quote</p></blockquote>
        <table><thead><tr><th>A</th><th>B</th></tr></thead><tbody><tr><td>1</td><td><p>2</p></td></tr></tbody></table><!--EndFragment-->
        """
        let plain = "Title & more\nSome bold and a --b,\u{A0}link.\n\n• one\n• two\n  1. deep\n  2. deeper\n• done\nx  --y\n  z\nquote\nA\tB\n1\t2"
        let note = try XCTUnwrap(PageText.parse(html: html, plain: plain))
        XCTAssertEqual(note.text, """
        Title & more

        Some bold and a --b, link.

        • one
        • two
            1. deep
            2. deeper
        ☑ done

        x  --y
          z

        quote

        A\tB
        1\t2
        """)
        XCTAssertEqual(described(note), [
            "heading2: Title & more¶", "bold: bold", "mono: a --b", "https://a.b/?x=1&y=2: link", "strike: done", "code: x  --y¶  z¶", "quote: quote¶",
            "table bold: A", "table: \t", "table bold: B", "table: ¶1\t2",
        ])
        XCTAssertNil(PageText.parse(html: "<ul><li>run &mdash;refresh</li></ul>", plain: "run --refresh"))
        // The label of a button is no reason to lose the format, but text that is missing is.
        let labeled = "<h2>Title</h2><button>Copy</button><p>some text -- here</p>"
        XCTAssertEqual(PageText.parse(html: labeled, plain: "Title\nsome text -- here")?.format.runs.first?.style.block, .heading2)
        XCTAssertNil(PageText.parse(html: labeled, plain: "Title\nsome text — here"))
        XCTAssertNil(PageText.parse(html: labeled, plain: "Title\nsome text -- here\nmore"))
        XCTAssertNil(PageText.parse(html: "<p>only <b>text</b></p>", plain: "only text"))
    }
}
