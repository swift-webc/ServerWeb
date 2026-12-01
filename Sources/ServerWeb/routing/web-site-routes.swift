import Foundation
import HTTP
import Server

public extension WebAsset {
    var response: HTTPResponse {
        HTTPResponse(
            status: .ok,
            headers: [
                "Content-Type": contentType,
                "Cache-Control": "no-store",
            ],
            bodyData: data
        )
    }
}

/// An asset as served under a cache policy: its `Cache-Control` and `ETag`
/// worked out once, when the site's routes are built, not per request.
public struct WebServedAsset: Sendable {
    public let asset: WebAsset
    public let cacheControl: String

    /// `nil` under a policy that doesn't validate (`.noStore`).
    public let entityTag: WebEntityTag?

    public init(
        _ asset: WebAsset,
        cache: WebCachePolicy
    ) {
        self.asset = asset
        self.cacheControl = cache.cacheControl(for: asset)
        self.entityTag = cache.validates ? asset.entityTag : nil
    }

    /// `200` with the bytes, or `304` when the request's `If-None-Match`
    /// names the asset's `ETag`. HEAD gets the same headers (the router
    /// drops the body).
    public func response(
        to request: HTTPRequest
    ) -> HTTPResponse {
        guard let entityTag else {
            return HTTPResponse(
                status: .ok,
                headers: [
                    "Content-Type": asset.contentType,
                    "Cache-Control": cacheControl,
                ],
                bodyData: asset.data
            )
        }

        let ifNoneMatch = request.headerValues("If-None-Match")
        if !ifNoneMatch.isEmpty,
           entityTag.matches(ifNoneMatch: ifNoneMatch.joined(separator: ",")) {
            // Content-Length, if sent on a 304, must be the 200's (RFC 9110 §8.6)
            return HTTPResponse(
                status: .notModified,
                headers: [
                    "ETag": entityTag.value,
                    "Cache-Control": cacheControl,
                    "Content-Length": "\(asset.data.count)",
                ]
            )
        }

        return HTTPResponse(
            status: .ok,
            headers: [
                "Content-Type": asset.contentType,
                "Cache-Control": cacheControl,
                "ETag": entityTag.value,
            ],
            bodyData: asset.data
        )
    }
}

public extension WebSite {
    static let directoryIndexName = "index.html"

    /// What a request path resolves to: an asset, or a permanent redirect to
    /// the asset's one URL.
    enum Resolution: Sendable {
        case asset(WebAsset)
        case redirect(to: String)
    }

    /// The one URL of an asset: `<dir>/index.html` is `<dir>/` (the root
    /// index is `/`); everything else is its own path.
    static func canonicalPath(
        of asset: WebAsset
    ) -> String {
        guard (asset.path as NSString).lastPathComponent == directoryIndexName else {
            return asset.path
        }
        return String(asset.path.dropLast(directoryIndexName.count))
    }

    /// Every asset at its one URL. A page answers 200 only there; every other
    /// spelling is in `redirects`.
    var served: [(path: String, asset: WebAsset)] {
        var served: [(path: String, asset: WebAsset)] = []
        var seen: Set<String> = []

        for asset in assets {
            let path = Self.canonicalPath(of: asset)
            if seen.insert(path).inserted {
                served.append((path, asset))
            }
        }

        return served
    }

    /// The other spellings of each page, each a single 301 to its one URL:
    /// `<dir>/index.html` and `<dir>` go to `<dir>/` (`/index.html` to `/`),
    /// and `<page>` to `<page>.html` (what nginx's `try_files $uri $uri.html
    /// $uri/` used to answer with a second 200). A served path always wins
    /// over a redirect.
    var redirects: [(path: String, target: String)] {
        let servedPaths = Set(served.map(\.path))
        var redirects: [(path: String, target: String)] = []
        var seen: Set<String> = []

        func add(_ path: String, _ target: String) {
            guard path != target,
                  !path.isEmpty,
                  !servedPaths.contains(path),
                  seen.insert(path).inserted
            else {
                return
            }
            redirects.append((path, target))
        }

        let html = ".html"

        for asset in assets {
            let canonical = Self.canonicalPath(of: asset)

            if canonical != asset.path {
                // a directory index
                add(asset.path, canonical)
                if canonical != "/" {
                    add(String(canonical.dropLast()), canonical)
                }
            } else if asset.path.hasSuffix(html) {
                add(String(asset.path.dropLast(html.count)), asset.path)
            }
        }

        return redirects
    }

    /// Every request path the site answers, and how.
    var resolutions: [String: Resolution] {
        var table: [String: Resolution] = [:]
        for (path, asset) in served {
            table[path] = .asset(asset)
        }
        for (path, target) in redirects where table[path] == nil {
            table[path] = .redirect(to: target)
        }
        return table
    }

    /// A 301 to `target`, keeping the request's query string.
    static func redirectResponse(
        to target: String,
        query: String?,
        cache: WebCachePolicy = .noStore
    ) -> HTTPResponse {
        let location = query.map { $0.isEmpty ? target : target + "?" + $0 } ?? target
        return HTTPResponse(
            status: .movedPermanently,
            headers: [
                "Location": location,
                "Cache-Control": cache.redirectCacheControl,
            ]
        )
    }

    /// One fixed GET route per path, for embedding a static site in a
    /// regular `Router`: the assets at their one URL, and a 301 for every
    /// other spelling. `WebServer` serves through `WebSiteStore` instead, so
    /// the site can be replaced while running.
    ///
    /// `cache` sets `Cache-Control`, and under `.public` each asset's `ETag`
    /// (hashed here, once) and the `304` for a matching `If-None-Match`.
    func routes(
        cache: WebCachePolicy = .noStore
    ) -> [Route] {
        served.map { path, asset in
            let servedAsset = WebServedAsset(asset, cache: cache)
            return Route(
                method: .get,
                path: path
            ) { request, _ in
                servedAsset.response(to: request)
            }
        }
        + redirects.map { path, target in
            Route(
                method: .get,
                path: path
            ) { request, _ in
                Self.redirectResponse(to: target, query: request.query?.raw, cache: cache)
            }
        }
    }
}
