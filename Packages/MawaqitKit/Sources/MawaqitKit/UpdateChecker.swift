import Foundation

/// A newer version of the app, published as a GitHub release.
public struct AppUpdate: Equatable, Sendable {
    public let version: String
    /// The release page, with the notes and the zip to download.
    public let pageURL: URL
}

/// Asks GitHub whether a release newer than the running app exists.
///
/// shortcut: only sends the user to the release page to download it; installing in place
/// would need Sparkle (signing keys, an appcast and sandbox XPC services), worth it if manual updates become a pain.
public struct UpdateChecker: Sendable {
    /// Drafts and pre-releases never appear here, so a release can be prepared before it goes out.
    public static let latestRelease =
        URL(string: "https://api.github.com/repos/taybX/mawaqitPrayerTime-Mac/releases/latest")!

    private let session: URLSession

    public init(session: URLSession = .shared) {
        self.session = session
    }

    /// The latest release if it is newer than `currentVersion`, otherwise nil.
    public func check(currentVersion: String) async throws -> AppUpdate? {
        var request = URLRequest(url: Self.latestRelease, timeoutInterval: 30)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw MawaqitError.httpStatus(http.statusCode)
        }
        let release = try JSONDecoder().decode(Release.self, from: data)
        guard Self.isNewer(release.tagName, than: currentVersion) else { return nil }
        return AppUpdate(version: Self.trimmed(release.tagName), pageURL: release.pageURL)
    }

    /// Compares dotted versions number by number: "v1.10" is newer than "1.9", and
    /// "1.0" equals "1.0.0". Anything that isn't plain numbers ("1.1-beta") never counts as newer.
    static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard let new = numbers(candidate), let old = numbers(current) else { return false }
        for index in 0..<max(new.count, old.count) {
            let a = index < new.count ? new[index] : 0
            let b = index < old.count ? old[index] : 0
            if a != b { return a > b }
        }
        return false
    }

    private static func numbers(_ version: String) -> [Int]? {
        let parts = trimmed(version).split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !parts.isEmpty, !parts.contains(nil) else { return nil }
        return parts.compactMap { $0 }
    }

    /// Release tags are written "v1.1"; the app's version is "1.1".
    private static func trimmed(_ version: String) -> String {
        let version = version.trimmingCharacters(in: .whitespaces)
        return version.hasPrefix("v") ? String(version.dropFirst()) : version
    }

    private struct Release: Decodable {
        let tagName: String
        let pageURL: URL

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case pageURL = "html_url"
        }
    }
}
