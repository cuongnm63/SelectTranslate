import AppKit
import Testing
@testable import SelectTranslate

@Suite struct HTMLToMarkdownTests {
    private func convert(_ html: String) -> String? { HTMLToMarkdown.convert("<meta charset='utf-8'>" + html) }

    @Test func slackMessage() {
        let html = """
        <div class="p-rich_text_section">Hi <a class="c-member_slug" data-stringify-type="mention" href="https://x.slack.com/team/U1">@An</a>, \
        <b data-stringify-type="bold">please </b><i data-stringify-type="italic">check</i> \
        <code data-stringify-type="code" class="c-mrkdwn__code">foo_bar()</code> \
        <a data-stringify-link="https://a.b/c" href="https://slack-redir.net/x">docs</a> \
        <img data-stringify-type="emoji" data-stringify-emoji=":tada:" alt=":tada:">\
        <span data-stringify-type="paragraph-break" class="c-mrkdwn__br"></span>Steps:</div>\
        <ol data-stringify-type="ordered-list" data-indent="0"><li>One</li></ol>\
        <ul data-stringify-type="unordered-list" data-indent="1"><li>Sub <b>x</b></li></ul>\
        <ol data-stringify-type="ordered-list" data-indent="0"><li>Two</li></ol>\
        <blockquote type="cite" data-stringify-type="quote">quoted<br>more</blockquote>\
        <pre data-stringify-type="pre">a = 1<br>  b = **2**</pre>
        """
        #expect(convert(html) == """
        Hi @An, **please** *check* `foo_bar()` [docs](https://a.b/c) :tada:

        Steps:
        1. One
            - Sub **x**
        2. Two
        > quoted
        > more
        ```
        a = 1
          b = **2**
        ```
        """)
    }

    @Test func plainHTMLIsNotFormatted() {
        #expect(convert("<span style=\"font-weight: 400\">hello __init__ 2 * 3</span>") == nil)
        #expect(convert("<a href=\"https://a.b/\">https://a.b</a>") == nil)
        #expect(convert("") == nil)
    }

    @Test func nestedListInsideItem() {
        #expect(convert("<ul><li>a<ul><li>b</li></ul></li><li><p>c</p></li></ul><p>d</p>") == "- a\n    - b\n- c\n\nd")
    }

    @Test func googleDocsWrapperAndStyledSpan() {
        #expect(convert("<b style=\"font-weight:normal;\"><p>a <span style=\"font-weight:700\">b</span></p><p>c</p></b>") == "a **b**\n\nc")
    }

    @Test func overlappingStylesAndEscapes() {
        #expect(convert("<b>a <i>b</i></b> <i>c</i>") == "**a *b*** *c*")
        #expect(convert("<b>x</b> 2*3 &lt;div&gt; a_b _x_") == "**x** 2\\*3 \\<div> a_b \\_x\\_")
    }

    @Test func preWrapKeepsNewlines() {
        #expect(convert("<div style=\"white-space: pre-wrap\">a\n\n<b>b</b></div>") == "a\n\n**b**")
    }

    @Test func headingDropsBold() {
        #expect(convert("<h2><b>T</b></h2><p>x</p>") == "## T\n\nx")
    }
}

@Suite struct MarkdownTests {
    private let sample = "Xin **chào** [tài liệu](https://a.b/c?x=1&y=2)\n\nBước:\n1. Một\n    - Con `x<y>`\n2. Hai\n> trích\n```\na < b\n```\nhết"

    @Test func html() {
        #expect(Markdown.html(sample) == "<div>Xin <strong>chào</strong> <a href=\"https://a.b/c?x=1&amp;y=2\">tài liệu</a><br><br>Bước:</div>"
            + "<ol><li>Một<ul><li>Con <code>x&lt;y&gt;</code></li></ul></li><li>Hai</li></ol>"
            + "<blockquote><div>trích</div></blockquote><pre>a &lt; b</pre><div>hết</div>")
    }

    @Test func plain() {
        #expect(Markdown.plain(sample) == "Xin chào tài liệu\n\nBước:\n1. Một\n    • Con x<y>\n2. Hai\n> trích\na < b\nhết")
    }

    @Test func blankLinesAroundListSurvive() {
        #expect(Markdown.html("a\n\n- b\n\nc") == "<div>a<br><br></div><ul><li>b</li></ul><div><br>c</div>")
    }

    @Test func looseListStaysOneList() {
        #expect(Markdown.blocks("- a\n\n- b") == [.list([.init(level: 0, text: "a"), .init(level: 0, text: "b")])])
    }

    @Test func unfinishedStreamDoesNotCrash() {
        for end in sample.indices { _ = Markdown.html(String(sample[..<end])) }
        #expect(Markdown.blocks("```\nabc") == [.code("abc")])
    }

    @Test(arguments: ["a\n\nb **c**", "- a\n    - b\n        1. c\n- d **e**", "> a\n> b", "```\nx\n\n  y\n```", "**a *b*** ~~c~~ `d`"])
    func roundTrip(_ markdown: String) {
        #expect(HTMLToMarkdown.convert(Markdown.html(markdown)) == markdown)
    }
}

@Suite struct RichTextTests {
    @Test func pasteboard() {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        RichText(text: "**đậm** x", isMarkdown: true).write(to: pasteboard)
        #expect(pasteboard.string(forType: .string) == "đậm x")
        #expect(RichText(pasteboard: pasteboard) == RichText(text: "**đậm** x", isMarkdown: true))
        RichText(text: "__init__").write(to: pasteboard)
        #expect(pasteboard.string(forType: .html) == nil)
        #expect(RichText(pasteboard: pasteboard) == RichText(text: "__init__"))
    }
}

@Suite struct HistoryItemTests {
    @Test func decodesItemSavedBeforeMarkdownSupport() throws {
        let json = """
        {"id":"6F1C1C52-3B0E-4B0B-9D0C-0A5D3B1E7F11","date":0,"mode":"translate","source":"__a__","translation":"*b*","replies":[]}
        """
        let item = try JSONDecoder().decode(HistoryStore.Item.self, from: Data(json.utf8))
        #expect(item.richSource == RichText(text: "__a__"))
        #expect(item.preview == "*b*")
    }
}

@Suite struct SlackComposerTests {
    /// Chromium Pickle: [cỡ payload][số mục] rồi từng chuỗi [độ dài UTF-16][dữ liệu, đệm tới 4 byte].
    private func pickle(_ entries: [(String, String)]) -> Data {
        func u32(_ value: Int) -> Data { withUnsafeBytes(of: UInt32(value).littleEndian) { Data($0) } }
        func string(_ s: String) -> Data {
            var data = u32(s.utf16.count) + s.data(using: .utf16LittleEndian)!
            while data.count % 4 != 0 { data.append(0) }
            return data
        }
        let payload = entries.reduce(u32(entries.count)) { $0 + string($1.0) + string($1.1) }
        return u32(payload.count) + payload
    }

    private func read(_ delta: String, plain: String = "plain") -> RichText? {
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString(plain, forType: .string)
        pasteboard.setData(
            pickle([("public.utf8-plain-text", plain), ("slack/texty", delta)]),
            forType: .init("org.chromium.web-custom-data")
        )
        return RichText(pasteboard: pasteboard)
    }

    @Test func bulletsBoldAndLink() {
        let delta = #"""
        {"ops":[{"insert":"See the "},{"attributes":{"link":"https://a.b/c?d=1&e=2"},"insert":"dashboard"},{"insert":".\n\nWe sold "},\#
        {"attributes":{"bold":true},"insert":"46 units"},{"insert":" so far:\nAlpha: 12"},{"attributes":{"list":"bullet"},"insert":"\n"},\#
        {"insert":"Beta: 34"},{"attributes":{"list":"bullet"},"insert":"\n"}]}
        """#
        #expect(read(delta) == RichText(
            text: "See the [dashboard](https://a.b/c?d=1&e=2).\n\nWe sold **46 units** so far:\n- Alpha: 12\n- Beta: 34",
            isMarkdown: true
        ))
    }

    @Test func nestedListsQuoteCodeAndEmbeds() {
        let delta = #"""
        {"ops":[{"insert":"one"},{"attributes":{"list":"ordered"},"insert":"\n"},{"insert":"sub"},{"attributes":{"list":"bullet","indent":1},"insert":"\n"},\#
        {"insert":"two"},{"attributes":{"list":"ordered"},"insert":"\n"},{"insert":"\nagain"},{"attributes":{"list":"ordered"},"insert":"\n"},\#
        {"insert":"q1"},{"attributes":{"blockquote":true},"insert":"\n"},{"insert":"q2"},{"attributes":{"blockquote":true},"insert":"\n"},\#
        {"insert":"a <b>"},{"attributes":{"code-block":true},"insert":"\n"},{"insert":"  c"},{"attributes":{"code-block":true},"insert":"\n"},\#
        {"insert":"hi "},{"insert":{"slackmention":{"id":"U1","label":"@An"}}},{"insert":" "},{"insert":{"slackemoji":{"text":":tada:"}}},{"insert":"\n"}]}
        """#
        #expect(read(delta)?.text == """
        1. one
            - sub
        2. two

        1. again
        > q1
        > q2
        ```
        a <b>
          c
        ```
        hi @An :tada:
        """)
    }

    @Test func plainOrBrokenDataFallsBackToText() {
        #expect(read(#"{"ops":[{"insert":"hello __init__\n"}]}"#, plain: "hello __init__") == RichText(text: "hello __init__"))
        #expect(read("not json") == RichText(text: "plain"))
    }
}
