import Foundation
import os

/// Compiled regular expressions, cached by pattern and options. Compiling one costs tens of
/// microseconds, and hot paths match with the same patterns on every keystroke or every
/// indexed file, so the compiled form is kept. The cache is capped, since patterns built from
/// user input would otherwise grow it without bound.
public enum RegexCache {
    private struct Key: Hashable {
        let pattern: String
        let options: NSRegularExpression.Options.RawValue
    }

    private static let cache = OSAllocatedUnfairLock<[Key: NSRegularExpression?]>(initialState: [:])
    private static let cap = 512

    /// The compiled `pattern`; one that doesn't compile crashes, as `try!` did.
    public static func compile(_ pattern: String, options: NSRegularExpression.Options = []) -> NSRegularExpression {
        compileOrNil(pattern, options: options)!
    }

    /// The compiled `pattern`, or nil when it doesn't compile, as `try?` gave.
    public static func compileOrNil(_ pattern: String, options: NSRegularExpression.Options = []) -> NSRegularExpression? {
        let key = Key(pattern: pattern, options: options.rawValue)
        if let hit = cache.withLock({ $0[key] }) { return hit }
        let compiled = try? NSRegularExpression(pattern: pattern, options: options)
        cache.withLock { if $0.count >= cap { $0.removeAll() }; $0[key] = compiled }
        return compiled
    }

    /// `string.range(of: pattern, options: .regularExpression)` with the compiled pattern
    /// cached; `options` are `NSRegularExpression` options on top of that. The returned range
    /// is valid in `string` itself, not just in an internal copy. A pattern that doesn't
    /// compile matches nothing.
    public static func range<S: StringProtocol>(of pattern: String, in string: S, options: NSRegularExpression.Options = [], range: NSRange? = nil) -> Range<String.Index>? {
        guard let regex = compileOrNil(pattern, options: options) else { return nil }
        let text = String(string)
        let ns = text as NSString
        let search = range ?? NSRange(location: 0, length: ns.length)
        guard let m = regex.firstMatch(in: text, range: search) else { return nil }
        return Range(m.range, in: string)
    }

    /// `NSString.range(of: pattern, options: .regularExpression)`, which gives an `NSRange`.
    /// A pattern that doesn't compile gives `NSNotFound`.
    public static func range(of pattern: String, in string: NSString, options: NSRegularExpression.Options = [], range: NSRange? = nil) -> NSRange {
        guard let regex = compileOrNil(pattern, options: options) else { return NSRange(location: NSNotFound, length: 0) }
        return regex.rangeOfFirstMatch(in: string as String, range: range ?? NSRange(location: 0, length: string.length))
    }
}
