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

**8 / 12** — `blocks`, `elements`, `headings`, `images`, `lists`, `minimal`, `table`, `tblfm`.

Reported, not gated: `ASTConformanceReportTests` prints the score and does not fail the suite,
because the prototype is being measured rather than defended. Run with `ORG_DUMP=1` to print
the first divergence per case.

Remaining gaps, all small parser work rather than anything architectural:

| Case | First divergence |
|---|---|
| `core` | consecutive ordered lists group into one `<ol>` |
| `footnote` | inline footnotes (`[fn:x:text]`) lose their text — the definition needs to come from the reference |
| `timestamps` | multi-day ranges (`<a>--<b>`) render as two stamps without the en-dash join |
| `outofscope` | deliberately unsupported constructs; the shipped renderer diverges here too |

Two gaps were closed while writing this, each ~10 lines, which is the useful signal about
where the effort sits: property drawers (`:PROPERTIES:` … `:END:`) are dropped as heading
metadata, and a bare image renders as `<p><img></p>` while a caption or `#+ATTR_HTML`
promotes it to `<figure>`.

## What a migration would look like

1. Close the four gaps above until the tree renderer also scores 11/12.
2. Point `OrgRenderer.renderToHTML` at `parse` + `OrgHTMLTreeRenderer` internally, keeping the
   public API identical. The corpus test is the proof it is safe; consumers do not change.
3. Delete the single-pass renderer.
4. Add `OrgSwiftUI` as a **separate product** depending on the core, so the parser and HTML
   renderer stay Foundation-only and consumers who want HTML never import SwiftUI.

Step 4 is where tables get built: `Grid`/`GridRow` with `.gridColumnAlignment()`, wrapped in a
horizontal `ScrollView` for phone-width overflow — the approach MarkdownUI uses, and the
`OrgTable` node already carries the rows, the rule position, and per-column alignments it
needs.
