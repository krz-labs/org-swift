import Foundation

public enum Links {
    /// `org-link-escape`.
    public static func escape(_ link: String) -> String {
        let regex = RegexCache.compile("(\\\\*)([\\[\\]]|$)")
        let ns = link as NSString
        var out = link
        for m in regex.matches(in: link, range: NSRange(location: 0, length: ns.length)).reversed() {
            let run = ns.substring(with: m.range(at: 1))
            out = (out as NSString).replacingCharacters(in: m.range(at: 1), with: run + run + (m.range(at: 2).length > 0 ? "\\" : ""))
        }
        return out
    }

    /// `org-link-make-string`.
    public static func makeString(_ link: String, _ description: String?) -> String {
        let zeroWidthSpace = "\u{200B}"
        let description = description.flatMap { d -> String? in
            guard d.contains(where: { !$0.isWhitespace }) else { return nil }
            return d.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\\]$", with: "]" + zeroWidthSpace, options: .regularExpression)
                .replacingOccurrences(of: "\\]\\]", with: "]" + zeroWidthSpace + "]", options: .regularExpression)
        }
        return "[[" + escape(link) + "]" + (description.map { "[" + $0 + "]" } ?? "") + "]"
    }

    /// `org-link--normalize-string` of a heading title: statistics cookies and runs of space go.
    public static func normalizedTitle(_ title: String) -> String {
        var t = title
        if t == "COMMENT" { t = "" } else if t.hasPrefix("COMMENT ") { t = String(t.dropFirst(8)) }
        t = t.replacingOccurrences(of: "\\[[0-9]*(%|/[0-9]*)\\]", with: " ", options: .regularExpression)
        t = t.replacingOccurrences(of: "[ \\t]+", with: " ", options: .regularExpression)
        return t.trimmingCharacters(in: .whitespaces)
    }
}
