import Constructors
import Foundation
import HTTP
import Server

/// A site as ordinary routes: every path of the in-memory `tree` answers
/// GET (and HEAD), `<dir>/` and `<dir>` serving its `index.html`. Put it in
/// a `host` group to serve it for a domain:
///
///     host(try .exact("example.com")) {
///         try site(example.tree(in: environment))
///     }
///
/// `cache` defaults to `.noStore`; pass `.public(...)` to send cacheable
/// `Cache-Control`, `ETag` and `304`s.
public func site(
    _ tree: ArtifactTree,
    cache: WebCachePolicy = .noStore
) throws -> [Route] {
    try site(WebSite(tree: tree), cache: cache)
}

public func site(
    _ website: WebSite,
    cache: WebCachePolicy = .noStore
) -> [Route] {
    website.routes(cache: cache).map { $0.allow(.head) }
}
