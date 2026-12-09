import OrgSyntax
import Testing
@testable import OrgSwift

struct OrgSyntaxAdapterTests {
    @Test func sharedTreePreservesMetadataAndFlattensSectionsInOrder() {
        let source = """
        #+TITLE: Shared tree
        * TODO Parent 😀
        SCHEDULED: <2026-12-08 Tue>
        :PROPERTIES:
        :ID: parent
        :END:
        Intro *bold*.
        :LOGBOOK:
        CLOCK: [2026-12-08 Tue 09:00]
        :END:
        ** Child
        | value |
        |-------|
        | 2 |
        #+TBLFM: $1=2
        # hidden
        * Sibling
        Tail.
        """
        let tree = OrgSyntax.OrgParser.parse(source)
        let nodes = tree.root.descendants()
        let originalRanges = nodes.map(\.range)
        let document = OrgSwift.OrgParser.adapt(tree)
        #expect(tree.text == source)
        #expect(tree.root.range == 0..<source.utf16.count)
        #expect(tree.root.descendants().map(\.range) == originalRanges)
        for kind: SyntaxKind in [.planning, .propertyDrawer, .drawer, .clock, .comment, .tableFormula] {
            #expect(nodes.contains { $0.kind == kind })
        }
        let headings = document.elements.compactMap { element -> String? in
            if case .heading(let heading) = element { return OrgSwift.OrgParser.plain(heading.title) }
            return nil
        }
        #expect(headings == ["Parent 😀", "Child", "Sibling"])
        #expect(document.keyword("title") == "Shared tree")
        let html = OrgHTMLTreeRenderer().render(document)
        #expect(html.contains("<strong>bold</strong>"))
        #expect(html.contains("<td>2</td>"))
        for metadata in ["SCHEDULED", "PROPERTIES", "CLOCK", "LOGBOOK", "TBLFM", "hidden"] {
            #expect(!html.contains(metadata))
        }
    }

    @Test func customTodoSettingsAreReadBySharedParser() {
        let document = OrgSwift.OrgParser.parse("#+TODO: NEXT | FINISHED\n* NEXT Work")
        guard case .heading(let heading) = document.elements.first else {
            Issue.record("missing heading"); return
        }
        #expect(heading.todo == "NEXT")
    }

    @Test func inlineContextDoesNotInterpretBlockSyntaxOrTrimWhitespace() {
        #expect(OrgSwift.OrgParser.parseInline("* heading :tag:") == [.text("* heading :tag:")])
        #expect(OrgSwift.OrgParser.parseInline("  TODO *bold*  ") == [.text("  TODO "), .bold([.text("bold")]), .text("  ")])
        #expect(OrgSwift.OrgParser.parseInline("#+TITLE: inline") == [.text("#+TITLE: inline")])
        #expect(OrgSwift.OrgParser.parseInline("a\nb") == [.text("a\nb")])
        #expect(OrgSwift.OrgParser.parseInline("").isEmpty)
    }

    @Test func bareEmailAndImageBadgesRetainRenderingBehavior() {
        let html = OrgRenderer.renderToHTML("Email a.b+tag@example.com. [[https://example.com][[badge.svg]]]")
        #expect(html.contains(#"href="mailto:a.b+tag@example.com">a.b+tag@example.com</a>."#))
        #expect(html.contains(#"<a href="https://example.com"><img src="badge.svg" alt=""></a>"#))
    }
}
