import Foundation

func isTableLine(_ line: String) -> Bool {
    line.hasPrefix("|") && line.hasSuffix("|")
}

func parseTableRow(_ line: String) -> [String] {
    line
        .split(separator: "|", omittingEmptySubsequences: false)
        .dropFirst()
        .dropLast()
        .map { String($0).trimmingCharacters(in: .whitespaces) }
}

private func parseOrgTableSeparatorRow(_ line: String) -> [String] {
    var content = line.trimmingCharacters(in: .whitespaces)
    if content.hasPrefix("|") {
        content.removeFirst()
    }
    if content.hasSuffix("|") {
        content.removeLast()
    }
    return content
        .split(separator: "+", omittingEmptySubsequences: false)
        .map { String($0).trimmingCharacters(in: .whitespaces) }
}

private func isTableSeparatorCell(_ cell: String) -> Bool {
    tableAlignment(for: cell) != nil
}

private func tableAlignment(for cell: String) -> String? {
    let trimmed = cell.trimmingCharacters(in: .whitespaces)
    guard !trimmed.isEmpty else { return nil }

    let core = trimmed.replacingOccurrences(of: ":", with: "")
    guard !core.isEmpty, core.allSatisfy({ $0 == "-" || $0 == "+" }) else {
        return nil
    }

    let isLeftAligned = trimmed.hasPrefix(":")
    let isRightAligned = trimmed.hasSuffix(":")
    switch (isLeftAligned, isRightAligned) {
    case (true, true):
        return "center"
    case (true, false):
        return "left"
    case (false, true):
        return "right"
    case (false, false):
        return ""
    }
}

func renderHTMLTable(
    rows: [[String]],
    inlineRenderer: (String) -> String
) -> String {
    guard !rows.isEmpty else { return "" }
    let separatorCells: [String]
    if rows.count > 1, rows[1].count == 1 {
        separatorCells = parseOrgTableSeparatorRow(rows[1][0])
    } else {
        separatorCells = rows.count > 1 ? rows[1] : []
    }
    let hasHeaderSeparator = rows.count > 1 && !separatorCells.isEmpty && separatorCells.allSatisfy(isTableSeparatorCell)
    let headerRow = rows.first ?? []
    let bodyRows = hasHeaderSeparator ? Array(rows.dropFirst(2)) : rows
    let columnAlignments = hasHeaderSeparator ? separatorCells.map(tableAlignment) : []
    var html = "<table>\n"

    if hasHeaderSeparator {
        html += "<thead><tr>"
        for (index, cell) in headerRow.enumerated() {
            html += "<th" + tableAlignmentStyleAttribute(columnAlignment(at: index, in: columnAlignments)) + ">" + inlineRenderer(cell) + "</th>"
        }
        html += "</tr></thead>\n"
    }

    html += "<tbody>\n"
    for row in bodyRows {
        html += "<tr>"
        for (index, cell) in row.enumerated() {
            html += "<td" + tableAlignmentStyleAttribute(columnAlignment(at: index, in: columnAlignments)) + ">" + inlineRenderer(cell) + "</td>"
        }
        html += "</tr>\n"
    }
    html += "</tbody>\n"
    html += "</table>\n"
    return html
}

private func columnAlignment(at index: Int, in alignments: [String?]) -> String? {
    guard alignments.indices.contains(index) else { return nil }
    return alignments[index]
}

private func tableAlignmentStyleAttribute(_ alignment: String?) -> String {
    guard let alignment, !alignment.isEmpty else { return "" }
    return #" style="text-align: \#(alignment);""#
}
