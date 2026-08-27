import Foundation
import Testing
@testable import OrgSwift

private func render(_ source: String, options: OrgRenderOptions = .init()) -> String {
    OrgRenderer.renderToHTML(source, options: options)
}

struct OrgRendererTests {

    @Test
    func orgDeepHeading() {
        let html = render("**** Level 4 Heading")

        #expect(html.contains("<h4>"))
    }

    @Test
    func orgCommentLinesIgnored() {
        let html = render("# This is a comment\nNormal text")

        #expect(!html.contains("This is a comment"))
        #expect(html.contains("Normal text"))
    }

    @Test
    func orgStrikethrough() {
        let html = render("+deleted text+")

        #expect(html.contains("<del>"))
    }

    @Test
    func orgExampleBlock() {
        let html = render("#+begin_example\nhello world\n#+end_example")

        #expect(html.contains("<pre><code>"))
        #expect(html.contains("hello world"))
    }

    @Test
    func orgTitleKeyword() {
        let html = render("#+TITLE: My Document\nBody text")

        #expect(html.contains("org-title"))
        #expect(html.contains("My Document"))
    }

    @Test
    func orgItalicDoesNotMatchURLPaths() {
        let html = render("[[https://example.com/path/to/file]]")

        #expect(!html.contains("<em>"))
    }

    @Test
    func orgWrappedBulletNormalizesLines() {
        let html = render("- First line\n  continues here")

        #expect(html.contains("<li>First line continues here</li>"))
    }

    @Test
    func orgHeaderKeywordsIgnored() {
        let html = render("""
        #+OPTIONS: toc:nil
        #+PROPERTY: header-args :results output
        Body text
        """)

        #expect(!html.contains("#+OPTIONS"))
        #expect(!html.contains("#+PROPERTY"))
        #expect(html.contains("<p>Body text</p>"))
    }

    @Test
    func orgVerseBlock() {
        let html = render("""
        #+begin_verse
        There is a line.
          And an indented line.
        #+end_verse
        """)

        #expect(html.contains(#"<blockquote class="org-verse">"#))
        #expect(html.contains("There is a line."))
        #expect(html.contains("And an indented line."))
        #expect(!html.contains("#+begin_verse"))
    }

    @Test
    func orgNamedBlockRendersCaption() {
        let html = render("""
        #+CAPTION: Build output
        #+NAME: build-log
        #+begin_example
        hello world
        #+end_example
        """)

        #expect(html.contains(#"<figure class="org-block" id="build-log">"#))
        #expect(html.contains("<figcaption>Build output</figcaption>"))
        #expect(!html.contains("#+CAPTION"))
        #expect(!html.contains("#+NAME"))
    }

    @Test
    func orgLinkedImageRenders() {
        let html = render("[[https://example.com][[https://img.cleberg.net/apps/hutch/screenshots/ipad/01_patch.jpg]]]")

        #expect(html.contains(#"<a href="https://example.com">"#))
        #expect(html.contains(#"<img src="https://img.cleberg.net/apps/hutch/screenshots/ipad/01_patch.jpg" alt="">"#))
    }

    @Test
    func orgLinkedRelativeImageRenders() {
        // In hutch this passed an explicit imageURLResolver closure; here the same
        // resolution is expressed through OrgRenderOptions (owner/repositoryName/host).
        let html = render(
            "[[https://example.com/docs][[./images/badge.svg]]]",
            options: OrgRenderOptions(owner: "~ccleberg", repositoryName: "Hutch")
        )

        #expect(html.contains(#"<a href="https://example.com/docs">"#))
        #expect(html.contains(#"<img src="https://git.sr.ht/~ccleberg/Hutch/blob/HEAD/images/badge.svg" alt="">"#))
    }

    @Test
    func orgNestedBulletListRendersNestedMarkup() {
        let html = render("""
        * Lists
        ** Unordered
        - First bullet
        - Second bullet
        - Third bullet with /italic/ and *bold*
        - Bullet with wrapped
          continuation line
        - Bullet with nested list
          - Nested child one
          - Nested child two
        - Bullet with inline code ~let x = 1~
        """)

        #expect(html.contains("<ul>"))
        #expect(html.contains("<li>Bullet with nested list\n<ul>"))
        #expect(html.contains("<li>Nested child one</li>"))
        #expect(html.contains("<li>Nested child two</li>"))
        #expect(html.contains("<li>Bullet with wrapped continuation line</li>"))
    }

    @Test
    func orgTableAlignmentRendersStyles() {
        let html = render("""
        | Left | Center | Right |
        |:-----+:-----:+------:|
        | a    | b      | c     |
        | 1    | 2      | 3     |
        """)

        #expect(html.contains("text-align: left;"))
        #expect(html.contains("text-align: center;"))
        #expect(html.contains("text-align: right;"))
    }

    @Test
    func metadataHeaderShownByDefault() {
        let html = render("#+TITLE: My Doc\n\nBody.")
        #expect(html.contains("<h1 class=\"org-title\">My Doc</h1>"))
    }

    @Test
    func metadataHeaderSuppressed() {
        let html = render("#+TITLE: My Doc\n\nBody.", options: OrgRenderOptions(metadataHeader: false))
        #expect(!html.contains("org-title"))
        #expect(!html.contains("My Doc"))
        #expect(html.contains("<p>Body.</p>"))
    }

    @Test
    func headingLevelOffsetShiftsAndClamps() {
        let base = render("* Top\n\n** Sub")
        #expect(base.contains("<h1>Top</h1>"))
        #expect(base.contains("<h2>Sub</h2>"))

        let shifted = render("* Top\n\n** Sub", options: OrgRenderOptions(headingLevelOffset: 1))
        #expect(shifted.contains("<h2>Top</h2>"))
        #expect(shifted.contains("<h3>Sub</h3>"))

        // A six-star heading with a +1 offset clamps to h6, never h7.
        let deep = render("****** Deep", options: OrgRenderOptions(headingLevelOffset: 1))
        #expect(deep.contains("<h6>Deep</h6>"))
        #expect(!deep.contains("<h7"))
    }
}
