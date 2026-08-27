import Foundation

// Org timestamps: active `<2024-01-15 Mon>`, inactive `[2024-01-15 Mon]`, with a time
// `<… 10:30>`, a same-day time range `<… 10:00-11:45>`, and a multi-day range
// `<…>--<…>`. Rendered as `<time>` elements the way orgo does: the date is data a
// browser can act on, day names and repeater/warning cookies are dropped, and a range
// becomes two `<time>`s joined by an en-dash. The interior arrives already
// HTML-escaped, so these operate on `&lt;…&gt;` / `[…]`.

/// Render one timestamp interior (no surrounding brackets) as one or two `<time>`
/// elements. `interior` is e.g. "2024-01-15 Mon", "2024-01-15 Mon 10:30",
/// "2024-01-15 Mon 10:00-11:45". A day name and any repeater/warning cookie are ignored.
func renderTimestamp(interior: String, inactive: Bool) -> String {
    let ns = interior as NSString
    let full = NSRange(location: 0, length: ns.length)
    let cssClass = inactive ? "timestamp inactive" : "timestamp"

    guard let dateRegex = try? NSRegularExpression(pattern: #"\d{4}-\d{2}-\d{2}"#),
          let dateMatch = dateRegex.firstMatch(in: interior, range: full) else {
        // No date — not really a timestamp; hand the text back untouched.
        return interior
    }
    let date = ns.substring(with: dateMatch.range)

    var startTime: String?
    var endTime: String?
    if let timeRegex = try? NSRegularExpression(pattern: #"(\d{2}:\d{2})(?:-(\d{2}:\d{2}))?"#),
       let timeMatch = timeRegex.firstMatch(in: interior, range: full) {
        startTime = ns.substring(with: timeMatch.range(at: 1))
        let endRange = timeMatch.range(at: 2)
        if endRange.location != NSNotFound {
            endTime = ns.substring(with: endRange)
        }
    }

    func time(_ datetime: String, _ text: String) -> String {
        #"<time class="\#(cssClass)" datetime="\#(datetime)">\#(text)</time>"#
    }

    if let startTime, let endTime {
        return time("\(date)T\(startTime)", "\(date) \(startTime)")
            + "&#8211;"
            + time("\(date)T\(endTime)", endTime)
    }
    if let startTime {
        return time("\(date)T\(startTime)", "\(date) \(startTime)")
    }
    return time(date, date)
}

/// Extract every timestamp in already-escaped inline text into protected fragments,
/// leaving placeholders behind so later emphasis passes cannot touch a `<time>`.
func protectTimestamps(in text: String, protectedFragments: inout [String: String]) -> String {
    var result = text

    // Multi-day range first, so its two `<…>` are consumed as one unit before the
    // single-timestamp pass sees them. `--` between them becomes the en-dash.
    result = protectMatches(
        in: result,
        pattern: #"&lt;(\d{4}-\d{2}-\d{2}[^&]*?)&gt;--&lt;(\d{4}-\d{2}-\d{2}[^&]*?)&gt;"#,
        protectedFragments: &protectedFragments
    ) { match, nsText in
        let a = nsText.substring(with: match.range(at: 1))
        let b = nsText.substring(with: match.range(at: 2))
        return renderTimestamp(interior: a, inactive: false)
            + "&#8211;"
            + renderTimestamp(interior: b, inactive: false)
    }

    // Active single.
    result = protectMatches(
        in: result,
        pattern: #"&lt;(\d{4}-\d{2}-\d{2}[^&]*?)&gt;"#,
        protectedFragments: &protectedFragments
    ) { match, nsText in
        renderTimestamp(interior: nsText.substring(with: match.range(at: 1)), inactive: false)
    }

    // Inactive. Requires a date inside, so `[not a stamp]` is left alone.
    result = protectMatches(
        in: result,
        pattern: #"\[(\d{4}-\d{2}-\d{2}[^\]]*?)\]"#,
        protectedFragments: &protectedFragments
    ) { match, nsText in
        renderTimestamp(interior: nsText.substring(with: match.range(at: 1)), inactive: true)
    }

    return result
}
