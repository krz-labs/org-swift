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
        // The same configuration the shipped renderer is measured in: body content only,
        // with `*` rendering as <h2> because orgo's title owns <h1>.
        let renderer = OrgHTMLTreeRenderer(
            options: OrgRenderOptions(metadataHeader: false, headingLevelOffset: 1)
        )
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

/// Equivalence with the shipped renderer under the render options, which the corpus does not
/// exercise (it renders with no repository context). This is the evidence that pointing
/// `OrgRenderer.renderToHTML` at the tree would be a no-op for callers.
///
/// Comparison is by semantic skeleton, which keeps `href` and `src` — so resolved URLs are
/// actually checked — while ignoring the class-name and whitespace differences that carry no
/// meaning.
struct ASTShippedEquivalenceTests {

    /// gitbay's configuration: images resolve against `raw`, links against `blob`.
    private static let repositoryOptions = OrgRenderOptions(
        host: "gitbay.org",
        owner: "krz",
        repositoryName: "gitbay",
        ref: "HEAD",
        readmePath: "README.org",
        metadataHeader: true,
        headingLevelOffset: 0,
        imagePathSegment: "raw",
        linkPathSegment: "blob"
    )

    private static let source = """
    #+TITLE: My Doc
    #+AUTHOR: Someone
    #+DATE: 2026-08-28

    * Heading

    A paragraph with *bold*, ~code~, and a bare URL https://example.com here.

    A relative link to [[docs/DESIGN.org][the design]] and an absolute one to
    [[https://example.org][elsewhere]], plus an in-page [[id:anchor]] link.

    [[file:docs/logo.png]]

    | Name  | Score |
    |:------+------:|
    | alpha |    10 |
    """

    private func skeletons(_ options: OrgRenderOptions) -> (shipped: [String], tree: [String]) {
        let shipped = OrgRenderer.renderToHTML(Self.source, options: options)
        let tree = OrgHTMLTreeRenderer(options: options).render(OrgParser.parse(Self.source))
        return (OrgSkeleton.skeleton(shipped), OrgSkeleton.skeleton(tree))
    }

    @Test
    func agreesWithShippedRendererUnderRepositoryOptions() {
        let (shipped, tree) = skeletons(Self.repositoryOptions)
        #expect(tree == shipped, firstDifference(shipped, tree))
    }

    @Test
    func agreesWithShippedRendererWithMetadataOff() {
        var options = Self.repositoryOptions
        options.metadataHeader = false
        options.headingLevelOffset = 1
        let (shipped, tree) = skeletons(options)
        #expect(tree == shipped, firstDifference(shipped, tree))
    }

    @Test
    func agreesWithShippedRendererWithNoRepositoryContext() {
        // owner/repo nil disables resolution: relative targets must survive untouched in both.
        let (shipped, tree) = skeletons(OrgRenderOptions())
        #expect(tree == shipped, firstDifference(shipped, tree))
    }

    /// Both renderers must resolve repository-relative targets to the same URLs, against the
    /// segment each kind belongs to.
    @Test
    func resolvesRelativeURLsIdenticallyToShipped() {
        let shipped = OrgRenderer.renderToHTML(Self.source, options: Self.repositoryOptions)
        let tree = OrgHTMLTreeRenderer(options: Self.repositoryOptions).render(OrgParser.parse(Self.source))
        for expected in [
            "https://gitbay.org/krz/gitbay/raw/HEAD/docs/logo.png",   // image → raw
            "https://gitbay.org/krz/gitbay/blob/HEAD/docs/DESIGN.org", // link → blob
            "https://example.org",
        ] {
            #expect(shipped.contains(expected), "shipped lost \(expected)")
            #expect(tree.contains(expected), "tree lost \(expected)")
        }
    }

    /// An unsafe scheme must not become an anchor in either renderer.
    @Test
    func rejectsUnsafeSchemesLikeShipped() {
        let hostile = "[[javascript:alert(1)][click]]"
        let shipped = OrgRenderer.renderToHTML(hostile)
        let tree = OrgHTMLTreeRenderer().render(OrgParser.parse(hostile))
        #expect(!shipped.lowercased().contains("javascript:"))
        #expect(!tree.lowercased().contains("javascript:"))
        #expect(tree.contains("click"))
    }

    /// Shipped and tree must agree on every corpus case, so swapping does not change what a
    /// consumer renders — including `outofscope`, where both diverge from orgo but must still
    /// diverge the same way.
    ///
    /// One documented exception: `outofscope` contains a LOGBOOK clock entry whose halves are
    /// *inactive* timestamps, `[…]--[…]`. The tree joins that into one range (orgo does the
    /// same — `try_timestamp` applies the `--` rule to both bracket kinds, requiring only that
    /// the halves agree on activeness), while the shipped renderer joins active ranges only
    /// and leaves `--` as text. The tree is the more correct of the two, so this is recorded
    /// as the single intentional behaviour change a swap would introduce rather than degraded
    /// to match.
    @Test
    func agreesWithShippedRendererAcrossEveryCorpusCase() throws {
        guard let dir = astCorpusCasesDir() else {
            print("org-conformance corpus not found — skipping")
            return
        }
        let knownDifferences = ["outofscope"]
        let options = OrgRenderOptions(metadataHeader: false, headingLevelOffset: 1)
        var mismatched: [String] = []
        for name in astCaseNames(dir) where !knownDifferences.contains(name) {
            let source = (try? String(contentsOf: dir.appendingPathComponent("\(name).org"), encoding: .utf8)) ?? ""
            let shipped = OrgSkeleton.skeleton(OrgRenderer.renderToHTML(source, options: options))
            let tree = OrgSkeleton.skeleton(OrgHTMLTreeRenderer(options: options).render(OrgParser.parse(source)))
            if shipped != tree {
                mismatched.append("\(name) [\(firstDifference(shipped, tree))]")
            }
        }
        #expect(mismatched.isEmpty, "shipped and tree disagree on: \(mismatched.joined(separator: "; "))")
    }

    /// The inactive-range difference above, asserted directly so it cannot change unnoticed.
    @Test
    func joinsInactiveTimestampRangesWhereShippedDoesNot() {
        let source = "CLOCK: [2024-01-15 Mon 09:00]--[2024-01-15 Mon 10:00]"
        let shipped = OrgRenderer.renderToHTML(source)
        let tree = OrgHTMLTreeRenderer().render(OrgParser.parse(source))
        #expect(shipped.contains("--"))
        #expect(!tree.contains("--"))
        #expect(tree.contains("&#8211;"))
    }

    /// A battery drawn from the shipped renderer's own test inputs, to catch behaviour the
    /// corpus does not reach. Every case must render identically, or the swap would regress a
    /// consumer.
    @Test
    func agreesWithShippedRendererAcrossConstructBattery() {
        let cases: [(name: String, source: String)] = [
            ("comment", "# This is a comment\nNormal text"),
            ("strike", "+deleted text+"),
            ("example", "#+begin_example\nhello world\n#+end_example"),
            ("bare image link", "[[https://example.com/path/to/file.png]]"),
            ("wrapped bullet", "- First line\n  continues here"),
            ("directives", "#+OPTIONS: toc:nil\n#+PROPERTY: header-args :results output\nBody text"),
            ("verse", "#+begin_verse\nThere is a line.\n  And an indented line.\n#+end_verse"),
            ("named block", "#+CAPTION: Build output\n#+NAME: build-log\n#+begin_example\nhello world\n#+end_example"),
            ("linked image", "[[https://example.com][[https://img.example.net/a.jpg]]]"),
            ("table alignment", "| Left | Center | Right |\n|:-----+:-----:+------:|\n| a    | b      | c     |"),
            ("nested list", "- Bullet with nested list\n  - Nested child one\n  - Nested child two"),
            ("timestamps", "An active <2024-01-15 Mon> and inactive [2024-01-15 Mon]."),
            ("time", "At <2024-01-15 Mon 10:30>."),
            ("same-day range", "Range <2024-01-15 Mon 10:00-11:45>."),
            ("multi-day range", "Span <2024-01-15 Mon>--<2024-01-20 Sat>."),
            ("repeater", "Repeats <2024-01-15 Mon +1w>."),
            ("non-timestamp", "Compare 3 < 4 and [not a stamp]."),
            ("inline footnote", "See here.[fn:x:defined inline]"),
            ("footnotes", "A claim.[fn:1] Another.[fn:2]\n\n[fn:1] First note.\n[fn:2] Second with /emphasis/."),
            ("heading tags", "* Write the parser :work:rust:"),
            ("bare url", "See https://example.com now."),
            ("email", "Mail someone@example.com today."),
            ("deep heading", "****** Deep"),
            ("checkboxes", "- [ ] todo\n- [X] done\n- [-] partial"),
            ("description list", "- term one :: the first definition"),
            ("quote", "#+begin_quote\nA quoted paragraph.\n#+end_quote"),
            ("src", "#+begin_src swift\nlet x = 1\n#+end_src"),
            ("superscript", "N^2 and H^{2O}."),
        ]

        var mismatched: [String] = []
        for (name, source) in cases {
            let shipped = OrgSkeleton.skeleton(OrgRenderer.renderToHTML(source))
            let tree = OrgSkeleton.skeleton(OrgHTMLTreeRenderer().render(OrgParser.parse(source)))
            if shipped != tree {
                mismatched.append(name)
                if ProcessInfo.processInfo.environment["ORG_DUMP"] != nil {
                    print("BATTERY-DIFF \(name): \(firstDifference(shipped, tree))")
                }
            }
        }
        #expect(mismatched.isEmpty, "tree diverges from shipped on: \(mismatched.joined(separator: ", "))")
    }

    private func firstDifference(_ shipped: [String], _ tree: [String]) -> Comment {
        let index = (0..<max(shipped.count, tree.count)).first {
            ($0 < shipped.count ? shipped[$0] : "∅") != ($0 < tree.count ? tree[$0] : "∅")
        }
        guard let index else { return "identical" }
        return """
        diverges at \(index): \
        shipped=\(index < shipped.count ? shipped[index] : "∅") \
        tree=\(index < tree.count ? tree[index] : "∅")
        """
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
