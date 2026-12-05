import Foundation
import Testing

/// Horizon has two `Font.horizon`s: one at a Dynamic Type text style, which grows with the
/// reader's text size, and one at a fixed `TextRole` size, for the Mac apps. Three names are both
/// (`title`, `body`, `caption`), and given a weight Swift picks the fixed one: the session rows'
/// `.horizon(.body, weight: .semibold)` was a 14 pt title at every text size, smaller than the
/// rink under it at the largest. Shinny follows Dynamic Type, so it names no role: a weighted call
/// by one of those names spells out `Font.TextStyle`, and the roles only the Mac's scale has
/// (`heading`, `small`, …) aren't used. No compiler warns about this, so it's read here.
struct DynamicTypeTests {
    /// The app's Swift sources, from the checkout these tests were built from.
    private func sources() throws -> [(name: String, text: String)] {
        let app = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Shinny")
        let files = try #require(FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil))
        return try files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
            .map { ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8)) }
    }

    @Test func everyTextSizeFollowsDynamicType() throws {
        let sources = try sources()
        #expect(sources.count > 10, "The app's sources weren't found beside the tests")
        let fixed = #/\.horizon\(\s*(\.(title|body|caption)\s*,\s*weight:|\.(display|page|heading|lead|base|small|micro)\b|TextRole)/#
        let found = sources.flatMap { file in
            file.text.split(separator: "\n", omittingEmptySubsequences: false).enumerated()
                .filter { $0.element.contains(fixed) }
                .map { "\(file.name):\($0.offset + 1): \($0.element.trimmingCharacters(in: .whitespaces))" }
        }
        #expect(found.isEmpty, "Fixed-size text, a Horizon TextRole:\n\(found.joined(separator: "\n"))")
    }
}
