import Foundation

// Org footnotes: references `[fn:1]` in running text, inline footnotes that define at the
// point of use `[fn:label:text]`, and reference-style definitions on their own line
// `[fn:1] the definition`. References become `<sup>` anchors; the definitions are
// collected and emitted as a `<section class="footnotes">` at the end of the document, in
// order of first reference — matching orgo's `ox-html` shape.

/// Accumulates footnote references and definitions across a document render. A single
/// instance lives for one `orgToHTML` call; references register as paragraphs flush, and
/// the section is rendered once at the end.
final class FootnoteCollector {
    private(set) var order: [String] = []
    private var numbers: [String: Int] = [:]
    private var inlineText: [String: String] = [:]
    private var definitions: [String: String] = [:]

    var hasEntries: Bool { !order.isEmpty }

    /// Register a reference and return its display number. `inline` is the text of an
    /// inline footnote (`[fn:label:inline]`), nil for a plain reference.
    func reference(label: String, inline: String?) -> Int {
        let number: Int
        if let existing = numbers[label] {
            number = existing
        } else {
            number = order.count + 1
            numbers[label] = number
            order.append(label)
        }
        if let inline, inlineText[label] == nil {
            inlineText[label] = inline
        }
        return number
    }

    /// Record a reference-style definition line. A definition can arrive before or after
    /// its reference; the number is assigned by reference order regardless.
    func define(label: String, text: String) {
        if numbers[label] == nil {
            numbers[label] = order.count + 1
            order.append(label)
        }
        definitions[label] = text
    }

    /// Render the footnotes section, or "" if there are none. `inlineRenderer` renders a
    /// block definition's own inline markup (it must not itself collect footnotes). Inline
    /// footnote text was captured mid-inline and is already escaped, so it is emitted
    /// directly — running it through `inlineRenderer` again would double-escape it.
    func renderSection(inlineRenderer: (String) -> String) -> String {
        guard hasEntries else { return "" }
        var html = "<section class=\"footnotes\" aria-label=\"Footnotes\">\n<hr>\n<ol>\n"
        for label in order {
            let n = numbers[label] ?? 0
            let back = ##"<a class="footnote-back" href="#fnr-\##(n)" aria-label="Back to reference \##(n)">&#8617;</a>"##
            if let inline = inlineText[label] {
                html += "<li id=\"fn-\(n)\">\(inline) \(back)</li>\n"
            } else {
                let body = definitions[label].map(inlineRenderer) ?? ""
                html += "<li id=\"fn-\(n)\"><p>\(body)</p>\n \(back)</li>\n"
            }
        }
        html += "</ol>\n</section>\n"
        return html
    }
}

/// Detect a reference-style footnote definition line: `[fn:label] text…`. Returns the
/// label and the definition text, or nil if the line is not one.
func orgFootnoteDefinition(in line: String) -> (label: String, text: String)? {
    guard let match = line.firstMatch(of: /^\[fn:([A-Za-z0-9_-]+)\]\s+(.+)$/) else {
        return nil
    }
    return (String(match.1), String(match.2))
}
