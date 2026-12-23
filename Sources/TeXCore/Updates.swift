import Foundation

/// A published version of the app, read from GitHub's "latest release" answer.
public struct ReleaseInfo: Equatable, Sendable {
    /// Without the tag's leading "v".
    public var version: String
    /// The release's page.
    public var page: URL
    /// The app as a `.zip`, if the release has one.
    public var download: URL?
    public var published: Date?
    /// What's new, in Markdown, without the part about installing.
    public var notes: String

    /// Nil when the answer isn't a release of `repository` ("owner/name"). Only that
    /// repository's own release pages and files are ever opened.
    public init?(json: Data, repository: String) {
        struct Asset: Decodable { var name: String; var browser_download_url: URL }
        struct Answer: Decodable {
            var tag_name: String
            var html_url: URL
            var body: String?
            var published_at: String?
            var assets: [Asset]?
        }
        let home = "https://github.com/\(repository)/releases/"
        guard let answer = try? JSONDecoder().decode(Answer.self, from: json), answer.html_url.absoluteString.hasPrefix(home) else { return nil }
        let version = answer.tag_name.hasPrefix("v") ? String(answer.tag_name.dropFirst()) : answer.tag_name
        guard Self.numbers(version) != nil else { return nil }
        self.version = version
        page = answer.html_url
        download = answer.assets?.first { $0.name.hasSuffix(".zip") && $0.browser_download_url.absoluteString.hasPrefix(home) }?.browser_download_url
        published = answer.published_at.flatMap { try? Date($0, strategy: .iso8601) }
        notes = Self.whatsNew(answer.body ?? "")
    }

    public func isNewer(than current: String) -> Bool {
        guard var new = Self.numbers(version), var old = Self.numbers(current) else { return false }
        let count = max(new.count, old.count)
        new += Array(repeating: 0, count: count - new.count)
        old += Array(repeating: 0, count: count - old.count)
        return old.lexicographicallyPrecedes(new)
    }

    private static func numbers(_ version: String) -> [Int]? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        return parts.isEmpty || parts.contains(where: { $0 == nil }) ? nil : parts.compactMap(\.self)
    }

    /// The notes up to "## Install", which `Tools/release-notes.sh` puts after the changelog's section.
    private static func whatsNew(_ body: String) -> String {
        body.replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .prefix { $0.trimmingCharacters(in: .whitespaces) != "## Install" }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether a daily check is due. A last check in the future means the clock was changed.
    public static func isCheckDue(last: Date?, now: Date = Date()) -> Bool {
        guard let last else { return true }
        return !(0..<86_400).contains(now.timeIntervalSince(last))
    }
}
