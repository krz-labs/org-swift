# AST split — prototype

A working prototype of `source → OrgDocument → {renderers}`, on the `ast-prototype` branch.
Nothing shipped changes: `OrgRenderer` (the single-pass source→HTML renderer hutch and
gitbay-ios use) is untouched, and its 11/12 corpus conformance is unaffected. This is a
parallel pipeline built to answer one question — *is a second output format a walk over a
tree, or a second parser?*

## What's here

```
Sources/OrgSwift/AST/
  OrgDocument.swift              the element tree
  OrgParser.swift                source  → OrgDocument   (blocks)
  OrgInlineParser.swift          text    → [OrgObject]   (inlines)
  OrgHTMLTreeRenderer.swift      OrgDocument → HTML
  OrgAttributedStringRenderer.swift  [OrgObject] → AttributedString
```

The types deliberately mirror orgo's `model.rs` — `OrgElement`/`OrgObject` against orgo's
`Element`/`Object`, `OrgTableRow.{cells,rule}` against `TableRow::{Cells,Rule}`, the same
`ListKind`/`Checkbox` vocabulary. That is what makes future *tree-level* conformance possible:
today the corpus compares rendered HTML reduced to a skeleton, which is a string-level proxy
for "do these two agree on structure". With matching trees, that question can be asked
directly.

## The result

Two renderers, one parse. `OrgAttributedStringRenderer` is **Foundation-only** — no SwiftUI —
so it works server-side, in a CLI, anywhere, and a SwiftUI block renderer would sit on top of
it for the inline runs inside each block.

```swift
let document = OrgParser.parse(source)
let html = OrgHTMLTreeRenderer().render(document)          // markup
let text = OrgAttributedStringRenderer().inline(objects)   // native, real attributes
```

The AttributedString path carries `inlinePresentationIntent` (`.stronglyEmphasized`,
`.emphasized`, `.code`) and real `link` attributes — no markup in the string. Constructs
`AttributedString` has no portable attribute for (superscript, timestamps, footnote refs,
images, underline, strikethrough — the last two live only in the UIKit/AppKit scopes) travel
as an `OrgRole` custom attribute the UI layer reads to decide presentation, so the renderer
never needs to know about fonts or colors.

## Conformance scorecard

The tree-based HTML renderer, measured against the same `org-conformance` corpus and the same
skeleton reduction the shipped renderer is held to:

**11 / 12 — parity with the shipped renderer.** Everything matches except `outofscope`, which
is `scope: out` in the corpus (deliberately unsupported constructs, where orgo itself may
differ); the shipped renderer diverges there too.

Because it is at parity, `ASTConformanceTests` now **asserts** rather than reports: a
regression fails, and `outofscope` starting to match fails as well, forcing the record to be
updated. Run with `ORG_DUMP=1` to print the first divergence per case.

Getting from the first draft (8/12) to parity took three fixes, all small parser work rather
than anything architectural — which is the useful signal about where the remaining effort
sits:

| Case | Was | Fix |
|---|---|---|
| `core` | an ordered list and the bullet list after it merged into one list | stop a list at a top-level marker of the other kind |
| `footnote` | inline footnotes (`[fn:x:text]`) dropped their text | carry it on the reference; the notes section renders inline definitions without the `<p>` a reference-style definition gets |
| `timestamps` | ranges rendered one `<time>`, losing the end | model an end (`endTime` same-day, `endDate` multi-day) and emit two `<time>` joined by an en-dash, as org exports it |

Two more were closed earlier, each ~10 lines: property drawers (`:PROPERTIES:` … `:END:`) are
dropped as heading metadata, and a bare image renders as `<p><img></p>` while a caption or
`#+ATTR_HTML` promotes it to `<figure>`.

Two model refinements came out of this, both making the tree more faithful to org rather than
to a particular output:

- `OrgObject.footnoteRef` carries `inline: [OrgObject]?` instead of a placeholder `number`.
  Numbering is document-wide, so it belongs to the renderer, not the parse.
- `OrgTimestamp` carries `endTime` and `endDate`, so a range is *one* timestamp with an end —
  matching how orgo models it — rather than two stamps with punctuation between them.

## What a migration would look like

The conformance gap is closed, so the remaining steps are integration rather than parsing:

1. ~~Close the gaps until the tree renderer also scores 11/12.~~ **Done.**
2. Reconcile the render-time options the shipped renderer carries and this one does not yet:
   `metadataHeader`, the repository-relative link/image resolution (`host`, `owner`,
   `imagePathSegment`/`linkPathSegment`), and URL sanitising. The tree keeps link targets
   typed (`.external` / `.file` / `.id`), so resolution becomes a renderer concern applied to
   `.file` targets rather than a closure threaded through the parse — a simplification, but
   it is the real work left before a swap.
3. Point `OrgRenderer.renderToHTML` at `parse` + `OrgHTMLTreeRenderer` internally, keeping the
   public API identical. The corpus test is the proof it is safe; consumers do not change.
4. Delete the single-pass renderer.
5. Add `OrgSwiftUI` as a **separate product** depending on the core, so the parser and HTML
   renderer stay Foundation-only and consumers who want HTML never import SwiftUI.

Step 5 is where tables get built: `Grid`/`GridRow` with `.gridColumnAlignment()`, wrapped in a
horizontal `ScrollView` for phone-width overflow — the approach MarkdownUI uses, and the
`OrgTable` node already carries the rows, the rule position, and per-column alignments it
needs.
