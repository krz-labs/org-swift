import Foundation

enum OrgListType: Equatable {
    case unordered
    case ordered
}

func orderedListItem(in line: String) -> String? {
    guard let match = line.firstMatch(of: /^(\d+)\.\s+(.+)$/) else { return nil }
    return String(match.2)
}

/// Render a whole list block (all its lines, at any nesting depth) to HTML. The block is a
/// run of list lines the caller has collected — top-level item markers plus every deeper or
/// continuation line, including the blank lines between an item's paragraphs.
func renderOrgList(_ lines: [String], inlineRenderer: (String) -> String) -> String {
    // Outdent the block so this level's markers sit at column 0.
    let base = lines.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        .map(leadingSpaces).min() ?? 0
    let norm = lines.map { dropLeadingSpaces($0, base) }

    // Group into items: each begins at a column-0 marker; deeper/continuation/blank lines
    // belong to the item above them.
    var items: [[String]] = []
    var current: [String] = []
    for line in norm {
        if isListMarkerLine(line) {
            if !current.isEmpty { items.append(current) }
            current = [line]
        } else if !current.isEmpty {
            current.append(line)
        }
    }
    if !current.isEmpty { items.append(current) }
    guard let firstMarker = items.first?.first else { return "" }

    if let dl = renderDescriptionList(items, inlineRenderer: inlineRenderer) { return dl }

    let ordered = orderedListItem(in: firstMarker) != nil
    var html = ordered ? "<ol>\n" : "<ul>\n"
    for item in items {
        html += "<li>" + renderListItem(item, inlineRenderer: inlineRenderer) + "</li>\n"
    }
    html += ordered ? "</ol>\n" : "</ul>\n"
    return html
}

/// A single item's lines (the marker line plus everything under it) → the `<li>` body:
/// the item's paragraph(s), then any nested list. Text is wrapped in `<p>` only when the
/// item has more than one paragraph, matching org's exporter.
private func renderListItem(_ lines: [String], inlineRenderer: (String) -> String) -> String {
    let head = stripListMarker(lines[0])
    let rest = lines.dropFirst()
    let childIndent = rest.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        .map(leadingSpaces).min() ?? 0
    let outdented = rest.map { dropLeadingSpaces($0, childIndent) }

    var paragraphs: [String] = []
    var currentParagraph: [String] = [head]
    var sublistLines: [String] = []
    var inSublist = false

    func flushParagraph() {
        let joined = currentParagraph.joined(separator: " ").trimmingCharacters(in: .whitespaces)
        if !joined.isEmpty { paragraphs.append(joined) }
        currentParagraph = []
    }

    for line in outdented {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if isListMarkerLine(line) || inSublist {
            // The first marker begins a nested list; everything after belongs to it.
            if !inSublist { flushParagraph() }
            inSublist = true
            sublistLines.append(line)
        } else if trimmed.isEmpty {
            flushParagraph()
        } else {
            currentParagraph.append(trimmed)
        }
    }
    flushParagraph()

    var body: String
    if paragraphs.count <= 1 {
        body = renderTaskListItem(paragraphs.first ?? "", inlineRenderer: inlineRenderer)
    } else {
        body = paragraphs.enumerated().map { index, para in
            let rendered = index == 0 ? renderTaskListItem(para, inlineRenderer: inlineRenderer) : inlineRenderer(para)
            return "<p>" + rendered + "</p>"
        }.joined(separator: "\n")
    }

    if !sublistLines.isEmpty {
        body += "\n" + renderOrgList(sublistLines, inlineRenderer: inlineRenderer)
    }
    return body
}

/// If the items are a description list (`term :: definition`), render `<dl>`; otherwise nil.
private func renderDescriptionList(_ items: [[String]], inlineRenderer: (String) -> String) -> String? {
    guard let first = items.first, stripListMarker(first[0]).contains(" :: ") else { return nil }
    var html = "<dl>\n"
    for item in items {
        let head = stripListMarker(item[0])
        let continuation = item.dropFirst()
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        let full = ([head] + continuation).joined(separator: " ")
        if let range = full.range(of: " :: ") {
            html += "<dt>" + inlineRenderer(String(full[..<range.lowerBound])) + "</dt>\n"
            html += "<dd>" + inlineRenderer(String(full[range.upperBound...])) + "</dd>\n"
        } else {
            html += "<dt>" + inlineRenderer(full) + "</dt>\n"
        }
    }
    html += "</dl>\n"
    return html
}

/// True if a line (already outdented to its level) starts a list item at column 0.
func isListMarkerLine(_ line: String) -> Bool {
    line.hasPrefix("- ") || line.hasPrefix("+ ") || orderedListItem(in: line) != nil
}

private func stripListMarker(_ line: String) -> String {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    if trimmed.hasPrefix("- ") || trimmed.hasPrefix("+ ") {
        return String(trimmed.dropFirst(2))
    }
    if let match = trimmed.firstMatch(of: /^\d+[.)]\s+(.*)$/) {
        return String(match.1)
    }
    return trimmed
}

func isIndentedContinuationLine(_ line: String) -> Bool {
    guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
    guard let first = line.first else { return false }
    return first == " " || first == "\t"
}

private func leadingSpaces(_ line: String) -> Int {
    var count = 0
    for ch in line {
        if ch == " " { count += 1 }
        else if ch == "\t" { count += 8 }
        else { break }
    }
    return count
}

private func dropLeadingSpaces(_ line: String, _ n: Int) -> String {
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

func renderTaskListItem(
    _ text: String,
    inlineRenderer: (String) -> String
) -> String {
    let trimmed = text.trimmingCharacters(in: .whitespaces)
    guard trimmed.count >= 4 else {
        return inlineRenderer(text)
    }

    let prefix = String(trimmed.prefix(4))
    let remainder = String(trimmed.dropFirst(4)).trimmingCharacters(in: .whitespaces)

    // Rendered as org's HTML exporter does: the bracket state in a <code>, not an <input>.
    switch prefix {
    case "[ ] ":
        return #"<code>[&nbsp;]</code> \#(inlineRenderer(remainder))"#
    case "[x] ", "[X] ":
        return #"<code>[X]</code> \#(inlineRenderer(remainder))"#
    case "[-] ":
        return #"<code>[-]</code> \#(inlineRenderer(remainder))"#
    default:
        return inlineRenderer(text)
    }
}
