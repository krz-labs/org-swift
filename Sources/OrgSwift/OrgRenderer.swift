import Foundation

/// Produces highlighted HTML for a fenced code block. Returning `nil` makes the
/// renderer fall back to an escaped `<pre><code>` block.
public protocol CodeHighlighter {
    func highlightedHTML(code: String, language: String?) -> String?
}

/// A highlighter that performs no highlighting. The renderer escapes the code
/// and wraps it in `<pre><code>` when this is used.
public struct PlainCodeHighlighter: CodeHighlighter {
    public init() {}
    public func highlightedHTML(code: String, language: String?) -> String? { nil }
}

/// Options controlling how relative links and images are resolved.
///
/// When `owner` and `repositoryName` are both non-nil, relative links and image
/// sources are rewritten to `{host}/{owner}/{repositoryName}/blob/{ref}/...`.
/// When either is nil, relative links are left as-is (and dropped by the
/// URL-scheme allowlist, which only permits absolute http/https/mailto).
public struct OrgRenderOptions: Sendable {
    /// Host used to build absolute URLs for repository-relative links.
    public var host: String
    /// Repository owner (e.g. `~deadoptic`). Nil disables relative-link resolution.
    public var owner: String?
    /// Repository name. Nil disables relative-link resolution.
    public var repositoryName: String?
    /// Git ref used in the `<segment>/<ref>` path segment.
    public var ref: String
    /// Path of the README being rendered, used to resolve paths relative to it.
    public var readmePath: String?
    /// Path segment for a resolved relative *image* URL: `<host>/<owner>/<repo>/<segment>/…`.
    /// Defaults to `blob`; forges that serve raw bytes on a different route (gitbay uses
    /// `raw`) set this so an `<img src>` points at the file, not its HTML viewer page.
    public var imagePathSegment: String
    /// Path segment for a resolved relative *link* URL. Defaults to `blob` — a link should
    /// open the file's page, not its raw bytes.
    public var linkPathSegment: String
    /// Emit a leading `<div class="org-metadata">` block for `#+TITLE`/`#+AUTHOR`/`#+DATE`.
    /// Apps that show a README title want this; orgo treats those keywords as document
    /// metadata carried by the page template, not body content, so the conformance corpus
    /// renders with this off.
    public var metadataHeader: Bool
    /// Added to every heading's star count before it becomes an `<hN>` level (clamped to
    /// 1...6). Default 0 renders `*` as `<h1>`. orgo offsets by 1 (`*` → `<h2>`) because the
    /// document title occupies `<h1>`; set this to 1 to match orgo.
    public var headingLevelOffset: Int

    public init(
        host: String = "git.sr.ht",
        owner: String? = nil,
        repositoryName: String? = nil,
        ref: String = "HEAD",
        readmePath: String? = nil,
        metadataHeader: Bool = true,
        headingLevelOffset: Int = 0,
        imagePathSegment: String = "blob",
        linkPathSegment: String = "blob"
    ) {
        self.host = host
        self.owner = owner
        self.repositoryName = repositoryName
        self.ref = ref
        self.readmePath = readmePath
        self.metadataHeader = metadataHeader
        self.headingLevelOffset = headingLevelOffset
        self.imagePathSegment = imagePathSegment
        self.linkPathSegment = linkPathSegment
    }

    /// Resolve a README *link* target to a safe absolute URL string, or nil when it cannot
    /// be made safe. Absolute `http(s)`/`mailto:` targets and `#fragment`s pass through; a
    /// repository-relative path resolves against ``readmePath`` under ``linkPathSegment``.
    ///
    /// Public because a README is not always org. An app that renders the Markdown README of
    /// the same repository has the same relative targets to resolve, and resolving them in a
    /// second place is how two surfaces of one repository drift apart.
    public func resolvedLinkURL(_ target: String) -> String? {
        OrgURLResolver(options: self).href(for: .file(normalizeOrgLinkTarget(target)))
    }

    /// The image counterpart of ``resolvedLinkURL(_:)``, resolving under ``imagePathSegment``.
    /// Stricter: only `http(s)` sources survive.
    public func resolvedImageURL(_ source: String) -> String? {
        OrgURLResolver(options: self).imageSource(normalizeOrgLinkTarget(source))
    }

    func imageURLResolver() -> ((String) -> String?)? {
        repositoryResolver(pathSegment: imagePathSegment, resolveRepositoryAssetURL)
    }

    func linkURLResolver() -> ((String) -> String?)? {
        repositoryResolver(pathSegment: linkPathSegment, resolveRepositoryLinkURL)
    }

    private typealias RepositoryURLFunction = (
        String, String, String, String, String, String?, String
    ) -> String?

    /// `resolve` bound to this repository, or nil when the owner or name is unknown.
    private func repositoryResolver(
        pathSegment: String, _ resolve: @escaping RepositoryURLFunction
    ) -> ((String) -> String?)? {
        guard let owner, let repositoryName else { return nil }
        let host = host
        let ref = ref
        let readmePath = readmePath
        return { source in
            resolve(source, host, owner, repositoryName, ref, readmePath, pathSegment)
        }
    }
}

/// Renders org-mode source to sanitized HTML.
public enum OrgRenderer {
    public static func renderToHTML(
        _ source: String,
        options: OrgRenderOptions = .init(),
        highlighter: CodeHighlighter = PlainCodeHighlighter()
    ) -> String {
        OrgHTMLTreeRenderer(options: options, highlighter: highlighter)
            .render(OrgParser.parse(source))
    }
}

// MARK: - Org-mode to HTML

/// Split an org heading's trailing `:tag1:tag2:` off its title. Tags are the final
/// whitespace-separated run of colon-delimited words; a heading without them returns its
/// text unchanged and no tags.
///
/// `^(.*?)\s+(:(?:[A-Za-z0-9_@#%]+:)+)$`: tags hold no whitespace, so they are the last
/// whitespace-separated word, and the lazy title stops where the whitespace before it starts.
func splitHeadingTags(_ heading: String) -> (title: String, tags: [String]) {
    guard let space = heading.lastIndex(where: \.isWhitespace) else { return (heading, []) }
    let tagText = heading[heading.index(after: space)...]
    guard tagText.count >= 3, tagText.first == ":", tagText.last == ":", !tagText.contains("::"),
          tagText.allSatisfy({ $0 == ":" || isASCIIWordCharacter($0) || "@#%".contains($0) }) else {
        return (heading, [])
    }
    var titleEnd = space
    while titleEnd > heading.startIndex, heading[heading.index(before: titleEnd)].isWhitespace {
        titleEnd = heading.index(before: titleEnd)
    }
    let title = heading[..<titleEnd]
    guard !title.contains(where: \.isNewline) else { return (heading, []) }
    let tags = tagText.split(separator: ":").map(String.init)
    return (String(title).trimmingCharacters(in: .whitespaces), tags)
}
