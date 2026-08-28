import Foundation

func protectOrgLinks(
    in text: String,
    protectedFragments: inout [String: String],
    imageURLResolver: ((String) -> String?)? = nil,
    linkURLResolver: ((String) -> String?)? = nil
) -> String {
    var result = text

    while let range = result.range(of: "[[") {
        guard let parsed = parseOrgLink(in: result, from: range.lowerBound) else {
            break
        }
        let token = "ZZPROTECTED\(protectedFragments.count)ZZ"
        protectedFragments[token] = renderOrgLink(
            destination: parsed.destination,
            label: parsed.label,
            imageURLResolver: imageURLResolver,
            linkURLResolver: linkURLResolver
        )
        result.replaceSubrange(parsed.range, with: token)
    }

    return result
}

private func parseOrgLink(
    in text: String,
    from start: String.Index
) -> (range: Range<String.Index>, destination: String, label: String?)? {
    guard text[start...].hasPrefix("[[") else { return nil }

    var index = text.index(start, offsetBy: 2)
    let descSeparator = text[index...].range(of: "][")?.lowerBound
    let plainClose = text[index...].range(of: "]]")?.lowerBound
    // A `][` only starts a description when it comes before this link's closing `]]`;
    // otherwise it belongs to a later link and this one has no description.
    guard let destinationEnd = descSeparator,
          plainClose == nil || destinationEnd < plainClose! else {
        guard let end = plainClose else { return nil }
        return (start..<text.index(end, offsetBy: 2), String(text[index..<end]), nil)
    }

    let destination = String(text[index..<destinationEnd])
    index = text.index(destinationEnd, offsetBy: 2)
    let labelStart = index
    var depth = 0

    while index < text.endIndex {
        if text[index...].hasPrefix("[[") {
            depth += 1
            index = text.index(index, offsetBy: 2)
            continue
        }
        if text[index...].hasPrefix("]]") {
            if depth == 0 {
                let end = text.index(index, offsetBy: 2)
                return (start..<end, destination, String(text[labelStart..<index]))
            }
            depth -= 1
            index = text.index(index, offsetBy: 2)
            continue
        }
        index = text.index(after: index)
    }

    return nil
}

/// Strip org's `file:` link prefix. `[[file:diagram.png]]` targets a local path the same
/// way `[[diagram.png]]` does; the scheme is org bookkeeping, not part of the URL.
func normalizeOrgLinkTarget(_ target: String) -> String {
    target.hasPrefix("file:") ? String(target.dropFirst(5)) : target
}

/// If a link *description* is itself an image reference — `[[img]]`, a `file:` image, or an
/// image URL — return its source, so the image becomes the link's content. A bare relative
/// string (`img.png`) is a plain text description, not an image.
private func descriptionImageSource(_ label: String) -> String? {
    if label.hasPrefix("[["), label.hasSuffix("]]") {
        return String(label.dropFirst(2).dropLast(2))
    }
    if label.hasPrefix("file:") || label.hasPrefix("http://") || label.hasPrefix("https://") {
        return label
    }
    return nil
}

private func renderOrgLink(
    destination rawDestination: String,
    label: String?,
    imageURLResolver: ((String) -> String?)? = nil,
    linkURLResolver: ((String) -> String?)? = nil
) -> String {
    // `id:` links target a heading by its :ID:/:CUSTOM_ID:; org exports them as an
    // in-page fragment link, with the id itself as the text when there is no description.
    if rawDestination.hasPrefix("id:") {
        let id = String(rawDestination.dropFirst(3))
        let text = label.map {
            processOrgInline($0, imageURLResolver: imageURLResolver, linkURLResolver: linkURLResolver)
        } ?? escapeHTML(id)
        return ##"<a href="#\##(escapeHTMLAttribute(id))">\##(text)</a>"##
    }
    let destination = normalizeOrgLinkTarget(rawDestination)
    // A description that is itself an image link (`[[url][file:badge.svg]]`, the common
    // build-badge form, or the double-bracketed `[[url][[badge.svg]]]`) makes the image the
    // clickable content of the link. A plain-text description like `img.png` stays text.
    if let label, let source = descriptionImageSource(label),
       let imageHTML = makeOrgImageHTML(source: source, alt: nil, imageURLResolver: imageURLResolver) {
        let resolvedDestination = linkURLResolver?(destination) ?? destination
        guard let sanitizedURL = sanitizedReadmeLinkURLString(resolvedDestination) else {
            return imageHTML
        }
        return #"<a href="\#(sanitizedURL)">\#(imageHTML)</a>"#
    }

    // A bare `[[image]]` with no description is an inline image. `[[image][text]]` is a
    // link whose text happens to point at an image — org renders it as a link, not an
    // image, so only take the image path when there is no description.
    if label == nil, let imageHTML = makeOrgImageHTML(
        source: destination,
        alt: nil,
        imageURLResolver: imageURLResolver
    ) {
        return imageHTML
    }

    let resolvedDestination = linkURLResolver?(destination) ?? destination
    guard let sanitizedURL = sanitizedReadmeLinkURLString(resolvedDestination) else {
        return label ?? destination
    }

    let renderedLabel = label.map {
        processOrgInline($0, imageURLResolver: imageURLResolver, linkURLResolver: linkURLResolver)
    } ?? destination
    return #"<a href="\#(sanitizedURL)">\#(renderedLabel)</a>"#
}

func makeOrgImageHTML(
    source rawSource: String,
    alt: String?,
    imageURLResolver: ((String) -> String?)?
) -> String? {
    let source = normalizeOrgLinkTarget(rawSource)
    guard isRenderableImageSource(source) else { return nil }
    let resolvedSource = imageURLResolver?(source) ?? source
    guard let sanitizedSource = sanitizedReadmeImageURLString(resolvedSource) else { return nil }
    let altText = escapeHTMLAttribute(alt ?? "")
    return #"<img src="\#(sanitizedSource)" alt="\#(altText)">"#
}

private func isRenderableImageSource(_ source: String) -> Bool {
    let lowercased = source.lowercased()
    return [".png", ".jpg", ".jpeg", ".gif", ".webp", ".svg", ".bmp", ".heic"]
        .contains(where: { lowercased.hasSuffix($0) })
}

/// If a whole line is just an image link with no description (`[[file:x.png]]`), return its
/// path (with `file:` stripped). A link carrying a description is not a standalone image.
func standaloneOrgImage(in line: String) -> String? {
    let trimmed = line.trimmingCharacters(in: .whitespaces)
    guard trimmed.hasPrefix("[[") && trimmed.hasSuffix("]]") else { return nil }
    let inner = String(trimmed.dropFirst(2).dropLast(2))
    guard !inner.contains("][") else { return nil }
    let path = normalizeOrgLinkTarget(inner)
    guard isRenderableImageSource(path) else { return nil }
    return path
}

/// Build the `<img>` for a figure or bare image. `alt` comes from the caption (markup
/// stripped) when present, else from an `:alt` in `#+ATTR_HTML`, else empty; the remaining
/// `#+ATTR_HTML` pairs become attributes.
func makeFigureImageHTML(
    path: String,
    caption: String?,
    attrHtml: String?,
    imageURLResolver: ((String) -> String?)?
) -> String {
    let resolved = imageURLResolver?(path) ?? path
    let src = sanitizedReadmeImageURLString(resolved) ?? escapeHTMLAttribute(path)
    let attrs = attrHtml.map(parseAttrHtml) ?? []

    let alt: String
    if let caption {
        alt = stripOrgEmphasis(caption)
    } else if let attrAlt = attrs.first(where: { $0.key == "alt" })?.value {
        alt = attrAlt
    } else {
        alt = ""
    }

    var html = #"<img src="\#(src)" alt="\#(escapeHTMLAttribute(alt))""#
    for (key, value) in attrs where key != "alt" {
        html += " \(escapeHTMLAttribute(key))=\"\(escapeHTMLAttribute(value))\""
    }
    html += ">"
    return html
}

/// Parse `#+ATTR_HTML` `:key value` pairs, honoring quoted values (`:alt "a cat, sitting"`).
private func parseAttrHtml(_ value: String) -> [(key: String, value: String)] {
    guard let regex = try? NSRegularExpression(pattern: #":([A-Za-z_][A-Za-z0-9_-]*)\s+("[^"]*"|\S+)"#) else {
        return []
    }
    let ns = value as NSString
    var result: [(String, String)] = []
    for m in regex.matches(in: value, range: NSRange(location: 0, length: ns.length)) {
        let key = ns.substring(with: m.range(at: 1)).lowercased()
        var v = ns.substring(with: m.range(at: 2))
        if v.count >= 2, v.hasPrefix("\""), v.hasSuffix("\"") {
            v = String(v.dropFirst().dropLast())
        }
        result.append((key, v))
    }
    return result
}

/// Strip paired org emphasis markers for plain-text uses like an image `alt`.
private func stripOrgEmphasis(_ s: String) -> String {
    guard let regex = try? NSRegularExpression(pattern: #"(?<!\S)([/*_+=~])(.+?)\1(?=\s|$|[.,;:!?])"#) else {
        return s
    }
    var result = s
    for _ in 0..<3 {
        let ns = result as NSString
        let matches = regex.matches(in: result, range: NSRange(location: 0, length: ns.length))
        if matches.isEmpty { break }
        for m in matches.reversed() {
            let inner = ns.substring(with: m.range(at: 2))
            result = (result as NSString).replacingCharacters(in: m.range, with: inner)
        }
    }
    return result
}

// MARK: - Relative link/image resolution

func resolveRepositoryLinkURL(
    _ source: String,
    host: String,
    owner: String,
    repositoryName: String,
    ref: String,
    readmePath: String?,
    pathSegment: String = "blob"
) -> String? {
    let trimmedSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedSource.isEmpty else { return nil }

    if trimmedSource.hasPrefix("http://") || trimmedSource.hasPrefix("https://")
        || trimmedSource.hasPrefix("mailto:") || trimmedSource.hasPrefix("#") {
        return trimmedSource
    }

    return resolveRepositoryAssetURL(
        trimmedSource,
        host: host,
        owner: owner,
        repositoryName: repositoryName,
        ref: ref,
        readmePath: readmePath,
        pathSegment: pathSegment
    )
}

func resolveRepositoryAssetURL(
    _ source: String,
    host: String,
    owner: String,
    repositoryName: String,
    ref: String,
    readmePath: String?,
    pathSegment: String = "blob"
) -> String? {
    let trimmedSource = source.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedSource.isEmpty else { return nil }

    if trimmedSource.hasPrefix("http://") || trimmedSource.hasPrefix("https://") || trimmedSource.hasPrefix("data:") {
        return trimmedSource
    }

    let relativePath: String
    if trimmedSource.hasPrefix("/") {
        relativePath = String(trimmedSource.dropFirst())
    } else {
        let readmeDirectory = (readmePath as NSString?)?.deletingLastPathComponent ?? ""
        relativePath = normalizeRepositoryPath(
            (readmeDirectory as NSString).appendingPathComponent(trimmedSource)
        )
    }

    guard !relativePath.isEmpty else { return nil }
    var components = URLComponents()
    components.scheme = "https"
    components.host = host
    let encodedOwner = owner.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? owner
    let encodedRepository = repositoryName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? repositoryName
    let encodedRef = ref.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ref
    let encodedRelativePath = relativePath
        .split(separator: "/", omittingEmptySubsequences: false)
        .map { segment in
            String(segment).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String(segment)
        }
        .joined(separator: "/")
    let encodedSegment = pathSegment.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? pathSegment
    components.percentEncodedPath = "/\(encodedOwner)/\(encodedRepository)/\(encodedSegment)/\(encodedRef)/\(encodedRelativePath)"
    return components.string
}

private func normalizeRepositoryPath(_ path: String) -> String {
    var components: [String] = []

    for part in path.split(separator: "/") {
        switch part {
        case ".":
            continue
        case "..":
            if !components.isEmpty {
                components.removeLast()
            }
        default:
            components.append(String(part))
        }
    }

    return components.joined(separator: "/")
}
