import Foundation
import OrgSwift

// Times OrgRenderer.renderToHTML on a generated document. Run in release:
//   swift run -c release OrgSwiftBenchmark [sections] [iterations]

let arguments = CommandLine.arguments.dropFirst().compactMap { Int($0) }
let sections = arguments.first ?? 2000
let iterations = arguments.dropFirst().first ?? 5

let source = (0..<sections).map {
    "* Heading \($0)\nParagraph with *bold* \($0) and ~code~ and https://example.com/\($0).\n- item\n"
}.joined()

var best = Double.infinity
for _ in 0..<iterations {
    let start = Date()
    _ = OrgRenderer.renderToHTML(source)
    best = min(best, Date().timeIntervalSince(start))
}
print(String(format: "%d sections, %d bytes: best of %d = %.1f ms", sections, source.utf8.count, iterations, best * 1000))
