import Foundation

/// `^(\d+)\.\s+(.+)$`
func orderedListItem(in line: String) -> String? {
    let digits = line.prefix(while: \.isNumber)
    let afterDigits = line[digits.endIndex...]
    guard !digits.isEmpty, afterDigits.first == ".",
          let text = textAfterWhitespace(afterDigits.dropFirst()) else { return nil }
    return String(text)
}

/// True if a line (already outdented to its level) starts a list item at column 0.
func isListMarkerLine(_ line: String) -> Bool {
    line.hasPrefix("- ") || line.hasPrefix("+ ") || orderedListItem(in: line) != nil
}

func isIndentedContinuationLine(_ line: String) -> Bool {
    guard !line.trimmingCharacters(in: .whitespaces).isEmpty else { return false }
    guard let first = line.first else { return false }
    return first == " " || first == "\t"
}