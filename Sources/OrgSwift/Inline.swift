import Foundation

func processOrgInline(
    _ text: String,
    imageURLResolver: ((String) -> String?)? = nil,
    linkURLResolver: ((String) -> String?)? = nil,
    footnotes: FootnoteCollector? = nil
) -> String {
    var result = escapeHTML(text)
    var protectedFragments: [String: String] = [:]

    result = protectMatches(
        in: result,
        pattern: #"\[\[([^\]]+)\]\[\[([^\]]+)\]\]\]"#,
        protectedFragments: &protectedFragments
    ) { match, nsText in
        let destination = nsText.substring(with: match.range(at: 1))
        let source = nsText.substring(with: match.range(at: 2))
        guard let imageHTML = makeOrgImageHTML(
            source: source,
            alt: nil,
            imageURLResolver: imageURLResolver
        ) else {
            return source
        }
        let resolvedDestination = linkURLResolver?(destination) ?? destination
        guard let sanitizedURL = sanitizedReadmeLinkURLString(resolvedDestination) else {
            return imageHTML
        }
        return #"<a href="\#(sanitizedURL)">\#(imageHTML)</a>"#
    }

    result = protectOrgLinks(
        in: result,
        protectedFragments: &protectedFragments,
        imageURLResolver: imageURLResolver,
        linkURLResolver: linkURLResolver
    )

    result = protectTimestamps(in: result, protectedFragments: &protectedFragments)

    if let footnotes {
        // Assign footnote numbers in textual (forward) order first. The protect passes
        // below replace right-to-left, so registering there would number references
        // backwards and reverse the definitions section; this pre-scan fixes the order,
        // and the passes then just look up the already-assigned number.
        if let scan = try? NSRegularExpression(pattern: #"\[fn:([A-Za-z0-9_-]+)(?::([^\]]*))?\]"#) {
            let ns = result as NSString
            for m in scan.matches(in: result, range: NSRange(location: 0, length: ns.length)) {
                let label = ns.substring(with: m.range(at: 1))
                let textRange = m.range(at: 2)
                let inline = textRange.location == NSNotFound ? nil : ns.substring(with: textRange)
                _ = footnotes.reference(label: label, inline: inline)
            }
        }
        // Inline footnote `[fn:label:text]` first (more specific), then a plain reference.
        result = protectMatches(
            in: result,
            pattern: #"\[fn:([A-Za-z0-9_-]+):([^\]]*)\]"#,
            protectedFragments: &protectedFragments
        ) { match, nsText in
            let label = nsText.substring(with: match.range(at: 1))
            let inline = nsText.substring(with: match.range(at: 2))
            let n = footnotes.reference(label: label, inline: inline)
            return ##"<sup class="footnote-ref"><a id="fnr-\##(n)" href="#fn-\##(n)">\##(n)</a></sup>"##
        }
        result = protectMatches(
            in: result,
            pattern: #"\[fn:([A-Za-z0-9_-]+)\]"#,
            protectedFragments: &protectedFragments
        ) { match, nsText in
            let label = nsText.substring(with: match.range(at: 1))
            let n = footnotes.reference(label: label, inline: nil)
            return ##"<sup class="footnote-ref"><a id="fnr-\##(n)" href="#fn-\##(n)">\##(n)</a></sup>"##
        }
    }

    // Superscript: `x^2` or `x^{group}`. Must attach to a preceding character, so `3^rd`
    // works but a lone `^` does not.
    result = protectMatches(
        in: result,
        pattern: #"(?<=[A-Za-z0-9])\^(\{[^}]*\}|[A-Za-z0-9]+)"#,
        protectedFragments: &protectedFragments
    ) { match, nsText in
        var inner = nsText.substring(with: match.range(at: 1))
        if inner.hasPrefix("{") && inner.hasSuffix("}") {
            inner = String(inner.dropFirst().dropLast())
        }
        return "<sup>\(inner)</sup>"
    }

    // Bare URLs in running text become links. Bracketed `[[…]]` links are already
    // protected above, so this only sees truly bare URLs; trailing sentence punctuation is
    // left outside the link.
    result = protectMatches(
        in: result,
        pattern: #"https?://[^\s<>()\[\]]+"#,
        protectedFragments: &protectedFragments
    ) { match, nsText in
        var url = nsText.substring(with: match.range)
        var trailing = ""
        while let last = url.last, ".,;:!?".contains(last) {
            trailing = String(last) + trailing
            url.removeLast()
        }
        guard let safe = sanitizedReadmeLinkURLString(url) else { return url + trailing }
        return #"<a href="\#(safe)">\#(url)</a>"# + trailing
    }

    result = protectMatches(
        in: result,
        pattern: #"(?<!\S)~(.+?)~(?=\s|$|[.,;:!?])|(?<!\S)=(.+?)=(?=\s|$|[.,;:!?])"#,
        protectedFragments: &protectedFragments
    ) { match, nsText in
        let tildeRange = match.range(at: 1)
        let equalsRange = match.range(at: 2)
        let codeText: String
        if tildeRange.location != NSNotFound {
            codeText = nsText.substring(with: tildeRange)
        } else {
            codeText = nsText.substring(with: equalsRange)
        }
        return "<code>\(codeText)</code>"
    }
    result = protectMatches(
        in: result,
        pattern: #"(?<!\S)\+(.+?)\+(?=\s|$|[.,;:!?])"#,
        protectedFragments: &protectedFragments
    ) { match, nsText in
        let value = nsText.substring(with: match.range(at: 1))
        return "<del>\(value)</del>"
    }
    result = protectMatches(
        in: result,
        pattern: #"(?<!\S)_(.+?)_(?=\s|$|[.,;:!?])"#,
        protectedFragments: &protectedFragments
    ) { match, nsText in
        let value = nsText.substring(with: match.range(at: 1))
        return "<u>\(value)</u>"
    }

    // Bold: *text*
    result = result.replacingOccurrences(
        of: #"(?<!\S)\*(.+?)\*(?=\s|$|[.,;:!?])"#,
        with: "<strong>$1</strong>",
        options: .regularExpression
    )
    // Italic: /text/
    result = result.replacingOccurrences(
        of: #"(?<!\S)/(.+?)/(?=\s|$|[.,;:!?])"#,
        with: "<em>$1</em>",
        options: .regularExpression
    )
    result = replaceMatches(
        in: result,
        pattern: #"(?i)(?<![\w.%+\-])([A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,})(?![\w\-])"#
    ) { match, nsText in
        guard !isInsideHTMLTag(nsText, range: match.range) else {
            return nsText.substring(with: match.range)
        }
        let email = nsText.substring(with: match.range(at: 1))
        let href = escapeHTMLAttribute("mailto:\(email)")
        return #"<a href="\#(href)">\#(email)</a>"#
    }

    for (token, fragment) in protectedFragments {
        result = result.replacingOccurrences(of: token, with: fragment)
    }

    return result
}
