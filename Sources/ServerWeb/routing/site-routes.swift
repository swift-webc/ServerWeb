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
public func site(
    _ tree: ArtifactTree
) throws -> [Route] {
    try site(WebSite(tree: tree))
}

public func site(
    _ website: WebSite
) -> [Route] {
    website.routes.map { $0.allow(.head) }
}
