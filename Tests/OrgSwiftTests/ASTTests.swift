import Foundation
import Testing
@testable import OrgSwift

/// Tests for the AST prototype: `source → OrgDocument → {HTML, AttributedString}`.
///
/// Two things are being proven. First, that the tree carries the structure faithfully (the
/// parse tests). Second — the actual argument for the split — that a second output format is
/// a walk over the same tree rather than a second parser (the AttributedString tests), and
/// that the tree-based HTML renderer can be held to the same conformance corpus as the
/// shipped single-pass renderer.
struct ASTParseTests {

    @Test
    func headingCarriesTodoPriorityAndTags() {
        let doc = OrgParser.parse("* TODO [#A] Write the parser :work:rust:")
        guard case .heading(let heading) = doc.elements.first else {
            Issue.record("expected a heading"); return
        }
        #expect(heading.level == 1)
        #expect(heading.todo == "TODO")
        #expect(heading.priority == "A")
        #expect(heading.tags == ["work", "rust"])
        #expect(OrgParser.plain(heading.title) == "Write the parser")
    }

    @Test
    func emphasisNestsRatherThanFlattening() {
        // The point of a tree: bold containing italic is structure, not a markup string.
        let objects = OrgParser.parseInline("*bold /inner/ rest*")
        guard case .bold(let children) = objects.first else {
            Issue.record("expected bold"); return
        }
        #expect(children.contains { if case .italic = $0 { return true } else { return false } })
    }

    @Test
    func documentKeywordsAreMetadataNotContent() {
        let doc = OrgParser.parse("#+TITLE: My Doc\n#+AUTHOR: Someone\n\nBody.")
        #expect(doc.keyword("title") == "My Doc")
        #expect(doc.keyword("author") == "Someone")
        // Metadata does not appear as a body element.
        #expect(doc.elements.count == 1)
        guard case .paragraph = doc.elements.first else {
            Issue.record("expected a single paragraph"); return
        }
    }

    @Test
    func nestedListsBecomeNestedItems() {
        let doc = OrgParser.parse("""
        - outer
          - inner
            - deepest
        - second
        """)
        guard case .list(let list) = doc.elements.first else {
            Issue.record("expected a list"); return
        }
        #expect(list.items.count == 2)
        let inner = list.items[0].sublist
        #expect(inner != nil)
        #expect(inner?.items.first?.sublist?.items.count == 1)
    }

    @Test
    func tableKeepsRuleRowAndAlignments() {
        let doc = OrgParser.parse("""
        | Name  | Score |
        |:------+------:|
        | alpha |    10 |
        """)
        guard case .table(let table) = doc.elements.first else {
            Issue.record("expected a table"); return
        }
        #expect(table.rows.count == 3)
        #expect(table.headerRowCount == 1)
        #expect(table.alignments == [.left, .right])
        if case .rule = table.rows[1] {} else { Issue.record("row 1 should be the rule") }
    }

    @Test
    func timestampsAndLinksBecomeTypedObjects() {
        let objects = OrgParser.parseInline("due <2024-01-15 Mon 10:30> see [[id:abc][the thing]]")
        let hasTimestamp = objects.contains {
            if case .timestamp(let stamp) = $0 { return stamp.machineValue == "2024-01-15T10:30" }
            return false
        }
        #expect(hasTimestamp)
        let hasIDLink = objects.contains {
            if case .link(let link) = $0, case .id(let identifier) = link.target { return identifier == "abc" }
            return false
        }
        #expect(hasIDLink)
    }
}

struct ASTRendererTests {

    /// The payoff: one parse, two output formats, neither re-deriving the other's work.
    @Test
    func oneParseFeedsTwoRenderers() {
        let document = OrgParser.parse("A *bold* claim with ~code~ and a [[https://example.com][link]].")

        let html = OrgHTMLTreeRenderer().render(document)
        #expect(html.contains("<strong>bold</strong>"))
        #expect(html.contains("<code>code</code>"))
        #expect(html.contains(#"<a href="https://example.com">link</a>"#))

        let attributed = OrgAttributedStringRenderer().inline({
            if case .paragraph(let objects) = document.elements[0] { return objects }
            return []
        }())
        // Same content, native representation: no markup, real attributes.
        let plain = String(attributed.characters)
        #expect(plain == "A bold claim with code and a link.")
        #expect(!plain.contains("<"))

        let boldRun = attributed.runs.first { $0.inlinePresentationIntent == .stronglyEmphasized }
        #expect(boldRun != nil)
        let codeRun = attributed.runs.first { $0.inlinePresentationIntent == .code }
        #expect(codeRun != nil)
        let linkRun = attributed.runs.first { $0.link != nil }
        #expect(linkRun?.link?.absoluteString == "https://example.com")
    }

    @Test
    func attributedStringCarriesRolesForNonStandardIntents() {
        let objects = OrgParser.parseInline("x^2 and <2024-01-15 Mon>")
        let attributed = OrgAttributedStringRenderer().inline(objects)
        let roles: [OrgRole] = attributed.runs.compactMap { $0[OrgRoleAttribute.self] }
        #expect(roles.contains(.superscript))
        #expect(roles.contains(.timestamp))
    }

    @Test
    func consecutiveListsOfDifferentKindsStaySeparate() {
        // An ordered list followed by a bullet list is two lists, not one with mixed items.
        let doc = OrgParser.parse("""
        1. first
        2. second

        - [ ] todo
        - [X] done
        """)
        let lists = doc.elements.compactMap { element -> OrgList? in
            if case .list(let list) = element { return list } else { return nil }
        }
        #expect(lists.count == 2)
        #expect(lists.first?.kind == .ordered)
        #expect(lists.last?.kind == .unordered)
        #expect(lists.last?.items.first?.checkbox == .off)

        let html = OrgHTMLTreeRenderer().render(doc)
        #expect(html.contains("</ol>"))
        #expect(html.contains("<ul>"))
    }

    @Test
    func inlineFootnoteDefinesItsNoteAtTheReference() {
        let doc = OrgParser.parse("A claim.[fn:x:defined right here]")
        let html = OrgHTMLTreeRenderer().render(doc)
        #expect(html.contains(##"href="#fn-1">1</a>"##))
        // Inline note text sits directly in the item; only reference-style notes get a <p>.
        #expect(html.contains(#"<li id="fn-1">defined right here "#))
        #expect(!html.contains(#"<li id="fn-1"><p>"#))
    }

    @Test
    func referenceStyleFootnoteKeepsItsParagraph() {
        let doc = OrgParser.parse("A claim.[fn:1]\n\n[fn:1] The definition.")
        let html = OrgHTMLTreeRenderer().render(doc)
        #expect(html.contains(#"<li id="fn-1"><p>The definition.</p>"#))
    }

    @Test
    func timestampRangesRenderAsTwoTimeElements() {
        // Same-day: the end shows only its time, since the start carries the date.
        let sameDay = OrgHTMLTreeRenderer().render(OrgParser.parse("Range <2024-01-15 Mon 10:00-11:45>."))
        #expect(sameDay.contains(#"datetime="2024-01-15T10:00">2024-01-15 10:00</time>"#))
        #expect(sameDay.contains("&#8211;"))
        #expect(sameDay.contains(#"datetime="2024-01-15T11:45">11:45</time>"#))

        // Multi-day: one timestamp carrying an end date, rendered as two stamps.
        let multiDay = OrgHTMLTreeRenderer().render(OrgParser.parse("Span <2024-01-15 Mon>--<2024-01-20 Sat>."))
        #expect(multiDay.contains(#"datetime="2024-01-15">2024-01-15</time>"#))
        #expect(multiDay.contains("&#8211;"))
        #expect(multiDay.contains(#"datetime="2024-01-20">2024-01-20</time>"#))
        // The `--` join is consumed, not left as stray text.
        #expect(!multiDay.contains("--"))
    }

    @Test
    func treeRendererProducesStructuralHTML() {
        let document = OrgParser.parse("""
        * Heading

        | a | b |
        |---+---|
        | 1 | 2 |

        - [ ] todo
        - [X] done
        """)
        let html = OrgHTMLTreeRenderer().render(document)
        #expect(html.contains("<h1>Heading</h1>"))
        #expect(html.contains("<thead>"))
        #expect(html.contains("<th>a</th>"))
        #expect(html.contains("<td>1</td>"))
        #expect(html.contains("<code>[&nbsp;]</code> todo"))
        #expect(html.contains("<code>[X]</code> done"))
    }
}

/// The tree-based HTML renderer against the same corpus and the same skeleton reduction the
/// shipped renderer is held to. It now matches on every case the shipped renderer matches, so
/// this asserts rather than merely reports: a regression fails, and `outofscope` starting to
/// match fails too, forcing this record to be updated.
struct ASTConformanceTests {

    /// Cases the tree renderer must match. `outofscope` is `scope: out` in the corpus —
    /// deliberately unsupported constructs, where orgo itself may differ — so it is expected
    /// to diverge, exactly as it does for the shipped renderer.
    private static let expectedToMatch: Set<String> = [
        "blocks", "core", "elements", "footnote", "headings", "images",
        "lists", "minimal", "table", "tblfm", "timestamps",
    ]

    @Test
    func matchesTheCorpusWhereTheShippedRendererDoes() throws {
        guard let dir = astCorpusCasesDir() else {
            print("org-conformance corpus not found — skipping")
            return
        }
        let renderer = OrgHTMLTreeRenderer(headingLevelOffset: 1)
        var matched: [String] = []
        var diverged: [String] = []

        for name in astCaseNames(dir) {
            let source = (try? String(contentsOf: dir.appendingPathComponent("\(name).org"), encoding: .utf8)) ?? ""
            let goldenRaw = (try? String(contentsOf: dir.appendingPathComponent("\(name).skeleton"), encoding: .utf8)) ?? ""
            let trimmed = goldenRaw.hasSuffix("\n") ? String(goldenRaw.dropLast()) : goldenRaw
            let golden = trimmed.isEmpty ? [] : trimmed.components(separatedBy: "\n")

            let html = renderer.render(OrgParser.parse(source))
            let got = OrgSkeleton.skeleton(html)
            if got == golden {
                matched.append(name)
            } else {
                diverged.append(name)
                if ProcessInfo.processInfo.environment["ORG_DUMP"] != nil {
                    let firstDiff = (0..<max(got.count, golden.count)).first {
                        ($0 < golden.count ? golden[$0] : "∅") != ($0 < got.count ? got[$0] : "∅")
                    }
                    if let k = firstDiff {
                        print("AST-DIFF \(name) @\(k): orgo=\(k < golden.count ? golden[k] : "∅") ours=\(k < got.count ? got[k] : "∅")")
                    }
                }
            }
        }
        print("AST-CONFORMANCE matched=\(matched.count)/\(matched.count + diverged.count) \(matched.sorted())")
        print("AST-CONFORMANCE diverged=\(diverged.sorted())")

        #expect(Set(matched) == Self.expectedToMatch,
                "tree renderer conformance changed — matched \(matched.sorted()), expected \(Self.expectedToMatch.sorted())")
    }
}

private func astCorpusCasesDir() -> URL? {
    if let env = ProcessInfo.processInfo.environment["ORG_CONFORMANCE_DIR"] {
        let cases = URL(fileURLWithPath: env).appendingPathComponent("cases")
        if FileManager.default.fileExists(atPath: cases.path) { return cases }
    }
    let pkgRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let sibling = pkgRoot.deletingLastPathComponent()
        .appendingPathComponent("org-conformance").appendingPathComponent("cases")
    return FileManager.default.fileExists(atPath: sibling.path) ? sibling : nil
}

private func astCaseNames(_ dir: URL) -> [String] {
    let items = (try? FileManager.default.contentsOfDirectory(atPath: dir.path)) ?? []
    return items.filter { $0.hasSuffix(".org") }.map { String($0.dropLast(4)) }.sorted()
}
