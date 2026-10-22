import OrgSwift
import SwiftUI

/// Turns a run of inline org objects into a styled `AttributedString`.
///
/// The parse and the attribute intents come from ``OrgAttributedStringRenderer``; this adds
/// only presentation. Everything is expressed in semantic `Font.TextStyle`s and semantic
/// colors, so the result scales with Dynamic Type and follows light/dark on its own.
struct OrgInlineStyler {
    var renderer: OrgAttributedStringRenderer

    init(options: OrgRenderOptions) {
        renderer = OrgAttributedStringRenderer(options: options)
    }

    /// - Parameter style: the text style of the block this run sits in, so emphasis inside a
    ///   heading bolds the heading's font rather than the body font.
    /// - Parameters:
    ///   - style: the text style of the block this run sits in, so emphasis inside a heading
    ///     bolds the heading's font rather than the body font.
    ///   - bold: forces every run bold, for headings.
    func attributed(
        _ objects: [OrgObject], _ notes: inout OrgFootnotes,
        style: Font.TextStyle = .body, bold forceBold: Bool = false
    ) -> AttributedString {
        var string = renderer.inline(objects, &notes)
        for range in string.runs.map(\.range) {
            styleRun(&string, range, style: style, forceBold: forceBold)
        }
        return string
    }

    /// How one run's font is built.
    private struct RunStyle {
        var textStyle: Font.TextStyle
        var monospaced = false
        var bold: Bool
        var italic: Bool
    }

    private func styleRun(
        _ string: inout AttributedString, _ range: Range<AttributedString.Index>,
        style: Font.TextStyle, forceBold: Bool
    ) {
        let intents = string[range].inlinePresentationIntent ?? []
        var run = RunStyle(
            textStyle: style,
            bold: forceBold || intents.contains(.stronglyEmphasized),
            italic: intents.contains(.emphasized)
        )
        if intents.contains(.code) {
            run.monospaced = true
            string[range].backgroundColor = .secondary.opacity(0.12)
        }

        Self.applyRole(string[range][OrgRoleAttribute.self], &string, range, &run)

        if string[range][OrgMathAttribute.self] != nil {
            string[range][OrgMathStyleAttribute.self] = run.textStyle
        }

        // Always set the font, never only on modified runs: a run with no emphasis
        // would otherwise inherit the surrounding view's font and a heading, table cell
        // or footnote would render at body size.
        var font = Font.system(run.textStyle, design: run.monospaced ? .monospaced : .default)
        if run.bold { font = font.bold() }
        if run.italic { font = font.italic() }
        string[range].font = font
    }

    private static func applyRole(
        _ role: OrgRole?, _ string: inout AttributedString, _ range: Range<AttributedString.Index>,
        _ run: inout RunStyle
    ) {
        switch role {
        case .underline:
            string[range].underlineStyle = .single
        case .strikeThrough:
            string[range].strikethroughStyle = .single
        case .superscript, .footnoteReference:
            // No portable superscript attribute, so raise it and step the style down.
            run.textStyle = smaller(run.textStyle)
            string[range].baselineOffset = 5
            if role == .footnoteReference { string[range].foregroundColor = .accentColor }
        case .timestamp:
            string[range].foregroundColor = .secondary
        case .image:
            // An inline image inside a paragraph shows its alt text; the block-level
            // `.figure` case is where an image is actually loaded.
            run.italic = true
            string[range].foregroundColor = .secondary
        case nil:
            break
        }
    }

    /// One step down the semantic scale, for superscripts and footnote markers.
    private static func smaller(_ style: Font.TextStyle) -> Font.TextStyle {
        switch style {
        case .largeTitle: .title
        case .title: .title2
        case .title2: .title3
        case .title3: .headline
        case .headline, .body: .footnote
        case .callout: .caption
        case .subheadline: .caption
        case .footnote, .caption, .caption2: .caption2
        @unknown default: .caption
        }
    }
}
