import Foundation

/// A view of a green node at an absolute offset, with a parent link. Created on demand.
public final class SyntaxNode: Sendable {
    public let green: GreenNode
    public let offset: Int
    public let parent: SyntaxNode?
    /// The tree's text, which the node's spans.
    let source: TreeText

    init(green: GreenNode, offset: Int, parent: SyntaxNode?, source: TreeText) {
        self.green = green
        self.offset = offset
        self.parent = parent
        self.source = source
    }

    public var kind: SyntaxKind { green.kind }
    public var range: Range<Int> { offset..<(offset + green.length) }
    public var text: String { source.text(range) }

    public var children: [SyntaxNode] {
        var result: [SyntaxNode] = []
        var at = offset
        for child in green.children {
            if case .node(let node) = child {
                result.append(SyntaxNode(green: node, offset: at, parent: self, source: source))
            }
            at += child.length
        }
        return result
    }

    public var tokens: [SyntaxToken] {
        var result: [SyntaxToken] = []
        var at = offset
        for child in green.children {
            if case .token(let token) = child {
                result.append(SyntaxToken(kind: token.kind, range: at..<(at + token.length), source: source))
            }
            at += child.length
        }
        return result
    }

    /// Child nodes overlapping `range`. Only those are created, so a section with thousands of
    /// children costs little when the range is small.
    public func children(overlapping range: Range<Int>) -> [SyntaxNode] {
        var result: [SyntaxNode] = []
        let children = green.children
        var first = 0
        var at = offset
        if let starts = green.childStarts {
            // The first child whose end is past the range's start; children are ordered.
            // `starts` are relative to this node, so positions are offset by its start.
            var low = 0
            var high = children.count
            while low < high {
                let mid = (low + high) / 2
                if offset + starts[mid + 1] <= range.lowerBound { low = mid + 1 } else { high = mid }
            }
            first = low
            at = offset + starts[first]
        }
        for i in first..<children.count {
            let child = children[i]
            let childEnd = at + child.length
            let childRange = at..<childEnd
            if childRange.lowerBound >= range.upperBound, !range.isEmpty { break }
            if case .node(let node) = child, childRange.overlaps(range) {
                result.append(SyntaxNode(green: node, offset: at, parent: self, source: source))
            }
            at = childEnd
        }
        return result
    }

    /// The child node whose range contains `position`.
    public func child(containing position: Int) -> SyntaxNode? {
        let children = green.children
        if let starts = green.childStarts {
            // The first child whose end is past `position`; children are ordered. `starts`
            // are relative to this node, so positions are offset by its start.
            var low = 0
            var high = children.count
            while low < high {
                let mid = (low + high) / 2
                if offset + starts[mid + 1] <= position { low = mid + 1 } else { high = mid }
            }
            guard low < children.count, offset + starts[low] <= position else { return nil }
            if case .node(let node) = children[low] {
                return SyntaxNode(green: node, offset: offset + starts[low], parent: self, source: source)
            }
            return nil
        }
        var at = offset
        for child in children {
            let end = at + child.length
            if position < end {
                if case .node(let node) = child, position >= at { return SyntaxNode(green: node, offset: at, parent: self, source: source) }
                return nil
            }
            at = end
        }
        return nil
    }

    /// The first child node of `kind`.
    public func firstChild(_ kind: SyntaxKind) -> SyntaxNode? {
        var at = offset
        for child in green.children {
            if case .node(let node) = child, node.kind == kind { return SyntaxNode(green: node, offset: at, parent: self, source: source) }
            at += child.length
        }
        return nil
    }

    public enum Element {
        case node(SyntaxNode)
        case token(SyntaxToken)
    }

    /// Child nodes and tokens in document order.
    public var elements: [Element] {
        var result: [Element] = []
        var at = offset
        for child in green.children {
            switch child {
            case .node(let node): result.append(.node(SyntaxNode(green: node, offset: at, parent: self, source: source)))
            case .token(let token): result.append(.token(SyntaxToken(kind: token.kind, range: at..<(at + child.length), source: source)))
            }
            at += child.length
        }
        return result
    }

    /// This node and every node below it, in document order.
    public func descendants() -> [SyntaxNode] {
        [self] + children.flatMap { $0.descendants() }
    }

    /// A bracket link's path as `org-element-link-parser` reads it: each run of blanks
    /// holding a newline made one space.
    public var linkPath: String? {
        tokens.first { $0.kind == .linkPath }.map { $0.text.replacing(/[ \t]*\r?\n[ \t]*/.matchingSemantics(.unicodeScalar), with: " ") }
    }
}

public struct SyntaxToken: Sendable, Equatable {
    public let kind: SyntaxKind
    public let range: Range<Int>
    let source: TreeText

    public var text: String { source.text(range) }

    public static func == (lhs: SyntaxToken, rhs: SyntaxToken) -> Bool {
        lhs.kind == rhs.kind && lhs.range == rhs.range && (lhs.source === rhs.source || lhs.text == rhs.text)
    }
}

public struct OrgTree: Sendable {
    public let green: GreenNode
    public let settings: OrgSettings
    private let source: TreeText

    /// A tree whose tokens spell out `text` exactly.
    init(green: GreenNode, settings: OrgSettings, text: String) {
        self.green = green
        self.settings = settings
        source = TreeText(text, length: green.length)
    }

    public var root: SyntaxNode { SyntaxNode(green: green, offset: 0, parent: nil, source: source) }
    /// The text the tree was parsed from.
    public var text: String { source.string }
}

/// A tree's text, which its nodes and tokens read by range.
final class TreeText: Sendable {
    let string: String
    /// In UTF-16 code units.
    let length: Int

    init(_ string: String, length: Int) {
        self.string = string
        self.length = length
    }

    /// The text in `range`, UTF-16 offsets on unicode scalar boundaries.
    func text(_ range: Range<Int>) -> String {
        guard range.lowerBound > 0 || range.upperBound < length else { return string }
        let utf16 = string.utf16
        let start = utf16.index(utf16.startIndex, offsetBy: range.lowerBound)
        let end = utf16.index(start, offsetBy: range.count)
        return String(string.unicodeScalars[start..<end])
    }
}
