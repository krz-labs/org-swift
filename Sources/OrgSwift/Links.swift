/// Strip org's `file:` link prefix. `[[file:diagram.png]]` targets a local path the same
/// way `[[diagram.png]]` does; the scheme is org bookkeeping, not part of the URL.
func normalizeOrgLinkTarget(_ target: String) -> String {
    target.hasPrefix("file:") ? String(target.dropFirst(5)) : target
}


private func isRenderableImageSource(_ source: String) -> Bool {
    let lowercased = source.lowercased()
    return [".png", ".jpg", ".jpeg", ".gif", ".webp", ".svg", ".bmp", ".heic"]
        .contains(where: { lowercased.hasSuffix($0) })
}

/// If a whole line is just an image link with no description (`[[file:x.png]]`), return its
/// path (with `file:` stripped). A link carrying a description is not a standalone image.
func standaloneOrgImage(in line: String) -> String? {
    let trimmed = line.trimmingWhitespace()
    guard trimmed.hasPrefix("[[") && trimmed.hasSuffix("]]") else { return nil }
    let inner = String(trimmed.dropFirst(2).dropLast(2))
    guard !inner.containsText("][") else { return nil }
    let path = normalizeOrgLinkTarget(inner)
    guard isRenderableImageSource(path) else { return nil }
    return path
}


func resolveRepositoryLinkURL(
    _ source: String,
    host: String,
    owner: String,
    repositoryName: String,
    ref: String,
    readmePath: String?,
    pathSegment: String = "blob"
) -> String? {
    let trimmedSource = source.trimmingWhitespaceAndNewlines()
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
    let trimmedSource = source.trimmingWhitespaceAndNewlines()
    guard !trimmedSource.isEmpty else { return nil }

    if trimmedSource.hasPrefix("http://") || trimmedSource.hasPrefix("https://") || trimmedSource.hasPrefix("data:") {
        return trimmedSource
    }

    let relativePath: String
    if trimmedSource.hasPrefix("/") {
        relativePath = String(trimmedSource.dropFirst())
    } else {
        let readmeDirectory = (readmePath ?? "").split(separator: "/").dropLast()
        relativePath = normalizeRepositoryPath(
            (readmeDirectory + [trimmedSource[...]]).joined(separator: "/")
        )
    }

    guard !relativePath.isEmpty else { return nil }
    let encodedOwner = percentEncoded(owner, allowing: isURLPathAllowedByte)
    let encodedRepository = percentEncoded(repositoryName, allowing: isURLPathAllowedByte)
    let encodedRef = percentEncoded(ref, allowing: isURLPathAllowedByte)
    let encodedRelativePath = relativePath
        .split(separator: "/", omittingEmptySubsequences: false)
        .map { percentEncoded($0, allowing: isURLPathAllowedByte) }
        .joined(separator: "/")
    let encodedSegment = percentEncoded(pathSegment, allowing: isURLPathAllowedByte)
    return "https://\(host)/\(encodedOwner)/\(encodedRepository)/\(encodedSegment)/\(encodedRef)/\(encodedRelativePath)"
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
