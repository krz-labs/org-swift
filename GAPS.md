# Conformance gaps

OrgSwift is measured against the [org-conformance](../org-conformance) corpus, whose
goldens come from orgo (validated against Emacs `ox-html`). The renderer is run in
orgo-compatible mode — `OrgRenderOptions(metadataHeader: false, headingLevelOffset: 1)` —
so that only real rendering differences remain.

Of the 12 corpus cases, **3 match orgo exactly (`table`, `timestamps`, `footnote`)** and 9
diverge. Each divergence below is a missing capability, recorded in the `expectations` map
in `Tests/OrgSwiftTests/ConformanceTests.swift`. When one is closed, its case flips to
matching and the test fails until it is moved to `.matches` — that is how this list stays
honest.

This is the backlog the shared package exists to work through. Roughly in value order:

| Case | Missing capability |
|---|---|
| `headings` | Heading `:tags:` are not stripped/rendered; property drawers render as a visible `<dl>`. |
| `minimal` | Property drawers (`:PROPERTIES:` … `:END:`) render as a visible `<dl>` instead of being dropped. |
| `images` | `[[file:…]]` image links are not recognized; `#+CAPTION:` figures are not built. |
| `core` | Bare URLs in running text are not autolinked. |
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
