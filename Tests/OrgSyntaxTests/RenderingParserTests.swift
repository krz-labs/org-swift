import Foundation
import Testing
@testable import OrgSyntax

struct RenderingParserTests {
    private var rendering: OrgSettings {
        var settings = OrgSettings.default
        settings.orgSwiftCompatibility = true
        return settings
    }

    @Test func inlineEntryPointPreservesSourceAndUTF16Ranges() {
        let source = "  * heading 😀 *bold* :tag:\n#+TITLE: inline  "
        let node = OrgParser.parseInline(source)
        #expect(node.kind == .paragraph)
        #expect(node.text == source)
        #expect(node.range == 0..<source.utf16.count)
        #expect(node.children.map(\.kind) == [.bold])
        for token in node.descendants().flatMap(\.tokens) {
            #expect((source as NSString).substring(with: NSRange(token.range)) == token.text)
        }
    }

    @Test func renderingMathIsOptIn() {
        let adjacent = "$x$$x$ and $y$"
        #expect(OrgParser.parseInline(adjacent, defaults: rendering).children.map(\.text) == ["$x$", "$x$", "$y$"])
        #expect(OrgParser.parseInline(adjacent).children.map(\.text) != ["$x$", "$x$", "$y$"])
        let environment = #"so \begin{matrix} a \end{matrix} ok"#
        #expect(OrgParser.parseInline(environment, defaults: rendering).children.map(\.text) == [#"\begin{matrix} a \end{matrix}"#])
        #expect(OrgParser.parseInline("$5 and $10 then $y$", defaults: rendering).children.map(\.text) == ["$y$"])
        #expect(OrgParser.parseInline(#"\begin{a} x \end{b}"#, defaults: rendering).children.isEmpty)
    }

    @Test func imageBadgeAndEmailCompatibilityDoesNotChangeDefaultLinks() {
        let source = "[[site][[badge.svg]]] a.b+tag@example.com"
        let legacy = OrgParser.parseInline(source, defaults: rendering)
        #expect(legacy.children.map(\.kind) == [.link, .link])
        #expect(legacy.children[0].firstChild(.linkDescription)?.text == "[badge.svg]")
        #expect(OrgParser.parseInline(source).children.first?.firstChild(.linkDescription)?.text == "[badge.svg")
        #expect(legacy.text == source)
    }

    @Test func compatibilitySurvivesSettingsAndNestedParsing() {
        let tree = OrgParser.parse("#+TODO: NEXT | DONE\n* NEXT Title\n$x$$x$", defaults: rendering)
        #expect(tree.settings.orgSwiftCompatibility)
        #expect(tree.root.descendants().filter { $0.kind == .latexFragment }.map(\.text) == ["$x$", "$x$"])
        #expect(OrgParser.parse("text\n\\end{a}\nmore", defaults: rendering).root.descendants().filter { $0.kind == .paragraph }.count == 2)
        #expect(OrgParser.parse(#"\begin{aligné} x \end{aligné}"#, defaults: rendering).root.children[0].children[0].kind == .paragraph)
    }

    @Test func delimiterLookupsRespectNestedInlineBounds() {
        for settings in [OrgSettings.default, rendering] {
            let tree = OrgParser.parseInline(#"*a \(x* outside \)"#, defaults: settings)
            #expect(tree.children.first?.kind == .bold)
            #expect(tree.children.first?.children.isEmpty == true)
            #expect(tree.text == #"*a \(x* outside \)"#)
        }
    }

    @Test(.timeLimit(.minutes(1))) func missingClosersDoNotRescanEverySuffix() {
        for settings in [OrgSettings.default, rendering] {
            for opener in [#"\("#, #"\["#, "[[", "[", "<", "$x ", "$$"] {
                let source = String(repeating: opener, count: 40_000)
                let start = Date()
                #expect(OrgParser.parseInline(source, defaults: settings).text == source)
                #expect(Date().timeIntervalSince(start) < 5, "\(opener)")
            }
            let source = String(repeating: "\\begin{a}\n", count: 4000)
            let start = Date()
            #expect(OrgParser.parse(source, defaults: settings).text == source)
            #expect(Date().timeIntervalSince(start) < 5)
        }
    }
}
