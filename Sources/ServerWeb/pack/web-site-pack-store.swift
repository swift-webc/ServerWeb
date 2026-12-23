import Foundation
import IO

/// The packs of one set of builds: `<directory>/<fingerprint>/<host>.pack`.
///
/// The fingerprint stands for everything the builds read. A matching pack is
/// the build; any other fingerprint is another folder. It must cover every
/// input, or a pack outlives a change (`WebSiteFingerprint`).
public struct WebSitePackStore: Sendable {
    public let directory: URL
    public let fingerprint: String

    public init(
        directory: URL,
        fingerprint: String
    ) {
        self.directory = directory
        self.fingerprint = fingerprint
    }

    var folder: URL {
        directory.appendingPathComponent(fingerprint, isDirectory: true)
    }

    func url(
        _ host: String
    ) -> URL {
        folder.appendingPathComponent(host.replacingOccurrences(of: "/", with: "_") + ".pack")
    }

    /// The host's pack, or nil when there is none that reads: the caller then
    /// builds, and writes it again.
    public func open(
        _ host: String
    ) -> WebSite? {
        try? WebSitePack.open(url(host))
    }

    /// Packs `site` and opens the pack, so the caller can let go of the
    /// built site.
    public func store(
        _ site: WebSite,
        host: String
    ) throws -> WebSite {
        try WebSitePack.write(site, to: url(host))
        return try WebSitePack.open(url(host))
    }

    /// Removes the folders of other fingerprints except the `keeping` newest
    /// (for a rollback). Processes that serve from a removed one go on.
    public func prune(
        keeping: Int = 1
    ) throws {
        let files = FileSystem.default
        let others = try files.directory.contents(directory)
            .filter { $0.lastPathComponent != fingerprint }
            .map { (url: $0, at: try FileInspector($0).inspect().modifiedAt ?? .distantPast) }
            .sorted { $0.at > $1.at }

        for other in others.dropFirst(max(0, keeping)) {
            try files.remove(other.url)
        }
    }
}

/// A fingerprint over what a site build reads. Files count by path, size and
/// modification time, not content: a build that rewrites a file with the same
/// bytes only costs a rebuild.
public struct WebSiteFingerprint {
    private var lines: [String] = ["webpack 1"]

    public init() {}

    public mutating func add(
        _ name: String,
        _ value: String
    ) {
        // lengths first, so no value can pass for another pair
        lines.append("\(name.utf8.count):\(name)=\(value.utf8.count):\(value)")
    }

    /// A file, or a folder with everything in it; a missing one counts as
    /// missing.
    public mutating func add(
        contentsOf url: URL
    ) throws {
        // the folder itself: only what is in it counts
        let top = try FileInspector(url).inspect(followingSymlinks: true)
        guard top.existed else {
            return add(url.path, "missing")
        }
        guard top.kind == .directory else {
            return add(url.path, Self.state(top))
        }

        let root = url.resolvingSymlinksInPath()
        for file in try FileSystem.default.directory.entries(root, recursive: true)
            .map(\.url)
            .sorted(by: { $0.path < $1.path })
        {
            let state = try FileInspector(file).inspect(followingSymlinks: true)
            guard state.kind != .directory else { continue }
            add(file.path, Self.state(state))
        }
    }

    public var value: String {
        ContentFingerprint.fingerprint(for: lines)?.value ?? "none"
    }

    private static func state(
        _ file: FileMetadataSnapshot
    ) -> String {
        "\(file.byteCount ?? -1) \(file.modifiedAt?.timeIntervalSince1970 ?? 0)"
    }
}
