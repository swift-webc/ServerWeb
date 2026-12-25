import Constructors
import Foundation
import HTTP
import Path
import Server
import ServerWeb
import TestFlows

enum ServerWebHostTestSuite {
    static func page(
        _ text: String
    ) -> WebSite {
        WebSite(
            artifacts: [
                StaticTextArtifact(output: StandardPath(rawPath: "index.html"), contents: "<p>\(text)</p>"),
                StaticTextArtifact(output: StandardPath(rawPath: "guide/index.html"), contents: "<p>\(text) guide</p>"),
            ]
        )
    }

    static func get(
        _ router: Router,
        _ host: String,
        _ path: String,
        method: HTTPMethod = .get
    ) async throws -> HTTPResponse {
        await router.route(try HTTPRequest(method: method, target: path, headers: ["Host": host]))
    }

    static var testSuite: TestSuite {
        TestSuite(
            "serverweb.host",
            title: "Sites served as host-scoped routes"
        ) {
            Test("two sites by host in one router") {
                let router = Router(
                    routes: try host(.family(base: "example.com", prefixes: ["www"])) {
                        site(page("example"))
                    }.routes + host(.exact("docs.example.org")) {
                        site(page("docs"))
                    }.routes
                )

                try Expect.equal(try await get(router, "example.com", "/").body, "<p>example</p>", "host.site.root")
                try Expect.equal(try await get(router, "www.example.com", "/guide/").body, "<p>example guide</p>", "host.site.alias-dir")
                try Expect.equal(try await get(router, "docs.example.org", "/guide/").body, "<p>docs guide</p>", "host.site.other")
                let bare = try await get(router, "docs.example.org", "/guide")
                try Expect.equal(bare.status, .movedPermanently, "host.site.bare-redirects")
                try Expect.equal(bare.headers["Location"], "/guide/", "host.site.bare-location")
                try Expect.equal(try await get(router, "docs.example.org", "/missing/").status, .notFound, "host.site.missing")
                try Expect.equal(try await get(router, "unknown.test", "/").status, .notFound, "host.site.unknown-host")

                let head = try await get(router, "example.com", "/", method: .head)
                try Expect.equal(head.status, .ok, "host.site.head")
            }
        }
    }
}
