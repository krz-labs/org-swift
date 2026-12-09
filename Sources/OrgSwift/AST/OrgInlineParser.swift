import Foundation
import OrgSyntax

extension OrgParser {
    /// Inline objects reduced to their plain text — for alt text, previews, or assertions.
    public static func plain(_ objects: [OrgObject]) -> String {
        objects.map { object in
            switch object {
            case .text(let text): return text
            case .verbatim(let text), .code(let text): return text
            case .bold(let c), .italic(let c), .underline(let c), .strikeThrough(let c), .superscript(let c):
                return plain(c)
            case .link(let link):
                if let description = link.description { return plain(description) }
                switch link.target {
                case .external(let value), .file(let value), .id(let value): return value
                }
            case .image(let figure): return figure.alt ?? ""
            case .timestamp(let stamp): return stamp.displayValue
            case .math(let math): return math.source
            case .footnoteRef, .lineBreak: return ""
            }
        }.joined()
    }

}

extension OrgParser {
    /// Parse a run of inline text with the same shared parser as whole documents.
    public static func parseInline(_ text: String) -> [OrgObject] {
        OrgTreeAdapter.inline(OrgSyntax.OrgParser.parseInline(text, defaults: renderingSettings), softLineBreaks: false)
    }
}

extension OrgTreeAdapter {
    static func append(_ object: OrgObject, to objects: inout [OrgObject]) {
        if case .text(let text) = object {
            guard !text.isEmpty else { return }
            if case .text(let previous)? = objects.last {
                objects[objects.count - 1] = .text(previous + text)
                return
            }
        }
        objects.append(object)
    }

    static func inline(_ node: SyntaxNode, trim: Bool = false, softLineBreaks: Bool = true) -> [OrgObject] {
        var objects: [OrgObject] = []
        var pendingText = ""
        func flushText() {
            guard !pendingText.isEmpty else { return }
            let normalized = softLineBreaks ? pendingText.replacingOccurrences(of: #"[ \t]*\r?\n[ \t]*"#, with: " ", options: .regularExpression) : pendingText
            append(.text(normalized), to: &objects)
            pendingText = ""
        }
        for element in node.elements {
            switch element {
            case .token(let token):
                guard token.kind != .marker else { continue }
                let text = token.text
                pendingText += text
            case .node(let child):
                let converted = object(child)
                if case .text(let text) = converted { pendingText += text }
                else {
                    flushText()
                    append(converted, to: &objects)
                }
            }
        }
        flushText()
        if trim {
            if case .text(let text)? = objects.first {
                objects[0] = .text(String(text.drop(while: { $0.isWhitespace })))
            }
            if case .text(let text)? = objects.last {
                objects[objects.count - 1] = .text(String(text.reversed().drop(while: { $0.isWhitespace }).reversed()))
            }
            objects.removeAll { $0 == .text("") }
        }
        return objects
    }

    static func object(_ node: SyntaxNode) -> OrgObject {
        switch node.kind {
        case .bold: return .bold(inline(node))
        case .italic: return .italic(inline(node))
        case .underline: return .underline(inline(node))
        case .strikeThrough: return .strikeThrough(inline(node))
        case .verbatim: return .verbatim(String(node.text.dropFirst().dropLast()))
        case .code: return .code(String(node.text.dropFirst().dropLast()))
        case .superscript:
            return .superscript(node.tokens.contains { $0.kind == .marker }
                ? inline(node) : OrgParser.parseInline(String(node.text.dropFirst())))
        case .lineBreak: return .lineBreak
        case .link:
            let raw = node.tokens.first { $0.kind == .linkPath }?.text ?? node.text
            if node.tokens.first(where: { $0.kind == .linkPath }) == nil,
               raw.contains("@"), !raw.contains(":") {
                return .link(OrgLink(target: .external("mailto:" + raw), description: [.text(raw)]))
            }
            let target = normalizeOrgLinkTarget(raw.hasPrefix("<") && raw.hasSuffix(">") ? String(raw.dropFirst().dropLast()) : raw)
            if let description = node.firstChild(.linkDescription) {
                var inner = description.text
                while inner.hasPrefix("["), inner.hasSuffix("]"), inner.count > 2 { inner = String(inner.dropFirst().dropLast()) }
                let source = normalizeOrgLinkTarget(inner)
                let isWrapped = inner != description.text
                let content: [OrgObject] = isImagePath(source) && (isWrapped || inner.hasPrefix("file:") || inner.hasPrefix("http"))
                    ? [.image(OrgFigure(source: source))] : inline(description)
                return .link(OrgLink(target: linkTarget(target), description: content))
            }
            if isImagePath(target) { return .image(OrgFigure(source: target)) }
            return .link(OrgLink(target: linkTarget(target)))
        case .timestamp:
            guard let stamp = Timestamp.parse(node.text) else { return .text(node.text) }
            func date(_ point: Timestamp.Point) -> String {
                String(format: "%04d-%02d-%02d", point.year, point.month, point.day)
            }
            func time(_ point: Timestamp.Point) -> String? {
                guard let hour = point.hour, let minute = point.minute else { return nil }
                return String(format: "%02d:%02d", hour, minute)
            }
            let dateRange = node.text.contains("--")
            return .timestamp(OrgTimestamp(date: date(stamp.start), time: time(stamp.start),
                endTime: dateRange ? nil : stamp.end.flatMap(time),
                endDate: dateRange ? stamp.end.map(date) : nil, active: stamp.active))
        case .footnoteReference:
            let body = node.text.dropFirst(4).dropLast()
            let parts = body.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
            let label = parts.first.map(String.init) ?? ""
            return .footnoteRef(label: label.isEmpty ? "anonymous-\(node.offset)" : label,
                inline: parts.count > 1 ? OrgParser.parseInline(String(parts[1])) : nil)
        case .latexFragment:
            let raw = node.text
            if raw.hasPrefix("$$"), raw.hasSuffix("$$") {
                return .math(OrgMath(tex: String(raw.dropFirst(2).dropLast(2)), display: true, source: raw))
            }
            if raw.hasPrefix("$"), raw.hasSuffix("$") {
                return .math(OrgMath(tex: String(raw.dropFirst().dropLast()), display: false, source: raw))
            }
            if raw.hasPrefix(#"\("#) || raw.hasPrefix(#"\["#) {
                return .math(OrgMath(tex: String(raw.dropFirst(2).dropLast(2)), display: raw.hasPrefix(#"\["#), source: raw))
            }
            if raw.hasPrefix(#"\begin{"#) {
                return .math(OrgMath(tex: raw, display: true, source: raw))
            }
            return .text(raw)
        default: return .text(node.text)
        }
    }

    private static func linkTarget(_ target: String) -> OrgLinkTarget {
        if target.hasPrefix("id:") { return .id(String(target.dropFirst(3))) }
        if target.hasPrefix("http://") || target.hasPrefix("https://") || target.hasPrefix("mailto:") || target.hasPrefix("#") {
            return .external(target)
        }
        return .file(target)
    }

    private static func isImagePath(_ path: String) -> Bool {
        [".png", ".jpg", ".jpeg", ".gif", ".webp", ".svg", ".bmp", ".heic"].contains { path.lowercased().hasSuffix($0) }
    }
}
