import Foundation

/// Detect a reference-style footnote definition line: `[fn:label] text…`. Returns the
/// label and the definition text, or nil if the line is not one.
///
/// `^\[fn:([A-Za-z0-9_-]+)\]\s+(.+)$`
func orgFootnoteDefinition(in line: String) -> (label: String, text: String)? {
    guard line.hasPrefix("[fn:") else { return nil }
    let rest = line.dropFirst(4)
    let label = rest.prefix(while: { isASCIIWordCharacter($0) || $0 == "-" })
    let afterLabel = rest[label.endIndex...]
    guard !label.isEmpty, afterLabel.first == "]",
          let text = textAfterWhitespace(afterLabel.dropFirst()) else {
        return nil
    }
    return (String(label), String(text))
}
