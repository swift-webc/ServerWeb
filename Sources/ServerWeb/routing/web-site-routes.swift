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

public extension WebSite {
    static let directoryIndexName = "index.html"

    /// Every request path the site answers, mapped to the asset it serves.
    ///
    /// Besides each asset's own path, `/` serves the index asset, every
    /// `<dir>/index.html` is also served at `<dir>/` and `<dir>`, and every
    /// other `<page>.html` at `<page>` (what nginx's `try_files $uri
    /// $uri.html` gave static sites), because the router matches paths
    /// exactly. An asset's own path always wins.
    var servedPaths: [(path: String, asset: WebAsset)] {
        var served: [(path: String, asset: WebAsset)] = []
        var seen: Set<String> = []

        func add(_ path: String, _ asset: WebAsset) {
            guard seen.insert(path).inserted else {
                return
            }
            served.append((path, asset))
        }

        for asset in assets {
            add(asset.path, asset)
        }

        if let index = asset(at: index) {
            add("/", index)
        }

        for asset in assets where (asset.path as NSString).lastPathComponent == Self.directoryIndexName {
            let directory = String(
                asset.path.dropLast(Self.directoryIndexName.count)
            )

            guard directory != "/" else {
                continue
            }

            add(directory, asset)
            add(String(directory.dropLast()), asset)
        }

        let html = ".html"
        for asset in assets where asset.path.hasSuffix(html)
            && (asset.path as NSString).lastPathComponent != Self.directoryIndexName
        {
            add(String(asset.path.dropLast(html.count)), asset)
        }

        return served
    }

    /// One fixed GET route per served path, for embedding a static site in a
    /// regular `Router`. `WebServer` serves through `WebSiteStore` instead, so
    /// the site can be replaced while running.
    var routes: [Route] {
        servedPaths.map { path, asset in
            Route(
                method: .get,
                path: path
            ) { _, _ in
                asset.response
            }
        }
    }
}
