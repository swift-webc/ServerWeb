import Foundation

/// How a site's responses may be cached: `Cache-Control`, and whether assets
/// carry an `ETag` and answer conditional GETs with `304`.
///
/// `.noStore` (the default everywhere) sends `no-store` on every asset and
/// redirect, with no `ETag`. `.public(...)` lets browsers and shared caches
/// (moxy) keep responses: assets for `maxAge`, content-addressed assets for
/// `immutableMaxAge` as `immutable`, redirects for `redirectMaxAge`.
public struct WebCachePolicy: Sendable {
    public enum Storage: Sendable, Equatable {
        case noStore
        case `public`
    }

    public static let defaultMaxAge: UInt = 60
    public static let defaultImmutableMaxAge: UInt = 31_536_000

    public let storage: Storage

    /// Lifetime in seconds of HTML and other assets whose URL doesn't change
    /// with their content.
    public let maxAge: UInt

    /// Lifetime in seconds of content-addressed assets.
    public let immutableMaxAge: UInt

    /// Lifetime in seconds of the 301s to an asset's one URL.
    public let redirectMaxAge: UInt

    /// Whether an asset is content-addressed (its URL changes whenever its
    /// bytes do), so it may be cached as `immutable`. False by default.
    public let isImmutable: @Sendable (WebAsset) -> Bool

    public init(
        storage: Storage,
        maxAge: UInt = WebCachePolicy.defaultMaxAge,
        immutableMaxAge: UInt = WebCachePolicy.defaultImmutableMaxAge,
        redirectMaxAge: UInt = WebCachePolicy.defaultMaxAge,
        isImmutable: @escaping @Sendable (WebAsset) -> Bool = { _ in false }
    ) {
        self.storage = storage
        self.maxAge = maxAge
        self.immutableMaxAge = immutableMaxAge
        self.redirectMaxAge = redirectMaxAge
        self.isImmutable = isImmutable
    }

    /// `no-store` on everything, no `ETag`, no `304`.
    public static let noStore = WebCachePolicy(
        storage: .noStore
    )

    /// Cacheable by browsers and shared caches, with `ETag` and `304`.
    public static func `public`(
        maxAge: UInt = WebCachePolicy.defaultMaxAge,
        immutableMaxAge: UInt = WebCachePolicy.defaultImmutableMaxAge,
        redirectMaxAge: UInt = WebCachePolicy.defaultMaxAge,
        isImmutable: @escaping @Sendable (WebAsset) -> Bool = { _ in false }
    ) -> WebCachePolicy {
        WebCachePolicy(
            storage: .public,
            maxAge: maxAge,
            immutableMaxAge: immutableMaxAge,
            redirectMaxAge: redirectMaxAge,
            isImmutable: isImmutable
        )
    }

    /// Whether assets carry an `ETag` and answer `If-None-Match` with `304`.
    public var validates: Bool {
        storage == .public
    }

    /// `Cache-Control` for an asset.
    public func cacheControl(
        for asset: WebAsset
    ) -> String {
        switch storage {
        case .noStore:
            return "no-store"
        case .public:
            if isImmutable(asset) {
                return "public, max-age=\(immutableMaxAge), immutable"
            }
            return "public, max-age=\(maxAge)"
        }
    }

    /// `Cache-Control` for a redirect.
    public var redirectCacheControl: String {
        switch storage {
        case .noStore:
            return "no-store"
        case .public:
            return "public, max-age=\(redirectMaxAge)"
        }
    }
}
