# OrgSwift

A dependency-free Swift library that renders a practical subset of
[org-mode](https://orgmode.org) to sanitized HTML. Pure Foundation — no
SwiftUI, WebKit, UIKit, or third-party packages.

Extracted from the hand-rolled renderer in the Hutch iOS client so it can be
shared across apps.

## Supported syntax

Headings, paragraphs, ordered/unordered lists (with nesting, wrapped lines, and
`[ ]`/`[x]` task checkboxes), tables (with `:---:` alignment), `#+begin_src` /
`example` / `quote` / `center` / `verse` blocks, property drawers,
`#+TITLE`/`#+AUTHOR`/`#+DATE` metadata, `#+CAPTION`/`#+NAME` figures, org links
and linked images (`[[dest][label]]`), horizontal rules, comments, and inline
markup (`*bold*`, `/italic/`, `~code~`, `=verbatim=`, `+strike+`, `_underline_`,
email autolinks).

Output is sanitized: only `http`/`https`/`mailto` link schemes and
`http`/`https` image schemes are allowed; everything else is dropped.

## Usage

```swift
import OrgSwift

let html = OrgRenderer.renderToHTML(orgSource)
```

### Relative links

Pass an `OrgRenderOptions` to rewrite repository-relative links and images to
absolute `blob` URLs. When `owner`/`repositoryName` are nil (the default),
relative links are left as-is, which the scheme allowlist then drops.

```swift
let html = OrgRenderer.renderToHTML(
    orgSource,
    options: OrgRenderOptions(
        host: "git.sr.ht",       // default
        owner: "~deadoptic",
        repositoryName: "Hutch",
        ref: "HEAD",             // default
        readmePath: "README.org" // resolves paths relative to this file
    )
)
```

`./images/badge.svg` then resolves to
`https://git.sr.ht/~deadoptic/Hutch/blob/HEAD/images/badge.svg`.

### Syntax highlighting

Code blocks are highlighted through a protocol so the library carries no
highlighter dependency:

```swift
public protocol CodeHighlighter {
    func highlightedHTML(code: String, language: String?) -> String?
}
```

The default `PlainCodeHighlighter` returns `nil`, so blocks fall back to escaped
`<pre><code>`. Provide your own conformer to plug in a real highlighter:

```swift
let html = OrgRenderer.renderToHTML(orgSource, highlighter: MyHighlighter())
```

A conformer returning `nil` for a given block gets the same escaped fallback.
