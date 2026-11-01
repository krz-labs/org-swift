/// Parses org source into an ``OrgDocument``.
///
/// This is the prototype of the AST split: parsing happens once, here, and renderers walk the
/// result. It is deliberately a separate pipeline from the shipped ``OrgRenderer`` (which goes
/// straight from source to an HTML string) so the two can be compared before anything migrates.
public enum OrgParser {

    public static func parse(_ source: String) -> OrgDocument {
        let lines = splitLines(source)
        var state = State(lines: lines)
        while state.index < lines.count {
            state.step()
        }
        return state.document
    }

    /// The document so far, the current line, and any affiliated keywords
    /// waiting for the block they apply to.
    private struct State {
        let lines: [String]
        let latexEnds: [String: [Int]]
        var document = OrgDocument()
        var index = 0
        var pendingCaption: String?
        var pendingName: String?
        var pendingAttrs: [(key: String, value: String)] = []

        init(lines: [String]) {
            self.lines = lines
            self.latexEnds = OrgParser.latexEndLines(lines)
        }

        mutating func flushPending() {
            pendingCaption = nil
            pendingName = nil
            pendingAttrs = []
        }

        /// Append a block, wrapping it in `.captioned` when an affiliated `#+CAPTION:` or
        /// `#+NAME:` precedes it — org's exporter turns that pairing into a `<figure>`.
        mutating func append(_ element: OrgElement) {
            if pendingCaption != nil || pendingName != nil {
                document.elements.append(.captioned(
                    name: pendingName,
                    caption: pendingCaption.map(OrgParser.parseInline),
                    content: element
                ))
            } else {
                document.elements.append(element)
            }
        }

        mutating func step() {
            let line = lines[index]
            let trimmed = line.trimmingWhitespace()

            if trimmed.isEmpty { index += 1; return }

            // Comments.
            if trimmed == "#" || trimmed.hasPrefix("# ") { index += 1; return }

            // Property drawers are heading metadata; org's exporter drops them.
            if trimmed == ":PROPERTIES:" {
                skipPropertyDrawer()
                return
            }

            // Affiliated keywords and document metadata.
            if let directive = orgKeywordDirective(in: trimmed) {
                applyDirective(directive.keyword, directive.value)
                index += 1
                return
            }

            if parseSingleLine(trimmed) || parseMultiLine(line, trimmed) {
                flushPending()
                return
            }

            parseParagraph()
            flushPending()
        }

        mutating func skipPropertyDrawer() {
            index += 1
            while index < lines.count,
                  lines[index].trimmingWhitespace() != ":END:" {
                index += 1
            }
            if index < lines.count { index += 1 }
        }

        mutating func applyDirective(_ keyword: String, _ value: String) {
            switch keyword {
            case "caption": pendingCaption = value
            case "name": pendingName = value
            case "attr_html": pendingAttrs = OrgParser.parseAttributes(value)
            default: document.keywords.append((keyword, value))
            }
        }

        /// A heading, horizontal rule, footnote definition, or standalone image on
        /// this line. Returns false if the line is none of those.
        mutating func parseSingleLine(_ trimmed: String) -> Bool {
            if let (stars, rest) = OrgParser.headingLine(trimmed) {
                document.elements.append(.heading(OrgParser.parseHeading(stars: stars, rest: String(rest))))
            } else if isOrgHorizontalRule(trimmed) {
                document.elements.append(.horizontalRule)
            } else if let def = orgFootnoteDefinition(in: trimmed) {
                document.elements.append(.footnoteDefinition(label: def.label, content: OrgParser.parseInline(def.text)))
            } else if let path = standaloneOrgImage(in: trimmed) {
                // A standalone image link, promoted to a figure by an affiliated caption/attrs.
                document.elements.append(.figure(OrgFigure(
                    source: path,
                    caption: pendingCaption.map(OrgParser.parseInline),
                    attributes: pendingAttrs
                )))
            } else {
                return false
            }
            index += 1
            return true
        }

        /// A block, table, list, or LaTeX block starting on this line. Returns false
        /// if the line starts none of those.
        mutating func parseMultiLine(_ line: String, _ trimmed: String) -> Bool {
            if trimmed.lowercased().hasPrefix("#+begin_") {
                // Blocks: #+begin_… / #+end_…
                let (element, next) = OrgParser.parseBlock(lines, from: index)
                if let element { append(element) }
                index = next
            } else if isTableLine(trimmed) {
                let (table, next) = OrgParser.parseTable(lines, from: index)
                append(.table(table))
                index = next
            } else if isListMarkerLine(trimmed), !isIndentedContinuationLine(line) {
                let (list, next) = OrgParser.parseList(lines, from: index)
                document.elements.append(.list(list))
                index = next
            } else if let (raw, next) = OrgParser.parseLatexBlock(lines, from: index, ends: latexEnds) {
                // A LaTeX block: \begin{name} alone on its line, through the matching \end{name}.
                append(.latexBlock(raw))
                index = next
            } else {
                return false
            }
            return true
        }

        /// Consume until a blank line or a line that starts another construct.
        mutating func parseParagraph() {
            var paragraph: [String] = []
            while index < lines.count {
                let candidate = lines[index]
                let candidateTrimmed = candidate.trimmingWhitespace()
                // The first line is always taken: nothing above claimed it, and
                // leaving it would parse the same line forever.
                if !paragraph.isEmpty,
                   candidateTrimmed.isEmpty || OrgParser.startsNewConstruct(candidateTrimmed, raw: candidate)
                    || OrgParser.latexEnd(candidateTrimmed) != nil
                    || OrgParser.latexBlockEnd(lines, from: index, ends: latexEnds) != nil { break }
                paragraph.append(candidateTrimmed)
                index += 1
            }
            if !paragraph.isEmpty {
                document.elements.append(.paragraph(OrgParser.parseInline(paragraph.joined(separator: " "))))
            }
        }
    }

    /// Would this line begin a construct other than the paragraph currently being consumed?
    private static func startsNewConstruct(_ trimmed: String, raw: String) -> Bool {
        // A keyword or a comment; `#12 fixed this` is prose.
        if trimmed.hasPrefix("#+") || trimmed == "#" || trimmed.hasPrefix("# ") { return true }
        let stars = trimmed.prefix(while: { $0 == "*" })
        if (1...6).contains(stars.count), trimmed[stars.endIndex...].first?.isWhitespace == true { return true }
        if isOrgHorizontalRule(trimmed) { return true }
        if isTableLine(trimmed) { return true }
        if orgFootnoteDefinition(in: trimmed) != nil { return true }
        if isListMarkerLine(trimmed), !isIndentedContinuationLine(raw) { return true }
        return false
    }

    /// `^(\*{1,6})\s+(.+)$`: a heading's star count and the rest of its line.
    private static func headingLine(_ trimmed: String) -> (stars: Int, rest: Substring)? {
        let stars = trimmed.prefix(while: { $0 == "*" })
        guard (1...6).contains(stars.count), let rest = textAfterWhitespace(trimmed[stars.endIndex...]) else {
            return nil
        }
        return (stars.count, rest)
    }

    // MARK: - LaTeX block

    /// The environment a `\begin{name}` line opens, as go-org's lexer reads it (any case).
    private static func latexBegin(_ trimmed: String) -> String? {
        latexEnvironmentLine(trimmed, command: "begin")
    }

    /// The environment a `\end{name}` line closes. Like go-org's, it ends a paragraph
    /// whether or not a block is open.
    private static func latexEnd(_ trimmed: String) -> String? {
        latexEnvironmentLine(trimmed, command: "end")
    }

    /// `^\\command\{([^}]+)\}$`, the command matched in any case, the name lowercased.
    private static func latexEnvironmentLine(_ trimmed: String, command: String) -> String? {
        guard trimmed.hasPrefix("\\") else { return nil }
        let rest = trimmed.dropFirst()
        guard rest.count > command.count + 2,
              zip(rest, command).allSatisfy({ $0.lowercased() == String($1) }) else { return nil }
        let body = rest.dropFirst(command.count)
        guard body.first == "{", body.last == "}" else { return nil }
        let name = body.dropFirst().dropLast()
        guard !name.contains("}") else { return nil }
        return name.lowercased()
    }

    /// Each environment's `\end{name}` lines, in order, found in one pass so an opener
    /// looks its closer up rather than scanning to the end of the document.
    private static func latexEndLines(_ lines: [String]) -> [String: [Int]] {
        var ends: [String: [Int]] = [:]
        for (index, line) in lines.enumerated() {
            if let name = latexEnd(line.trimmingWhitespace()) { ends[name, default: []].append(index) }
        }
        return ends
    }

    /// The line closing the block a `\begin{name}` line at `start` opens, if one follows.
    private static func latexBlockEnd(_ lines: [String], from start: Int, ends: [String: [Int]]) -> Int? {
        guard let name = latexBegin(lines[start].trimmingWhitespace()),
              let candidates = ends[name] else { return nil }
        var low = 0, high = candidates.count
        while low < high {
            let mid = (low + high) / 2
            if candidates[mid] <= start { low = mid + 1 } else { high = mid }
        }
        return low < candidates.count ? candidates[low] : nil
    }

    private static func parseLatexBlock(
        _ lines: [String], from start: Int, ends: [String: [Int]]
    ) -> (String, Int)? {
        guard let end = latexBlockEnd(lines, from: start, ends: ends) else { return nil }
        let indent = leadingWidth(lines[start])
        let raw = lines[start...end].map { dropLeading($0, min(indent, leadingWidth($0))) }
        return (raw.joined(separator: "\n"), end + 1)
    }

    // MARK: - Heading

    private static func parseHeading(stars: Int, rest: String) -> OrgHeading {
        var body = rest
        var todo: String?
        var priority: Character?

        for keyword in ["TODO", "DONE"] where body == keyword || body.hasPrefix("\(keyword) ") {
            todo = keyword
            body = String(body.dropFirst(keyword.count)).trimmingWhitespace()
            break
        }
        // `^\[#([A-Z])\]\s*`
        let cookie = Array(body.prefix(4))
        if cookie.count == 4, cookie[0] == "[", cookie[1] == "#", cookie[3] == "]",
           cookie[2].isASCII, cookie[2].isUppercase {
            priority = cookie[2]
            body = String(body.dropFirst(4).drop(while: { $0.isWhitespace }))
        }
        let (title, tags) = splitHeadingTags(body)
        return OrgHeading(level: stars, todo: todo, priority: priority,
                          title: parseInline(title), tags: tags)
    }

    // MARK: - Blocks

    private static func parseBlock(_ lines: [String], from start: Int) -> (OrgElement?, Int) {
        let opener = lines[start].trimmingWhitespace()
        let lower = opener.lowercased()
        let name = String(lower.dropFirst("#+begin_".count)).split(separator: " ").first.map(String.init) ?? ""
        let argument = opener
            .split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            .dropFirst().first.map { String($0).trimmingWhitespace() }

        var body: [String] = []
        var index = start + 1
        while index < lines.count {
            let trimmed = lines[index].trimmingWhitespace().lowercased()
            if trimmed == "#+end_\(name)" { index += 1; break }
            body.append(lines[index])
            index += 1
        }

        switch name {
        case "src":
            return (.srcBlock(language: argument?.isEmpty == false ? argument : nil,
                              code: body.joined(separator: "\n")), index)
        case "example":
            return (.exampleBlock(body.joined(separator: "\n")), index)
        case "quote":
            return (.quoteBlock(parse(body.joined(separator: "\n")).elements), index)
        case "center":
            return (.centerBlock(parse(body.joined(separator: "\n")).elements), index)
        case "verse":
            return (.verseBlock(body.map(parseInline)), index)
        case "export":
            return (.exportBlock(backend: (argument ?? "").lowercased(),
                                 raw: body.joined(separator: "\n")), index)
        default:
            return (.specialBlock(name: name, content: parse(body.joined(separator: "\n")).elements), index)
        }
    }

    // MARK: - Table

    private static func parseTable(_ lines: [String], from start: Int) -> (OrgTable, Int) {
        var rows: [OrgTableRow] = []
        var alignments: [OrgAlignment?] = []
        var index = start

        while index < lines.count {
            let trimmed = lines[index].trimmingWhitespace()
            guard isTableLine(trimmed) else { break }

            // A separator row's columns are divided by `+`, not `|`, so it needs its own
            // split — `|:---+---:|` is two columns, which splitting on `|` would miss.
            let separatorCells = parseOrgTableSeparatorRow(trimmed)
            let cells = separatorCells.allSatisfy(isTableSeparatorCell)
                ? separatorCells : parseTableRow(trimmed)
            if !cells.isEmpty, cells.allSatisfy(isTableSeparatorCell) {
                rows.append(.rule)
                let parsed = cells.map { cell -> OrgAlignment? in
                    switch tableAlignment(for: cell) {
                    case "left": return .left
                    case "center": return .center
                    case "right": return .right
                    default: return nil
                    }
                }
                if alignments.isEmpty || alignments.allSatisfy({ $0 == nil }) { alignments = parsed }
            } else {
                rows.append(.cells(cells.map(parseInline)))
            }
            index += 1
        }
        return (OrgTable(rows: rows, alignments: alignments), index)
    }

    // MARK: - List

    private static func parseList(_ lines: [String], from start: Int) -> (OrgList, Int) {
        var block: [String] = []
        var index = start
        var pendingBlanks: [String] = []
        // A top-level marker of the other kind starts a *separate* list: an ordered list
        // followed by a bullet list is two lists, not one with mixed items.
        let startsOrdered = orderedListItem(in: lines[start].trimmingWhitespace()) != nil

        while index < lines.count {
            let line = lines[index]
            let trimmed = line.trimmingWhitespace()
            if trimmed.isEmpty {
                pendingBlanks.append(line); index += 1; continue
            }
            if isListMarkerLine(trimmed), !isIndentedContinuationLine(line) {
                guard (orderedListItem(in: trimmed) != nil) == startsOrdered else { break }
                block.append(contentsOf: pendingBlanks); pendingBlanks = []
                block.append(line); index += 1; continue
            }
            if isIndentedContinuationLine(line) {
                block.append(contentsOf: pendingBlanks); pendingBlanks = []
                block.append(line); index += 1; continue
            }
            break
        }
        return (buildList(block), index)
    }

    /// Group a list block's lines into items, recursing for nested lists.
    private static func buildList(_ lines: [String]) -> OrgList {
        let base = lines.filter { !$0.trimmingWhitespace().isEmpty }
            .map(leadingWidth).min() ?? 0
        let normalized = lines.map { dropLeading($0, base) }

        var groups: [[String]] = []
        var current: [String] = []
        for line in normalized {
            if isListMarkerLine(line) {
                if !current.isEmpty { groups.append(current) }
                current = [line]
            } else if !current.isEmpty {
                current.append(line)
            }
        }
        if !current.isEmpty { groups.append(current) }

        let firstMarker = groups.first?.first ?? ""
        var kind: OrgListKind = orderedListItem(in: firstMarker) != nil ? .ordered : .unordered
        if stripMarker(firstMarker).containsText(" :: ") { kind = .description }

        let items = groups.map { buildItem($0, kind: kind) }
        return OrgList(kind: kind, items: items)
    }

    private static func buildItem(_ lines: [String], kind: OrgListKind) -> OrgListItem {
        var head = stripMarker(lines[0])
        var checkbox: OrgCheckbox?
        if head.hasPrefix("[ ] ") { checkbox = .off; head = String(head.dropFirst(4)) }
        else if head.hasPrefix("[X] ") || head.hasPrefix("[x] ") { checkbox = .on; head = String(head.dropFirst(4)) }
        else if head.hasPrefix("[-] ") { checkbox = .partial; head = String(head.dropFirst(4)) }

        // `term :: definition` splits on the item's first line only, as org requires.
        var term: [OrgObject]?
        if kind == .description, let range = head.firstRange(ofText: " :: ") {
            term = parseInline(String(head[..<range.lowerBound]))
            head = String(head[range.upperBound...])
        }

        // The item's body is outdented to column 0 and parsed as a document of its own, so an
        // item holds whatever a document holds — several paragraphs, a nested list, a source
        // block, a table — in source order.
        let rest = Array(lines.dropFirst())
        let childIndent = rest.filter { !$0.trimmingWhitespace().isEmpty }
            .map(leadingWidth).min() ?? 0
        let body = ([head] + rest.map { dropLeading($0, childIndent) }).joined(separator: "\n")

        return OrgListItem(checkbox: checkbox, term: term, content: parse(body).elements)
    }

    // MARK: - Helpers

    /// Each `:([A-Za-z_][A-Za-z0-9_-]*)\s+("[^"]*"|\S+)` in turn, scanned by scalar with ICU's
    /// `\s` (tab, LF, FF, CR and the separators), as `NSRegularExpression` matched it.
    private static func parseAttributes(_ value: String) -> [(key: String, value: String)] {
        let scalars = Array(value.unicodeScalars)
        func isSpace(_ s: Unicode.Scalar) -> Bool {
            switch s.value {
            case 0x09, 0x0A, 0x0C, 0x0D, 0x20, 0xA0, 0x1680, 0x2000...0x200A, 0x2028, 0x2029, 0x202F, 0x205F, 0x3000:
                return true
            default:
                return false
            }
        }
        func isKey(_ s: Unicode.Scalar, first: Bool) -> Bool {
            ("A"..."Z").contains(s) || ("a"..."z").contains(s) || s == "_"
                || (!first && (("0"..."9").contains(s) || s == "-"))
        }
        func text(_ range: Range<Int>) -> String {
            var text = ""
            text.unicodeScalars.append(contentsOf: scalars[range])
            return text
        }

        var attributes: [(key: String, value: String)] = []
        var i = 0
        while i < scalars.count {
            guard scalars[i] == ":", i + 1 < scalars.count, isKey(scalars[i + 1], first: true) else {
                i += 1
                continue
            }
            var j = i + 2
            while j < scalars.count, isKey(scalars[j], first: false) { j += 1 }
            let keyEnd = j
            while j < scalars.count, isSpace(scalars[j]) { j += 1 }
            guard j > keyEnd, j < scalars.count else {
                i += 1
                continue
            }
            var end = j + 1
            if scalars[j] == "\"", let close = scalars[end...].firstIndex(of: "\"") {
                end = close + 1
            } else {
                while end < scalars.count, !isSpace(scalars[end]) { end += 1 }
            }
            var raw = text(j..<end)
            if raw.count >= 2, raw.hasPrefix("\""), raw.hasSuffix("\"") { raw = String(raw.dropFirst().dropLast()) }
            attributes.append((text((i + 1)..<keyEnd).lowercased(), raw))
            i = end
        }
        return attributes
    }

    private static func stripMarker(_ line: String) -> String {
        let trimmed = line.trimmingWhitespace()
        if trimmed.hasPrefix("- ") || trimmed.hasPrefix("+ ") { return String(trimmed.dropFirst(2)) }
        // `^\d+[.)]\s+(.*)$`
        let digits = trimmed.prefix(while: { $0.isNumber })
        let afterDigits = trimmed[digits.endIndex...]
        if !digits.isEmpty, afterDigits.first == "." || afterDigits.first == ")",
           afterDigits.dropFirst().first?.isWhitespace == true {
            let text = afterDigits.dropFirst().drop(while: { $0.isWhitespace })
            if !text.contains(where: { $0.isNewline }) { return String(text) }
        }
        return trimmed
    }

    private static func leadingWidth(_ line: String) -> Int {
        var count = 0
        for ch in line {
            if ch == " " { count += 1 } else if ch == "\t" { count += 8 } else { break }
        }
        return count
    }

    private static func dropLeading(_ line: String, _ n: Int) -> String {
        var dropped = 0
        var index = line.startIndex
        while index < line.endIndex, dropped < n {
            if line[index] == " " { dropped += 1 }
            else if line[index] == "\t" { dropped += 8 }
            else { break }
            index = line.index(after: index)
        }
        return String(line[index...])
    }
}
