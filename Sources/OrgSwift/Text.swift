// Standard-library stand-ins for the Foundation string operations the HTML path needs, so
// OrgSwift builds where Foundation does not (Embedded Swift).

// MARK: - Trimming

extension String {
    /// `trimmingCharacters(in: .whitespaces)`.
    func trimmingWhitespace() -> String {
        trimmingScalars(self[...], isWhitespaceScalar)
    }

    /// `trimmingCharacters(in: .whitespacesAndNewlines)`.
    func trimmingWhitespaceAndNewlines() -> String {
        trimmingScalars(self[...]) { isWhitespaceScalar($0) || isNewlineScalar($0) }
    }
}

extension Substring {
    /// `trimmingCharacters(in: .whitespaces)`.
    func trimmingWhitespace() -> String {
        trimmingScalars(self, isWhitespaceScalar)
    }
}

/// Trims by scalar, as `CharacterSet` does, so a combining mark after a space survives.
private func trimmingScalars(_ text: Substring, _ isTrimmed: (Unicode.Scalar) -> Bool) -> String {
    let scalars = text.unicodeScalars
    guard let first = scalars.firstIndex(where: { !isTrimmed($0) }),
          let last = scalars.lastIndex(where: { !isTrimmed($0) }) else { return "" }
    return String(scalars[first...last])
}

/// `CharacterSet.whitespaces`: tab, the space separators (Zs), and U+200B.
func isWhitespaceScalar(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x09, 0x20, 0xA0, 0x1680, 0x2000...0x200B, 0x202F, 0x205F, 0x3000: return true
    default: return false
    }
}

/// `CharacterSet.newlines`.
func isNewlineScalar(_ scalar: Unicode.Scalar) -> Bool {
    switch scalar.value {
    case 0x0A...0x0D, 0x85, 0x2028, 0x2029: return true
    default: return false
    }
}

// MARK: - Searching

extension StringProtocol {
    /// The first range of `needle`, compared by `Character`.
    func firstRange(ofText needle: String) -> Range<Index>? {
        guard let head = needle.first else { return startIndex..<startIndex }
        var from = startIndex
        while let candidate = self[from...].firstIndex(of: head) {
            var i = candidate
            var j = needle.startIndex
            while i < endIndex, j < needle.endIndex, self[i] == needle[j] {
                formIndex(after: &i)
                needle.formIndex(after: &j)
            }
            if j == needle.endIndex { return candidate..<i }
            from = index(after: candidate)
        }
        return nil
    }

    func containsText(_ needle: String) -> Bool {
        firstRange(ofText: needle) != nil
    }
}

// MARK: - Lines

/// Split on `\n`, `\r\n` and `\r`, keeping empty lines, including a trailing one.
func splitLines(_ text: String) -> [String] {
    var lines: [String] = []
    let bytes = text.utf8
    var start = bytes.startIndex
    var i = start
    while i < bytes.endIndex {
        let byte = bytes[i]
        if byte == UInt8(ascii: "\n") || byte == UInt8(ascii: "\r") {
            lines.append(String(text[start..<i]))
            bytes.formIndex(after: &i)
            if byte == UInt8(ascii: "\r"), i < bytes.endIndex, bytes[i] == UInt8(ascii: "\n") {
                bytes.formIndex(after: &i)
            }
            start = i
        } else {
            bytes.formIndex(after: &i)
        }
    }
    lines.append(String(text[start...]))
    return lines
}

// MARK: - Percent-encoding

/// `addingPercentEncoding(withAllowedCharacters:)`: each UTF-8 byte `allowed` rejects, and
/// every `%`, as `%XX`.
func percentEncoded<S: StringProtocol>(_ text: S, allowing allowed: (UInt8) -> Bool) -> String {
    String(decoding: percentEncodedBytes(text.utf8, allowing: allowed), as: UTF8.self)
}

func percentEncodedBytes<S: Sequence<UInt8>>(_ bytes: S, allowing allowed: (UInt8) -> Bool) -> [UInt8] {
    let hex = Array("0123456789ABCDEF".utf8)
    var result: [UInt8] = []
    result.reserveCapacity(bytes.underestimatedCount)
    for byte in bytes {
        if allowed(byte) && byte != UInt8(ascii: "%") {
            result.append(byte)
        } else {
            result.append(UInt8(ascii: "%"))
            result.append(hex[Int(byte >> 4)])
            result.append(hex[Int(byte & 0x0F)])
        }
    }
    return result
}

func isASCIILetterByte(_ byte: UInt8) -> Bool {
    (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte) || (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte)
}

func isASCIIDigitByte(_ byte: UInt8) -> Bool {
    (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
}

func isHexDigitByte(_ byte: UInt8) -> Bool {
    switch byte {
    case UInt8(ascii: "0")...UInt8(ascii: "9"), UInt8(ascii: "A")...UInt8(ascii: "F"),
         UInt8(ascii: "a")...UInt8(ascii: "f"): return true
    default: return false
    }
}

/// RFC 3986 `unreserved`.
func isUnreservedByte(_ byte: UInt8) -> Bool {
    switch byte {
    case UInt8(ascii: "A")...UInt8(ascii: "Z"), UInt8(ascii: "a")...UInt8(ascii: "z"),
         UInt8(ascii: "0")...UInt8(ascii: "9"),
         UInt8(ascii: "-"), UInt8(ascii: "."), UInt8(ascii: "_"), UInt8(ascii: "~"): return true
    default: return false
    }
}

/// RFC 3986 `sub-delims`.
func isSubDelimByte(_ byte: UInt8) -> Bool {
    switch byte {
    case UInt8(ascii: "!"), UInt8(ascii: "$"), UInt8(ascii: "&"), UInt8(ascii: "'"),
         UInt8(ascii: "("), UInt8(ascii: ")"), UInt8(ascii: "*"), UInt8(ascii: "+"),
         UInt8(ascii: ","), UInt8(ascii: ";"), UInt8(ascii: "="): return true
    default: return false
    }
}

/// `CharacterSet.urlPathAllowed`, which leaves out `:`.
func isURLPathAllowedByte(_ byte: UInt8) -> Bool {
    isUnreservedByte(byte) || isSubDelimByte(byte) || byte == UInt8(ascii: "@") || byte == UInt8(ascii: "/")
}
