import Foundation

// MARK: - HTML Escaping

func escapeHTML(_ text: String) -> String {
    text.replacingOccurrences(of: "&", with: "&amp;")
        .replacingOccurrences(of: "<", with: "&lt;")
        .replacingOccurrences(of: ">", with: "&gt;")
        .replacingOccurrences(of: "\"", with: "&quot;")
}

func escapeHTMLAttribute(_ text: String) -> String {
    escapeHTML(text).replacingOccurrences(of: "'", with: "&#39;")
}

// MARK: - URL Sanitization

func sanitizedReadmeLinkURLString(_ rawURL: String) -> String? {
    sanitizeReadmeURLString(
        rawURL,
        allowedSchemes: ["http", "https", "mailto"],
        allowsFragmentOnly: true
    )
}

func sanitizedReadmeImageURLString(_ rawURL: String) -> String? {
    sanitizeReadmeURLString(
        rawURL,
        allowedSchemes: ["http", "https"],
        allowsFragmentOnly: false
    )
}

/// Returns a plain URL string, not an HTML attribute value — a caller building markup
/// escapes at the point it interpolates. Escaping here would corrupt the URL for every
/// other caller: `URL(string:)` on an `&amp;` gets the wrong query.
private func sanitizeReadmeURLString(
    _ rawURL: String,
    allowedSchemes: Set<String>,
    allowsFragmentOnly: Bool
) -> String? {
    let trimmedURL = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedURL.isEmpty else { return nil }

    if allowsFragmentOnly, trimmedURL.hasPrefix("#"), trimmedURL.count > 1 {
        return trimmedURL
    }

    if let scheme = URLComponents(string: trimmedURL)?.scheme?.lowercased() {
        guard allowedSchemes.contains(scheme),
              let sanitizedURL = URLComponents(string: trimmedURL)?.url?.absoluteString else {
            return nil
        }
        return sanitizedURL
    }

    // No scheme → a relative reference (`diagram.png`, `docs/x`). It cannot carry a
    // `javascript:`/`data:` payload, so it is safe to keep as-is; apps that supply a
    // resolver turn these into absolute URLs before they reach here. Reject only the
    // protocol-relative `//host` form, which points off-origin.
    guard !trimmedURL.hasPrefix("//") else { return nil }
    return trimmedURL
}

// MARK: - Line Scanners

// These run on every line, so they scan by hand rather than through a regex. Each doc comment
// gives the pattern it implements; the character classes keep Swift Regex's meaning, where an
// ASCII class matches only an ASCII character, `.` anything but a newline, and `\s` and `\d`
// `Character.isWhitespace` and `Character.isNumber`.

/// `^#\+([A-Za-z][A-Za-z0-9_-]*):\s*(.*)$`, the keyword lowercased and the value trimmed.
func orgKeywordDirective(in line: String) -> (keyword: String, value: String)? {
    guard line.hasPrefix("#+") else { return nil }
    let rest = line.dropFirst(2)
    guard let first = rest.first, isASCIILetter(first) else { return nil }
    let keyword = rest.prefix(while: { isASCIIWordCharacter($0) || $0 == "-" })
    let afterKeyword = rest[keyword.endIndex...]
    guard afterKeyword.first == ":" else { return nil }
    let value = afterKeyword.dropFirst().drop(while: \.isWhitespace)
    guard !value.contains(where: \.isNewline) else { return nil }
    return (
        keyword: keyword.lowercased(),
        value: String(value).trimmingCharacters(in: .whitespaces)
    )
}

/// `^\s*-{5,}\s*$`
func isOrgHorizontalRule(_ line: String) -> Bool {
    let dashes = line.drop(while: \.isWhitespace).prefix(while: { $0 == "-" })
    return dashes.count >= 5 && line[dashes.endIndex...].allSatisfy(\.isWhitespace)
}

/// What `\s+(.+)$` captures at the start of `text`: the rest of the line after at least one
/// whitespace character. A run of only whitespace gives up its last character, as the
/// regex does when it backtracks.
func textAfterWhitespace(_ text: Substring) -> Substring? {
    guard let first = text.first, first.isWhitespace else { return nil }
    let rest = text.drop(while: \.isWhitespace)
    if rest.isEmpty {
        guard text.count >= 2, let last = text.last, !last.isNewline else { return nil }
        return text.suffix(1)
    }
    return rest.contains(where: \.isNewline) ? nil : rest
}

func isASCIILetter(_ c: Character) -> Bool {
    c.isASCII && c.isLetter
}

/// `[A-Za-z0-9_]`
func isASCIIWordCharacter(_ c: Character) -> Bool {
    c.isASCII && (c.isLetter || c.isNumber || c == "_")
}
