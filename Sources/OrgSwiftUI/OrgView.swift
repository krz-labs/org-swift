import OrgSwift
import SwiftUI

/// Renders org-mode as native SwiftUI.
///
/// ```swift
/// OrgView(source, options: OrgRenderOptions(host: "gitbay.org", owner: "krz",
///                                           repositoryName: "org-swift"))
/// ```
///
/// The parse, footnote numbering, URL resolution and syntax highlighting run once off
/// `body`, in a task keyed to the source, so scrolling and Dynamic Type changes do not
/// re-derive them. Text is selectable, links open through the environment's `openURL`, and
/// everything scales with Dynamic Type.
public struct OrgView: View {
    private let source: String
    private let options: OrgRenderOptions
    private let styler: OrgCodeStyler

    @State private var layout = OrgLayout()

    public init(
        _ source: String,
        options: OrgRenderOptions = .init(),
        styler: OrgCodeStyler = PlainOrgCodeStyler()
    ) {
        self.source = source
        self.options = options
        self.styler = styler
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            OrgBlockListView(blocks: layout.blocks)
            if !layout.footnotes.isEmpty {
                OrgFootnotesView(footnotes: layout.footnotes)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
        .task(id: source) {
            layout = OrgLayoutBuilder(options: options, styler: styler)
                .layout(OrgParser.parse(source))
        }
    }
}

/// The notes section org's exporter puts at the end of a document.
struct OrgFootnotesView: View {
    let footnotes: [OrgFootnote]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Divider()
            ForEach(footnotes) { note in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text("\(note.number).")
                        .font(.footnote)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                    Text(note.text)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(.top, 8)
        .accessibilityLabel("Footnotes")
    }
}
