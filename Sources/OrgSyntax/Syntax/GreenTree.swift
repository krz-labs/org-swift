/// A token: its kind and length. Its text is the tree's, at the token's offset.
public struct GreenToken: Sendable, Equatable {
    public let kind: SyntaxKind
    private let utf16Length: Int32

    public init(kind: SyntaxKind, length: Int) {
        self.kind = kind
        self.utf16Length = Int32(length)
    }

    /// Length in UTF-16 code units.
    public var length: Int { Int(utf16Length) }
}

/// An immutable node. Stores only kind, children and length, so unchanged subtrees can be
/// shared between versions of a document.
public final class GreenNode: Sendable, Equatable {
    public let kind: SyntaxKind
    public let children: [GreenElement]
    /// Length in UTF-16 code units.
    public let length: Int
    /// Where each child starts, for nodes with many children: a search over them is otherwise
    /// a scan from the first child, which per keystroke costs more than the edit itself.
    /// Nil for small nodes, where the scan is short enough not to matter.
    public let childStarts: [Int]?

    public init(kind: SyntaxKind, children: [GreenElement]) {
        self.kind = kind
        self.children = children
        self.length = children.reduce(0) { $0 + $1.length }
        if children.count > 64 {
            var starts = [Int](repeating: 0, count: children.count + 1)
            var at = 0
            for (i, child) in children.enumerated() {
                at += child.length
                starts[i + 1] = at
            }
            self.childStarts = starts
        } else {
            self.childStarts = nil
        }
    }

    /// The same kinds and lengths throughout; the text isn't compared.
    public static func == (lhs: GreenNode, rhs: GreenNode) -> Bool {
        lhs === rhs || (lhs.kind == rhs.kind && lhs.children == rhs.children)
    }
}

public enum GreenElement: Sendable, Equatable {
    case node(GreenNode)
    case token(GreenToken)

    public var length: Int {
        switch self {
        case .node(let node): node.length
        case .token(let token): token.length
        }
    }
}

struct GreenBuilder {
    /// The open nodes, each with where its children start in `pending`.
    private var stack: [(kind: SyntaxKind, start: Int)] = []
    /// Children of every open node, innermost last. One buffer, so a node's children are
    /// allocated once, at their final size, when it finishes.
    private var pending: [GreenElement] = []
    private var root: GreenNode?

    mutating func start(_ kind: SyntaxKind) {
        stack.append((kind, pending.count))
    }

    mutating func token(_ kind: SyntaxKind, _ text: some StringProtocol) {
        guard !text.isEmpty else { return }
        pending.append(.token(GreenToken(kind: kind, length: text.utf16.count)))
    }

    /// Appends an already-built node, for reuse across versions.
    mutating func node(_ green: GreenNode) {
        pending.append(.node(green))
    }

    mutating func finish() {
        let (kind, start) = stack.removeLast()
        let node = GreenNode(kind: kind, children: Array(pending[start...]))
        pending.removeSubrange(start...)
        if stack.isEmpty {
            root = node
        } else {
            pending.append(.node(node))
        }
    }

    func build() -> GreenNode {
        precondition(stack.isEmpty, "unfinished nodes")
        return root!
    }
}
