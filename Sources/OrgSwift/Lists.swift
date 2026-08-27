import Foundation

enum OrgListType: Equatable {
    case unordered
    case ordered
}

func orderedListItem(in line: String) -> String? {
    guard let match = line.firstMatch(of: /^(\d+)\.\s+(.+)$/) else { return nil }
    return String(match.2)
}

func renderOrgListItemBody(
    _ lines: [String],
    imageURLResolver: ((String) -> String?)? = nil,
    linkURLResolver: ((String) -> String?)? = nil
) -> String {
    guard let firstLine = lines.first else { return "" }

    var contentLines: [String] = [firstLine.trimmingCharacters(in: .whitespaces)]
    var nestedLines: [String] = []

    for line in lines.dropFirst() {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            continue
        }

        if isIndentedListItemLine(line) {
            nestedLines.append(outdentOrgListLine(line))
        } else {
            contentLines.append(trimmed)
        }
    }

    var html = renderTaskListItem(
        contentLines.joined(separator: " "),
        inlineRenderer: { processOrgInline($0, imageURLResolver: imageURLResolver, linkURLResolver: linkURLResolver) }
    )
    if !nestedLines.isEmpty {
        html += "\n" + renderNestedOrgListHTML(nestedLines, imageURLResolver: imageURLResolver, linkURLResolver: linkURLResolver)
    }
    return html
}

private func renderNestedOrgListHTML(
    _ lines: [String],
    imageURLResolver: ((String) -> String?)? = nil,
    linkURLResolver: ((String) -> String?)? = nil
) -> String {
    var html = ""
    var listType: OrgListType?
    var currentItemLines: [String] = []

    func flushNestedItem() {
        guard !currentItemLines.isEmpty else { return }
        html += "<li>" + renderOrgListItemBody(currentItemLines, imageURLResolver: imageURLResolver, linkURLResolver: linkURLResolver) + "</li>\n"
        currentItemLines = []
    }

    func closeNestedList() {
        flushNestedItem()
        switch listType {
        case .unordered:
            html += "</ul>\n"
        case .ordered:
            html += "</ol>\n"
        case nil:
            break
        }
        listType = nil
    }

    for line in lines {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.hasPrefix("- ") {
            if listType != .unordered {
                closeNestedList()
                html += "<ul>\n"
                listType = .unordered
            }
            flushNestedItem()
            currentItemLines = [String(trimmed.dropFirst(2))]
            continue
        }

        if let orderedItem = orderedListItem(in: trimmed) {
            if listType != .ordered {
                closeNestedList()
                html += "<ol>\n"
                listType = .ordered
            }
            flushNestedItem()
            currentItemLines = [orderedItem]
            continue
        }

        if listType != nil {
            currentItemLines.append(line)
        }
    }

    closeNestedList()
    return html
}

func isIndentedContinuationLine(_ line: String) -> Bool {
    guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
    guard let first = line.first else { return false }
    return first == " " || first == "\t"
}

private func isIndentedListItemLine(_ line: String) -> Bool {
    guard isIndentedContinuationLine(line) else { return false }
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    return trimmed.hasPrefix("- ") || orderedListItem(in: trimmed) != nil
}

private func outdentOrgListLine(_ line: String) -> String {
    var result = line
    while result.first == " " || result.first == "\t" {
        result.removeFirst()
    }
    return result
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
