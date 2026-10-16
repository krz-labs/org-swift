import OrgSwift
import SwiftUI

/// Draws one TeX expression for ``OrgView``: a `Text` holding it, typically an image set on
/// the baseline, or nil to show the source as written.
public typealias OrgMathRenderer = @MainActor (OrgMath) -> Text?

private struct OrgMathKey: EnvironmentKey {
    static let defaultValue: OrgMathRenderer? = nil
}

extension EnvironmentValues {
    var orgMath: OrgMathRenderer? {
        get { self[OrgMathKey.self] }
        set { self[OrgMathKey.self] = newValue }
    }
}

/// A styled run as `Text`, each math run drawn by `math` where it can be. Two identical
/// expressions side by side share one run, so a run holding its source k times draws k.
@MainActor
func orgText(_ string: AttributedString, math: OrgMathRenderer?) -> Text {
    guard let math, string.runs.contains(where: { $0[OrgMathAttribute.self] != nil }) else {
        return Text(string)
    }
    var result = Text(verbatim: "")
    for run in string.runs {
        let piece = AttributedString(string[run.range])
        guard let expression = run[OrgMathAttribute.self], let drawn = math(expression) else {
            result = Text("\(result)\(Text(piece))")
            continue
        }
        let count = max(1, piece.characters.count / max(1, expression.source.count))
        for _ in 0..<count { result = Text("\(result)\(drawn)") }
    }
    return result
}

/// Display math on its own: centred, scrolling sideways when wider than the column, or the
/// source as a code block where nothing draws it.
struct OrgMathBlockView: View {
    let math: OrgMath
    @Environment(\.orgMath) private var renderer

    var body: some View {
        if let drawn = renderer?(math) {
            ViewThatFits(in: .horizontal) {
                drawn.frame(maxWidth: .infinity)
                ScrollView(.horizontal, showsIndicators: false) { drawn }
            }
            .padding(.vertical, 4)
        } else {
            ScrollView(.horizontal) {
                Text(math.source)
                    .font(.system(.footnote, design: .monospaced))
                    .textSelection(.enabled)
                    .padding(10)
            }
            .background(Color.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
        }
    }
}
