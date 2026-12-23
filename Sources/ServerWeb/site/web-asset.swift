import Foundation

public struct WebAsset: Sendable, Equatable {
    /// Absolute request path, always starting with `/`.
    public let path: String
    public let data: Data
    public let contentType: String

    /// The path carries a digest of the bytes, so they never change at it: a
    /// cache policy may call it immutable.
    public let isContentAddressed: Bool

    /// The `ETag` worked out when the asset was packed; reading it from the
    /// bytes would load all of them.
    let packedEntityTag: WebEntityTag?

    /// UTF-8 view of `data`, for textual assets.
    public var contents: String {
        String(
            decoding: data,
            as: UTF8.self
        )
    }

    public init(
        path: String,
        data: Data,
        contentType: String? = nil,
        isContentAddressed: Bool = false
    ) {
        self.init(
            path: path,
            data: data,
            contentType: contentType,
            isContentAddressed: isContentAddressed,
            packedEntityTag: nil
        )
    }

    init(
        path: String,
        data: Data,
        contentType: String?,
        isContentAddressed: Bool,
        packedEntityTag: WebEntityTag?
    ) {
        let normalized = Self.normalized(
            path
        )

        self.path = normalized
        self.data = data
        self.contentType = contentType ?? WebContentType.forPath(
            normalized
        )
        self.isContentAddressed = isContentAddressed
        self.packedEntityTag = packedEntityTag
    }

    public init(
        path: String,
        contents: String,
        contentType: String? = nil
    ) {
        self.init(
            path: path,
            data: Data(contents.utf8),
            contentType: contentType
        )
    }

    /// Whether both serve the same bytes in the same way; where the `ETag`
    /// came from doesn't count.
    public static func == (
        a: WebAsset,
        b: WebAsset
    ) -> Bool {
        a.path == b.path
            && a.contentType == b.contentType
            && a.isContentAddressed == b.isContentAddressed
            && a.data == b.data
    }

    public static func normalized(
        _ path: String
    ) -> String {
        let trimmed = path
            .split(separator: "/", omittingEmptySubsequences: true)
            .joined(separator: "/")

        return "/" + trimmed
    }
}
