# Conformance gaps

OrgSwift is measured against the [org-conformance](../org-conformance) corpus, whose
goldens come from orgo (validated against Emacs `ox-html`). The renderer is run in
orgo-compatible mode — `OrgRenderOptions(metadataHeader: false, headingLevelOffset: 1)` —
so that only real rendering differences remain.

Of the 12 corpus cases, **7 match orgo exactly (`table`, `timestamps`, `footnote`,
`minimal`, `headings`, `core`, `images`)** and 5 diverge. Each divergence below is a missing
capability, recorded in the `expectations` map in
`Tests/OrgSwiftTests/ConformanceTests.swift`. When one is closed, its case flips to matching
and the test fails until it is moved to `.matches` — that is how this list stays honest.

This is the backlog the shared package exists to work through. Roughly in value order:

| Case | Missing capability |
|---|---|
| `elements` | Unknown `#+KEYWORD:` lines (e.g. `#+FILETAGS:`) leak into the body as paragraph text. |
| `lists` | List nesting deeper than one level is flattened. |
| `tblfm` | `^` superscript is not rendered (e.g. `N^2` in a table cell). |
| `blocks` | Example blocks wrap in `<pre><code>`; orgo uses a bare `<pre>`. |
| `outofscope` | Deliberately unsupported constructs. `scope: out` in the corpus — orgo may also differ, so treat this as documentation, not a target. |

Two behaviors were made configurable during extraction rather than left hardcoded, because
they are presentation policy, not parser capability:

- **`metadataHeader`** — whether `#+TITLE`/`#+AUTHOR`/`#+DATE` render as a leading
  `<div class="org-metadata">`. Apps that want a visible README title keep the default
  (`true`); orgo carries the title in the page template, so conformance runs with `false`.
- **`headingLevelOffset`** — added to a heading's star count. Default `0` renders `*` as
  `<h1>`; orgo uses `1` (`*` → `<h2>`, leaving `<h1>` for the title).

## Closed

- **`timestamps`** — active/inactive timestamps, times, same-day and multi-day ranges now
  render as `<time class="timestamp" datetime>` elements matching orgo; day names and
  repeater/warning cookies are dropped, non-timestamps (`3 < 4`, `[not a stamp]`) stay
  literal.
- **`footnote`** — references (`[fn:1]`), inline footnotes (`[fn:label:text]`), and
  reference-style definitions now render as `<sup>` anchors plus a `<section
  class="footnotes">` at the end, numbered in first-reference order. Footnote references
  are collected from paragraphs and headings; a reference inside a list item or table cell
  is not yet collected (it degrades to literal text).
- **`minimal` / `headings`** — property drawers (`:PROPERTIES:` … `:END:`) are dropped
  rather than rendered as a `<dl>`, and heading trailing `:tag1:tag2:` are split off the
  title and rendered as `<span class="tag">`. TODO/DONE keywords and priority cookies are
  still emitted as plain title text (orgo wraps them in styled spans); that is a separate,
  cosmetic difference the skeleton does not distinguish.
- **`core`** — bare `http(s)://` URLs in running text are autolinked (trailing sentence
  punctuation left outside the link), and task checkboxes render as `<code>[ ]</code>` /
  `<code>[X]</code>` / `<code>[-]</code>` the way org's HTML exporter emits them, rather
  than as `<input type="checkbox">`.
- **`images`** — `[[file:…]]` links have the `file:` prefix stripped and relative image
  `src`/link `href` are allowed (a scheme-less path cannot carry a `javascript:` payload).
  A standalone image line becomes `<p><img></p>`; an affiliated `#+CAPTION`/`#+ATTR_HTML`
  promotes it to a `<figure>`, with a numbered `<figcaption>` when a caption is present.
  `#+ATTR_HTML` `:key value` pairs (quoted values honored) become `<img>` attributes, and
  a described image link (`[[file:x.png][text]]`) renders as a link, not an inline image.
