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
public struct OrgRenderOptions {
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

    func imageURLResolver() -> ((String) -> String?)? {
        guard let owner, let repositoryName else { return nil }
        let host = host
        let ref = ref
        let readmePath = readmePath
        let segment = imagePathSegment
        return { source in
            resolveRepositoryAssetURL(
                source,
                host: host,
                owner: owner,
                repositoryName: repositoryName,
                ref: ref,
                readmePath: readmePath,
                pathSegment: segment
            )
        }
    }

    func linkURLResolver() -> ((String) -> String?)? {
        guard let owner, let repositoryName else { return nil }
        let host = host
        let ref = ref
        let readmePath = readmePath
        let segment = linkPathSegment
        return { source in
            resolveRepositoryLinkURL(
                source,
                host: host,
                owner: owner,
                repositoryName: repositoryName,
                ref: ref,
                readmePath: readmePath,
                pathSegment: segment
            )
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
        orgToHTML(
            source,
            highlighter: highlighter,
            imageURLResolver: options.imageURLResolver(),
            linkURLResolver: options.linkURLResolver(),
            metadataHeader: options.metadataHeader,
            headingLevelOffset: options.headingLevelOffset
        )
    }
}

// MARK: - Org-mode to HTML

/// Split an org heading's trailing `:tag1:tag2:` off its title. Tags are the final
/// whitespace-separated run of colon-delimited words; a heading without them returns its
/// text unchanged and no tags.
func splitHeadingTags(_ heading: String) -> (title: String, tags: [String]) {
    guard let match = heading.firstMatch(of: /^(.*?)\s+(:(?:[A-Za-z0-9_@#%]+:)+)$/) else {
        return (heading, [])
    }
    let tags = String(match.2).split(separator: ":").map(String.init).filter { !$0.isEmpty }
    return (String(match.1).trimmingCharacters(in: .whitespaces), tags)
}

func orgToHTML(
    _ text: String,
    highlighter: CodeHighlighter,
    imageURLResolver: ((String) -> String?)? = nil,
    linkURLResolver: ((String) -> String?)? = nil,
    metadataHeader: Bool = true,
    headingLevelOffset: Int = 0
) -> String {
    let normalizedText = text
        .replacingOccurrences(of: "\r\n", with: "\n")
        .replacingOccurrences(of: "\r", with: "\n")
    let rawLines = normalizedText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
    var title: String?
    var author: String?
    var date: String?
    let lines = rawLines.filter { line in
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard let directive = orgKeywordDirective(in: trimmed) else {
            return true
        }
        switch directive.keyword {
        case "title":
            title = directive.value
            return false
        case "author":
            author = directive.value
            return false
        case "date":
            date = directive.value
            return false
        default:
            return true
        }
    }
    var html = ""
    var listType: OrgListType?
    var inQuoteBlock = false
    var inPropertyDrawer = false
    var srcLanguage: String?
    var srcLines: [String] = []
    var inExampleBlock = false
    var inCenterBlock = false
    var inVerseBlock = false
    var inExportBlock = false
    var exportIsHTML = false
    var exportLines: [String] = []
    var inSpecialBlock = false
    var specialBlockName = ""
    var listBuffer: [String] = []
    var pendingListBlanks: [String] = []
    var paragraph: [String] = []
    var tableRows: [[String]] = []
    var propertyRows: [(String, String)] = []
    var verseLines: [String] = []
    var pendingBlockName: String?
    var pendingBlockCaption: String?
    var pendingAttrHtml: String?
    var activeBlockCaption: String?
    var isWrappingBlockFigure = false
    var figureNumber = 0
    let footnotes = FootnoteCollector()

    func beginPendingBlockWrapperIfNeeded() {
        guard pendingBlockName != nil || pendingBlockCaption != nil else { return }
        let idAttribute = pendingBlockName.map { #" id="\#(escapeHTMLAttribute($0))""# } ?? ""
        html += #"<figure class="org-block"\#(idAttribute)>"# + "\n"
        activeBlockCaption = pendingBlockCaption
        isWrappingBlockFigure = true
        pendingBlockName = nil
        pendingBlockCaption = nil
    }

    func closePendingBlockWrapper() {
        guard isWrappingBlockFigure else { return }
        if let activeBlockCaption {
            html += "<figcaption>" + processOrgInline(activeBlockCaption, imageURLResolver: imageURLResolver, linkURLResolver: linkURLResolver) + "</figcaption>\n"
        }
        html += "</figure>\n"
        activeBlockCaption = nil
        isWrappingBlockFigure = false
    }

    func flushParagraph() {
        if !paragraph.isEmpty {
            let normalizedParagraph = paragraph
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .joined(separator: " ")
            html += "<p>" + processOrgInline(normalizedParagraph, imageURLResolver: imageURLResolver, linkURLResolver: linkURLResolver, footnotes: footnotes) + "</p>\n"
            paragraph = []
        }
    }

    func closeList() {
        if !listBuffer.isEmpty {
            html += renderOrgList(listBuffer) {
                processOrgInline($0, imageURLResolver: imageURLResolver, linkURLResolver: linkURLResolver)
            }
        }
        listBuffer = []
        pendingListBlanks = []
        listType = nil
    }

    func flushTable() {
        guard !tableRows.isEmpty else { return }
        beginPendingBlockWrapperIfNeeded()
        html += renderHTMLTable(
            rows: tableRows,
            inlineRenderer: { processOrgInline($0, imageURLResolver: imageURLResolver, linkURLResolver: linkURLResolver) }
        )
        closePendingBlockWrapper()
        tableRows = []
    }

    func flushPropertyDrawer() {
        // Property drawers are heading metadata, not body content. org's HTML exporter
        // drops them (CUSTOM_ID becomes the heading's anchor); we drop them too rather
        // than render a stray <dl>. The lines were still consumed above, so they never
        // fall through to become a paragraph.
        propertyRows = []
    }

    func closeQuoteBlock() {
        if inQuoteBlock {
            flushParagraph()
            html += "</blockquote>\n"
            inQuoteBlock = false
        }
    }

    func closeSourceBlock() {
        if let language = srcLanguage {
            let code = srcLines.joined(separator: "\n")
            if !code.isEmpty {
                let highlighted = highlighter.highlightedHTML(code: code, language: language.isEmpty ? nil : language)
                html += (highlighted ?? escapeHTML(code)) + "\n"
            }
            html += "</code></pre>\n"
            srcLanguage = nil
            srcLines = []
            closePendingBlockWrapper()
        }
    }

    func closeExampleBlock() {
        if inExampleBlock {
            html += "</pre>\n"
            inExampleBlock = false
            closePendingBlockWrapper()
        }
    }

    func closeCenterBlock() {
        if inCenterBlock {
            flushParagraph()
            html += "</div>\n"
            inCenterBlock = false
            closePendingBlockWrapper()
        }
    }

    func closeVerseBlock() {
        if inVerseBlock {
            let content = verseLines
                .map { processOrgInline($0, imageURLResolver: imageURLResolver, linkURLResolver: linkURLResolver) }
                .joined(separator: "<br>\n")
            html += #"<p class="verse">"# + "\n"
            html += content + "\n"
            html += "</p>\n"
            verseLines = []
            inVerseBlock = false
            closePendingBlockWrapper()
        }
    }

    func flushBlockState() {
        flushParagraph()
        closeList()
        flushTable()
        flushPropertyDrawer()
    }

    if metadataHeader, title != nil || author != nil || date != nil {
        html += "<div class=\"org-metadata\">\n"
        if let title {
            html += "<h1 class=\"org-title\">" + escapeHTML(title) + "</h1>\n"
        }
        if let author {
            html += "<p class=\"org-author\">" + escapeHTML(author) + "</p>\n"
        }
        if let date {
            html += "<p class=\"org-date\">" + escapeHTML(date) + "</p>\n"
        }
        html += "</div>\n"
    }

    for line in lines {
        let trimmed = line.trimmingCharacters(in: .whitespaces)

        if srcLanguage != nil {
            if trimmed.lowercased() == "#+end_src" {
                closeSourceBlock()
            } else {
                srcLines.append(line)
            }
            continue
        }

        if inExampleBlock {
            if trimmed.lowercased() == "#+end_example" {
                closeExampleBlock()
            } else {
                html += escapeHTML(line) + "\n"
            }
            continue
        }

        if inVerseBlock {
            if trimmed.lowercased() == "#+end_verse" {
                closeVerseBlock()
            } else {
                verseLines.append(line)
            }
            continue
        }

        if inExportBlock {
            if trimmed.lowercased() == "#+end_export" {
                if exportIsHTML {
                    html += exportLines.joined(separator: "\n") + "\n"
                }
                inExportBlock = false
                exportLines = []
            } else if exportIsHTML {
                // The `html` backend passes through verbatim; any other backend is dropped.
                exportLines.append(line)
            }
            continue
        }

        if inSpecialBlock {
            if trimmed.lowercased() == "#+end_\(specialBlockName)" {
                flushParagraph()
                html += "</div>\n"
                inSpecialBlock = false
                specialBlockName = ""
            } else if trimmed.isEmpty {
                flushParagraph()
            } else {
                paragraph.append(line)
            }
            continue
        }

        if inQuoteBlock, trimmed.lowercased() == "#+end_quote" {
            closeQuoteBlock()
            continue
        }

        if inCenterBlock {
            if trimmed.lowercased() == "#+end_center" {
                closeCenterBlock()
            } else if trimmed.isEmpty {
                flushParagraph()
            } else {
                paragraph.append(line)
            }
            continue
        }

        if trimmed == "#" || trimmed.hasPrefix("# ") {
            continue
        }

        if let directive = orgKeywordDirective(in: trimmed) {
            switch directive.keyword {
            case "caption":
                pendingBlockCaption = directive.value
                continue
            case "name":
                pendingBlockName = directive.value
                continue
            case "attr_html":
                pendingAttrHtml = directive.value
                continue
            default:
                // Any other `#+keyword:` line (OPTIONS, PROPERTY, FILETAGS, TBLFM, RESULTS,
                // …) is document metadata, not body content — org's exporter consumes it.
                // `#+begin_…`/`#+end_…` have no colon, so they are not matched here.
                continue
            }
        }

        // A standalone image link on its own line. An affiliated #+CAPTION or #+ATTR_HTML
        // promotes it to a <figure>; otherwise it is a plain <p><img>. A link *with* a
        // description ([[file:x][label]]) is an ordinary link and falls through to the
        // paragraph path instead.
        if let imagePath = standaloneOrgImage(in: trimmed) {
            closeQuoteBlock()
            flushBlockState()
            let img = makeFigureImageHTML(
                path: imagePath,
                caption: pendingBlockCaption,
                attrHtml: pendingAttrHtml,
                imageURLResolver: imageURLResolver
            )
            if pendingBlockCaption != nil || pendingAttrHtml != nil {
                html += "<figure>" + img
                if let caption = pendingBlockCaption {
                    figureNumber += 1
                    html += #"<figcaption><span class="figure-number">Figure \#(figureNumber): </span>"#
                        + processOrgInline(caption, imageURLResolver: imageURLResolver, linkURLResolver: linkURLResolver)
                        + "</figcaption>"
                }
                html += "</figure>\n"
            } else {
                html += "<p>" + img + "</p>\n"
            }
            pendingBlockCaption = nil
            pendingBlockName = nil
            pendingAttrHtml = nil
            continue
        }

        if trimmed.lowercased().hasPrefix("#+begin_src") {
            // No closeQuoteBlock(): a source block can sit inside a quote, and org keeps it
            // there. flushBlockState() still ends any open paragraph, list, or table.
            flushBlockState()
            beginPendingBlockWrapperIfNeeded()
            let language = trimmed
                .split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
                .dropFirst()
                .first
                .map(String.init)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let classAttribute = language.map { " class=\"language-\(escapeHTMLAttribute($0))\"" } ?? ""
            html += "<pre><code\(classAttribute)>"
            srcLanguage = language ?? ""
            srcLines = []
            continue
        }

        if trimmed.lowercased() == "#+begin_example" {
            closeQuoteBlock()
            flushBlockState()
            beginPendingBlockWrapperIfNeeded()
            html += "<pre>"
            inExampleBlock = true
            continue
        }

        if trimmed.lowercased() == "#+begin_quote" {
            flushBlockState()
            beginPendingBlockWrapperIfNeeded()
            html += "<blockquote>\n"
            inQuoteBlock = true
            continue
        }

        if trimmed.lowercased() == "#+begin_center" {
            closeQuoteBlock()
            flushBlockState()
            beginPendingBlockWrapperIfNeeded()
            html += "<div style=\"text-align:center\">\n"
            inCenterBlock = true
            continue
        }

        if trimmed.lowercased() == "#+begin_verse" {
            closeQuoteBlock()
            flushBlockState()
            beginPendingBlockWrapperIfNeeded()
            verseLines = []
            inVerseBlock = true
            continue
        }

        if trimmed.lowercased().hasPrefix("#+begin_export") {
            closeQuoteBlock()
            flushBlockState()
            let backend = trimmed
                .split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
                .dropFirst().first.map(String.init)?
                .trimmingCharacters(in: .whitespaces).lowercased()
            inExportBlock = true
            exportIsHTML = backend == "html"
            exportLines = []
            continue
        }

        // Any other `#+begin_<name>` is a special block: org renders it as a `<div>` carrying
        // the name as a class, with the contents parsed as ordinary org. Must stay last so
        // the specific block types above win.
        if trimmed.lowercased().hasPrefix("#+begin_") {
            closeQuoteBlock()
            flushBlockState()
            let name = String(trimmed.lowercased().dropFirst("#+begin_".count))
                .split(separator: " ").first.map(String.init) ?? ""
            if !name.isEmpty {
                html += #"<div class="\#(escapeHTMLAttribute(name))">"# + "\n"
                inSpecialBlock = true
                specialBlockName = name
                continue
            }
        }

        if trimmed == ":PROPERTIES:" {
            closeQuoteBlock()
            flushBlockState()
            inPropertyDrawer = true
            continue
        }

        if trimmed == ":END:", inPropertyDrawer {
            flushPropertyDrawer()
            inPropertyDrawer = false
            continue
        }

        if inPropertyDrawer,
           trimmed.hasPrefix(":"),
           let secondColonIndex = trimmed.dropFirst().firstIndex(of: ":") {
            let keyStart = trimmed.index(after: trimmed.startIndex)
            let key = String(trimmed[keyStart..<secondColonIndex]).trimmingCharacters(in: .whitespaces)
            let valueStart = trimmed.index(after: secondColonIndex)
            let value = String(trimmed[valueStart...]).trimmingCharacters(in: .whitespaces)
            if !key.isEmpty {
                propertyRows.append((key, value))
                continue
            }
        }

        if isTableLine(trimmed) {
            closeQuoteBlock()
            flushParagraph()
            closeList()
            tableRows.append(parseTableRow(trimmed))
            continue
        } else {
            flushTable()
        }

        if isOrgHorizontalRule(trimmed) {
            closeQuoteBlock()
            flushBlockState()
            html += "<hr>\n"
            continue
        }

        // Reference-style footnote definition: [fn:label] text. Collected out of the body
        // flow and emitted in the footnotes section at the end.
        if let definition = orgFootnoteDefinition(in: trimmed) {
            closeQuoteBlock()
            flushBlockState()
            footnotes.define(label: definition.label, text: definition.text)
            continue
        }

        // Org headings: * heading, ** heading, *** heading
        if let match = trimmed.firstMatch(of: /^(\*{1,6})\s+(.+)$/) {
            closeQuoteBlock()
            flushBlockState()
            let level = min(6, max(1, match.1.count + headingLevelOffset))
            let (titleText, tags) = splitHeadingTags(String(match.2))
            var content = processOrgInline(titleText, imageURLResolver: imageURLResolver, linkURLResolver: linkURLResolver, footnotes: footnotes)
            if !tags.isEmpty {
                content += " " + tags.map { #"<span class="tag">\#(escapeHTML($0))</span>"# }.joined(separator: " ")
            }
            html += "<h\(level)>" + content + "</h\(level)>\n"
            continue
        }

        // Inside a list, hold blank lines instead of ending it: an item can have several
        // paragraphs, separated by blanks, before the next item or the list's end.
        if listType != nil, trimmed.isEmpty {
            pendingListBlanks.append(line)
            continue
        }

        // A list item marker at column 0 starts or continues a list. A different marker
        // type (ordered vs unordered) at the top level begins a separate list.
        if !isIndentedContinuationLine(line), isListMarkerLine(trimmed) {
            let newType: OrgListType = orderedListItem(in: trimmed) != nil ? .ordered : .unordered
            if listType == nil {
                flushParagraph()
                flushPropertyDrawer()
            } else if listType != newType {
                closeList()
                flushParagraph()
                flushPropertyDrawer()
            }
            listType = newType
            listBuffer.append(contentsOf: pendingListBlanks)
            pendingListBlanks = []
            listBuffer.append(line)
            continue
        }

        // A line indented under an open list is a continuation or a nested item.
        if listType != nil, isIndentedContinuationLine(line) {
            listBuffer.append(contentsOf: pendingListBlanks)
            pendingListBlanks = []
            listBuffer.append(line)
            continue
        }

        // Any other line ends an open list, then is processed normally below.
        if listType != nil {
            closeList()
        }

        // Blank line
        if trimmed.isEmpty {
            if inQuoteBlock {
                flushParagraph()
            } else {
                flushBlockState()
            }
            continue
        }

        // Regular text
        if pendingBlockName != nil || pendingBlockCaption != nil || pendingAttrHtml != nil {
            pendingBlockName = nil
            pendingBlockCaption = nil
            pendingAttrHtml = nil
        }
        paragraph.append(line)
    }

    closeSourceBlock()
    closeExampleBlock()
    closeCenterBlock()
    closeVerseBlock()
    closeQuoteBlock()
    flushBlockState()

    html += footnotes.renderSection { text in
        processOrgInline(text, imageURLResolver: imageURLResolver, linkURLResolver: linkURLResolver)
    }

    return html
}
