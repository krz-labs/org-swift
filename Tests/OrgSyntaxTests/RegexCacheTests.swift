import Foundation
import Testing
@testable import OrgSyntax

struct RegexCacheTests {
    @Test func invalidPatternMatchesNothing() {
        #expect(RegexCache.range(of: "(", in: "a (b") == nil)
        #expect(RegexCache.range(of: "[", in: "a [b" as NSString).location == NSNotFound)
    }

    @Test func validPatternMatches() {
        let text = "x Foo"
        #expect(RegexCache.range(of: "foo", in: text, options: [.caseInsensitive]).map { String(text[$0]) } == "Foo")
        #expect(RegexCache.range(of: "o+", in: text as NSString) == NSRange(location: 3, length: 2))
    }
}
