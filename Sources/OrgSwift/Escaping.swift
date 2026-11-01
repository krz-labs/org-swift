// MARK: - HTML Escaping

func escapeHTML(_ text: String) -> String {
    escaping(text, apostrophe: false)
}

func escapeHTMLAttribute(_ text: String) -> String {
    escaping(text, apostrophe: true)
}

/// Replace `&`, `<`, `>`, `"` (and `'` when asked) by scalar, copying the runs between them.
private func escaping(_ text: String, apostrophe: Bool) -> String {
    var result = ""
    let bytes = text.utf8
    var run = bytes.startIndex
    for i in bytes.indices {
        let entity: String
        switch bytes[i] {
        case UInt8(ascii: "&"): entity = "&amp;"
        case UInt8(ascii: "<"): entity = "&lt;"
        case UInt8(ascii: ">"): entity = "&gt;"
        case UInt8(ascii: "\""): entity = "&quot;"
        case UInt8(ascii: "'") where apostrophe: entity = "&#39;"
        default: continue
        }
        if result.isEmpty { result.reserveCapacity(bytes.count + 16) }
        result += text[run..<i]
        result += entity
        run = bytes.index(after: i)
    }
    if run == bytes.startIndex { return text }
    result += text[run...]
    return result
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
    let trimmedURL = rawURL.trimmingWhitespaceAndNewlines()
    guard !trimmedURL.isEmpty else { return nil }

    if allowsFragmentOnly, trimmedURL.hasPrefix("#"), trimmedURL.count > 1 {
        return trimmedURL
    }

    let bytes = Array(trimmedURL.utf8)
    if let schemeEnd = urlSchemeEnd(bytes) {
        let scheme = String(decoding: bytes[..<schemeEnd], as: UTF8.self)
        guard allowedSchemes.contains(scheme.lowercased()) else { return nil }
        // An allowed scheme with an authority that will not parse stays as written, as it did
        // when `URLComponents` refused it; the scheme alone is what makes it safe.
        return normalizedURL(bytes, schemeEnd: schemeEnd) ?? trimmedURL
    }

    // No scheme → a relative reference (`diagram.png`, `docs/x`). It cannot carry a
    // `javascript:`/`data:` payload, so it is safe to keep as-is; apps that supply a
    // resolver turn these into absolute URLs before they reach here. Reject only the
    // protocol-relative `//host` form, which points off-origin.
    guard !trimmedURL.hasPrefix("//") else { return nil }
    return trimmedURL
}

/// Where RFC 3986 `scheme` ends (at its `:`): a letter, then letters, digits, `+`, `-` or `.`.
private func urlSchemeEnd(_ bytes: [UInt8]) -> Int? {
    guard let colon = bytes.firstIndex(of: UInt8(ascii: ":")), colon > 0,
          isASCIILetterByte(bytes[0]),
          bytes[..<colon].allSatisfy({ isASCIILetterByte($0) || isASCIIDigitByte($0) || $0 == UInt8(ascii: "+")
              || $0 == UInt8(ascii: "-") || $0 == UInt8(ascii: ".") }) else { return nil }
    return colon
}

/// `URLComponents(string:)?.url?.absoluteString`. A URL whose components all hold only what
/// they may comes back as written. Otherwise it is rebuilt: a component holding a character it
/// may not, or a `%` that starts no escape, is percent-encoded whole, and an empty port is
/// dropped. Nil where `URLComponents` gives up: a host with characters a host cannot hold, or
/// a port that is not a number.
private func normalizedURL(_ bytes: [UInt8], schemeEnd: Int) -> String? {
    /// One component: the delimiter before it, its bytes, what it may hold, and what survives
    /// re-encoding.
    typealias Part = (delimiter: String, bytes: ArraySlice<UInt8>, valid: (UInt8) -> Bool, encoding: (UInt8) -> Bool)
    var parts: [Part] = []
    var i = schemeEnd + 1
    let hasAuthority = bytes[i...].starts(with: [UInt8(ascii: "/"), UInt8(ascii: "/")])
    var host: ArraySlice<UInt8> = []
    var port: ArraySlice<UInt8>?

    if hasAuthority {
        i += 2
        let end = bytes[i...].firstIndex(where: { $0 == UInt8(ascii: "/") || $0 == UInt8(ascii: "?") || $0 == UInt8(ascii: "#") })
            ?? bytes.endIndex
        let authority = bytes[i..<end]
        i = end
        var hostPort = authority
        if let at = authority.lastIndex(of: UInt8(ascii: "@")) {
            let userinfo = authority[..<at]
            if let colon = userinfo.firstIndex(of: UInt8(ascii: ":")) {
                parts.append(("", userinfo[..<colon], isUserByte, isUserByte))
                parts.append((":", userinfo[(colon + 1)...], isUserByte, isUserByte))
            } else {
                parts.append(("", userinfo, isUserByte, isUserByte))
            }
            hostPort = authority[(at + 1)...]
        }
        host = hostPort
        if let colon = hostPort.lastIndex(of: UInt8(ascii: ":")), !hostPort[colon...].contains(UInt8(ascii: "]")) {
            port = hostPort[(colon + 1)...]
            guard port!.allSatisfy(isASCIIDigitByte) else { return nil }
            host = hostPort[..<colon]
        }
        let isIPLiteral = host.first == UInt8(ascii: "[") && host.last == UInt8(ascii: "]")
        // A host outside ASCII stays as written; `URLComponents` would convert it to Punycode.
        guard isIPLiteral || hasValidEscapes(host, { $0 >= 0x80 || isUnreservedByte($0) || isSubDelimByte($0) }) else {
            return nil
        }
    }

    let pathEnd = bytes[i...].firstIndex(where: { $0 == UInt8(ascii: "?") || $0 == UInt8(ascii: "#") }) ?? bytes.endIndex
    let path = bytes[i..<pathEnd]
    i = pathEnd
    var query: ArraySlice<UInt8>?
    var fragment: ArraySlice<UInt8>?
    if i < bytes.endIndex, bytes[i] == UInt8(ascii: "?") {
        let queryEnd = bytes[i...].firstIndex(of: UInt8(ascii: "#")) ?? bytes.endIndex
        query = bytes[(i + 1)..<queryEnd]
        i = queryEnd
    }
    if i < bytes.endIndex { fragment = bytes[(i + 1)...] }

    let rebuild = !parts.allSatisfy({ hasValidEscapes($0.bytes, $0.valid) })
        || !hasValidEscapes(path, isPathCharacterByte)
        || query.map { !hasValidEscapes($0, isQueryByte) } ?? false
        || fragment.map { !hasValidEscapes($0, isQueryByte) } ?? false
    guard rebuild else { return String(decoding: bytes, as: UTF8.self) }

    func encoded(_ component: ArraySlice<UInt8>, valid: (UInt8) -> Bool, encoding: (UInt8) -> Bool) -> [UInt8] {
        hasValidEscapes(component, valid) ? Array(component) : percentEncodedBytes(component, allowing: encoding)
    }
    var result = Array(bytes[...schemeEnd])
    if hasAuthority {
        result += Array("//".utf8)
        for part in parts {
            result += Array(part.delimiter.utf8) + encoded(part.bytes, valid: part.valid, encoding: part.encoding)
        }
        if !parts.isEmpty { result.append(UInt8(ascii: "@")) }
        result += host
        if let port, !port.isEmpty { result += [UInt8(ascii: ":")] + port }
        result += encoded(path, valid: isPathCharacterByte, encoding: isPathCharacterByte)
    } else {
        // Without an authority, a `:` in the first segment would read as a scheme.
        let firstSegmentEnd = path.firstIndex(of: UInt8(ascii: "/")) ?? path.endIndex
        if hasValidEscapes(path, isPathCharacterByte) {
            result += path
        } else {
            result += percentEncodedBytes(path[..<firstSegmentEnd], allowing: isURLPathAllowedByte)
            result += percentEncodedBytes(path[firstSegmentEnd...], allowing: isPathCharacterByte)
        }
    }
    if let query { result += [UInt8(ascii: "?")] + encoded(query, valid: isQueryByte, encoding: isQueryByte) }
    if let fragment { result += [UInt8(ascii: "#")] + encoded(fragment, valid: isQueryByte, encoding: isQueryByte) }
    return String(decoding: result, as: UTF8.self)
}

/// Every byte is `valid`, or a `%` that starts an escape.
private func hasValidEscapes(_ bytes: ArraySlice<UInt8>, _ valid: (UInt8) -> Bool) -> Bool {
    var i = bytes.startIndex
    while i < bytes.endIndex {
        if valid(bytes[i]) {
            i += 1
        } else if bytes[i] == UInt8(ascii: "%"), i + 2 < bytes.endIndex,
                  isHexDigitByte(bytes[i + 1]), isHexDigitByte(bytes[i + 2]) {
            i += 3
        } else {
            return false
        }
    }
    return true
}

/// RFC 3986 path characters, `/` included.
private func isPathCharacterByte(_ byte: UInt8) -> Bool {
    isURLPathAllowedByte(byte) || byte == UInt8(ascii: ":")
}

/// A query or fragment's characters: a path's, and `?`.
private func isQueryByte(_ byte: UInt8) -> Bool {
    isPathCharacterByte(byte) || byte == UInt8(ascii: "?")
}

/// `CharacterSet.urlUserAllowed` (and `urlPasswordAllowed`, the same set).
private func isUserByte(_ byte: UInt8) -> Bool {
    isUnreservedByte(byte) || isSubDelimByte(byte)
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
    let value = afterKeyword.dropFirst().drop(while: { $0.isWhitespace })
    guard !value.contains(where: { $0.isNewline }) else { return nil }
    return (
        keyword: keyword.lowercased(),
        value: String(value).trimmingWhitespace()
    )
}

/// `^\s*-{5,}\s*$`
func isOrgHorizontalRule(_ line: String) -> Bool {
    let dashes = line.drop(while: { $0.isWhitespace }).prefix(while: { $0 == "-" })
    return dashes.count >= 5 && line[dashes.endIndex...].allSatisfy({ $0.isWhitespace })
}

/// What `\s+(.+)$` captures at the start of `text`: the rest of the line after at least one
/// whitespace character. A run of only whitespace gives up its last character, as the
/// regex does when it backtracks.
func textAfterWhitespace(_ text: Substring) -> Substring? {
    guard let first = text.first, first.isWhitespace else { return nil }
    let rest = text.drop(while: { $0.isWhitespace })
    if rest.isEmpty {
        guard text.count >= 2, let last = text.last, !last.isNewline else { return nil }
        return text.suffix(1)
    }
    return rest.contains(where: { $0.isNewline }) ? nil : rest
}

func isASCIILetter(_ c: Character) -> Bool {
    c.isASCII && c.isLetter
}

/// `[A-Za-z0-9_]`
func isASCIIWordCharacter(_ c: Character) -> Bool {
    c.isASCII && (c.isLetter || c.isNumber || c == "_")
}
