import Foundation
import OrgSyntax

/// Compatibility facade over OrgSyntax, the lossless parser shared with OrgCore.
public enum OrgParser {
    static var renderingSettings: OrgSettings {
        var settings = OrgSettings.default
        settings.orgSwiftCompatibility = true
        return settings
    }

    public static func parse(_ source: String) -> OrgDocument {
        adapt(OrgSyntax.OrgParser.parse(source, defaults: renderingSettings))
    }

    /// Render an already parsed tree without parsing the document again. The source tree,
    /// including editor-only metadata and UTF-16 ranges, remains unchanged.
    public static func adapt(_ tree: OrgTree) -> OrgDocument {
        var adapter = OrgTreeAdapter(settings: tree.settings)
        let elements = adapter.elements(tree.root.children)
        return OrgDocument(keywords: adapter.keywords, elements: elements)
    }
}

/// Projects the lossless syntax tree onto the smaller, output-oriented document model.
struct OrgTreeAdapter {
    var settings: OrgSettings
    var keywords: [(key: String, value: String)] = []

    mutating func elements(_ nodes: [SyntaxNode]) -> [OrgElement] {
        var result: [OrgElement] = []
        var caption: [OrgObject]?
        var name: String?
        var attrs: [(key: String, value: String)] = []
        for node in nodes {
            if node.kind == .keyword || node.kind == .affiliatedKeyword {
                if let directive = orgKeywordDirective(in: node.text.trimmingWhitespaceAndNewlines()) {
                    switch directive.keyword {
                    case "caption": caption = OrgParser.parseInline(directive.value)
                    case "name": name = directive.value
                    case "attr_html": attrs = Self.parseAttributes(directive.value)
                    default: keywords.append((directive.keyword, directive.value))
                    }
                }
                continue
            }
            if [.document, .zerothSection, .section].contains(node.kind) {
                result += elements(node.children)
                continue
            }
            var converted = element(node)
            if converted.count == 1, case .figure(var figure) = converted[0] {
                figure.caption = caption
                figure.attributes = attrs
                converted = [.figure(figure)]
            } else if caption != nil || name != nil {
                converted = converted.map { .captioned(name: name, caption: caption, content: $0) }
            }
            result += converted
            caption = nil
            name = nil
            attrs = []
        }
        return result
    }

    mutating func element(_ node: SyntaxNode) -> [OrgElement] {
        switch node.kind {
        case .heading:
            let tokens = node.tokens
            let title = node.firstChild(.title).map { Self.inline($0, trim: true) } ?? []
            return [.heading(OrgHeading(
                level: tokens.first { $0.kind == .stars }?.text.count ?? 1,
                todo: tokens.first { $0.kind == .todoKeyword }?.text,
                priority: tokens.first { $0.kind == .priority }.flatMap { $0.text.dropFirst(2).first },
                title: title,
                tags: tokens.first { $0.kind == .tags }?.text.split(separator: ":").map(String.init) ?? []
            ))]
        case .paragraph, .clock:
            let objects = Self.inline(node, trim: true)
            if objects.count == 1, case .image(let figure) = objects[0] { return [.figure(figure)] }
            return objects.isEmpty ? [] : [.paragraph(objects)]
        case .plainList:
            // OrgSyntax permits adjacent bullet styles in one list. The rendering model
            // separates ordered and unordered runs so each gets the appropriate HTML tag.
            var lists: [OrgList] = []
            for item in node.children where item.kind == .item {
                let bullet = item.tokens.first { $0.kind == .bullet }?.text ?? "-"
                let kind: OrgListKind = item.firstChild(.itemTag) != nil ? .description
                    : (bullet.first?.isNumber == true ? .ordered : .unordered)
                let box = item.tokens.first { $0.kind == .checkbox }?.text
                let checkbox: OrgCheckbox? = switch box {
                case "[ ]": .off
                case "[X]", "[x]": .on
                case "[-]": .partial
                default: nil
                }
                let converted = OrgListItem(checkbox: checkbox,
                    term: item.firstChild(.itemTag).map { Self.inline($0, trim: true) },
                    content: elements(item.children.filter { $0.kind != .itemTag }))
                if lists.last?.kind == kind { lists[lists.count - 1].items.append(converted) }
                else { lists.append(OrgList(kind: kind, items: [converted])) }
            }
            return lists.map(OrgElement.list)
        case .table:
            var rows: [OrgTableRow] = []
            var alignments: [OrgAlignment?] = []
            for row in node.children where row.kind == .tableRow {
                let cells = parseOrgTableSeparatorRow(row.text.trimmingWhitespaceAndNewlines())
                if !cells.isEmpty, cells.allSatisfy(isTableSeparatorCell) {
                    rows.append(.rule)
                    if alignments.isEmpty || alignments.allSatisfy({ $0 == nil }) {
                        alignments = cells.map { tableAlignment(for: $0).flatMap(OrgAlignment.init(rawValue:)) }
                    }
                } else {
                    rows.append(.cells(row.children.filter { $0.kind == .tableCell }.map { Self.inline($0, trim: true) }))
                }
            }
            return [.table(OrgTable(rows: rows, alignments: alignments))]
        case .block:
            let lines = splitLines(node.text)
            guard let opener = lines.first?.trimmingWhitespace() else { return [] }
            let parts = opener.dropFirst("#+begin_".count).split(maxSplits: 1, whereSeparator: { $0.isWhitespace })
            let name = parts.first.map { $0.lowercased() } ?? ""
            let argument = parts.count > 1 ? String(parts[1]) : nil
            var bodyLines = Array(lines.dropFirst())
            while bodyLines.last?.isEmpty == true { bodyLines.removeLast() }
            if bodyLines.last?.trimmingWhitespace().lowercased() == "#+end_\(name)" { bodyLines.removeLast() }
            // Remove the containing list's indentation, preserving indentation within code.
            let indent = lines.first?.prefix { $0 == " " || $0 == "\t" }.count ?? 0
            bodyLines = bodyLines.map { String($0.dropFirst(min(indent, $0.prefix { $0 == " " || $0 == "\t" }.count))) }
            let body = bodyLines.joined(separator: "\n")
            switch name {
            case "src": return [.srcBlock(language: argument, code: body)]
            case "example": return [.exampleBlock(body)]
            case "export": return [.exportBlock(backend: (argument ?? "").lowercased(), raw: body)]
            case "verse": return [.verseBlock(bodyLines.map(OrgParser.parseInline))]
            case "comment": return []
            default:
                // OrgSyntax deliberately keeps block bodies as literal tokens. Use the same
                // parser for the nested document, with the parent's TODO/radio-target settings.
                var nested = OrgTreeAdapter(settings: settings)
                let content = nested.elements(OrgSyntax.OrgParser.parse(body, defaults: settings).root.children)
                switch name {
                case "quote": return [.quoteBlock(content)]
                case "center": return [.centerBlock(content)]
                default: return [.specialBlock(name: name, content: content)]
                }
            }
        case .horizontalRule: return [.horizontalRule]
        case .footnoteDefinition:
            let marker = node.tokens.first { $0.kind == .marker }?.text ?? ""
            let label = String(marker.dropFirst(4).dropLast())
            return [.footnoteDefinition(label: label, content: Self.inline(node, trim: true))]
        case .latexEnvironment:
            return [.latexBlock(node.text.trimmingCharacters(in: .newlines))]
        case .fixedWidth:
            return [.exampleBlock(splitLines(node.text).filter { !$0.isEmpty }.map {
                let text = $0.trimmingWhitespace().dropFirst()
                return String(text.first == " " ? text.dropFirst() : text)
            }.joined(separator: "\n"))]
        // Editor metadata stays in OrgTree but is intentionally absent from rendered output.
        case .planning, .propertyDrawer, .drawer, .comment, .tableFormula: return []
        default: return []
        }
    }
}

extension OrgTreeAdapter {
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

}
