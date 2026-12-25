import Constructors
import Foundation
import HTTP
import Path
import Server
import ServerWeb
import TestFlows

enum ServerWebCacheTestSuite {
    static func sampleSite(
        css: String = "p {}"
    ) -> WebSite {
        WebSite(
            artifacts: [
                StaticTextArtifact(output: StandardPath(rawPath: "index.html"), contents: "<p>home</p>"),
                StaticTextArtifact(output: StandardPath(rawPath: "guide/index.html"), contents: "<p>guide</p>"),
                StaticTextArtifact(output: StandardPath(rawPath: "assets/site.css"), contents: css),
                StaticTextArtifact(output: StandardPath(rawPath: "assets/site.0a1b2c3d.css"), contents: css),
            ]
        )
    }

    static let publicPolicy = WebCachePolicy.public(
        isImmutable: { $0.path.hasSuffix(".0a1b2c3d.css") }
    )

    static func router(
        _ cache: WebCachePolicy,
        site website: WebSite = sampleSite()
    ) -> Router {
        Router(routes: site(website, cache: cache))
    }

    static func request(
        _ router: Router,
        _ path: String,
        method: HTTPMethod = .get,
        headers: [String: String] = [:]
    ) async throws -> HTTPResponse {
        await router.route(try HTTPRequest(method: method, target: path, headers: headers))
    }

    static var testSuite: TestSuite {
        TestSuite(
            "serverweb.cache",
            title: "Cache-Control, ETag and 304"
        ) {
            Test("the default sends no-store and no ETag, as before") {
                let router = Router(routes: site(sampleSite()))

                for path in ["/", "/assets/site.css", "/assets/site.0a1b2c3d.css"] {
                    let response = try await request(router, path, headers: ["If-None-Match": "*"])
                    try Expect.equal(response.status, .ok, "cache.default.status \(path)")
                    try Expect.equal(response.headers["Cache-Control"], "no-store", "cache.default.cache-control \(path)")
                    try Expect.true(response.headers["ETag"] == nil, "cache.default.no-etag \(path)")
                    try Expect.false(response.bodyData.isEmpty, "cache.default.body \(path)")
                }

                let redirect = try await request(router, "/guide")
                try Expect.equal(redirect.status, .movedPermanently, "cache.default.redirect")
                try Expect.equal(redirect.headers["Cache-Control"], "no-store", "cache.default.redirect-cache-control")

                let explicit = try await request(Self.router(.noStore), "/")
                try Expect.equal(explicit.headers["Cache-Control"], "no-store", "cache.default.explicit")
                try Expect.equal(WebSite.redirectResponse(to: "/", query: nil).headers["Cache-Control"], "no-store", "cache.default.redirect-response")
            }

            Test("the public policy's headers per kind") {
                let router = Self.router(publicPolicy)

                let html = try await request(router, "/")
                try Expect.equal(html.status, .ok, "cache.public.html-status")
                try Expect.equal(html.headers["Cache-Control"], "public, max-age=60", "cache.public.html")
                try Expect.equal(html.headers["Content-Type"], "text/html; charset=utf-8", "cache.public.html-type")
                try Expect.equal(html.headers["ETag"], WebEntityTag(data: Data("<p>home</p>".utf8)).value, "cache.public.html-etag")

                let plain = try await request(router, "/assets/site.css")
                try Expect.equal(plain.headers["Cache-Control"], "public, max-age=60", "cache.public.plain")
                try Expect.equal(plain.headers["Content-Type"], "text/css; charset=utf-8", "cache.public.plain-type")
                try Expect.notNil(plain.headers["ETag"], "cache.public.plain-etag")

                let immutable = try await request(router, "/assets/site.0a1b2c3d.css")
                try Expect.equal(immutable.headers["Cache-Control"], "public, max-age=31536000, immutable", "cache.public.immutable")
                try Expect.notNil(immutable.headers["ETag"], "cache.public.immutable-etag")

                let redirect = try await request(router, "/guide")
                try Expect.equal(redirect.status, .movedPermanently, "cache.public.redirect-status")
                try Expect.equal(redirect.headers["Cache-Control"], "public, max-age=60", "cache.public.redirect")
                try Expect.true(redirect.headers["ETag"] == nil, "cache.public.redirect-no-etag")

                let custom = try await request(Self.router(.public(maxAge: 300, redirectMaxAge: 30)), "/")
                try Expect.equal(custom.headers["Cache-Control"], "public, max-age=300", "cache.public.custom-max-age")
                let customRedirect = try await request(Self.router(.public(maxAge: 300, redirectMaxAge: 30)), "/guide")
                try Expect.equal(customRedirect.headers["Cache-Control"], "public, max-age=30", "cache.public.custom-redirect")
            }

            Test("If-None-Match: 304 on a match, 200 otherwise") {
                let router = Self.router(publicPolicy)
                let etag = try Expect.notNil(try await request(router, "/assets/site.css").headers["ETag"], "cache.conditional.etag")

                let matched = try await request(router, "/assets/site.css", headers: ["If-None-Match": etag])
                try Expect.equal(matched.status, .notModified, "cache.conditional.match")
                try Expect.equal(matched.headers["ETag"], etag, "cache.conditional.match-etag")
                try Expect.equal(matched.headers["Cache-Control"], "public, max-age=60", "cache.conditional.match-cache-control")
                try Expect.true(matched.bodyData.isEmpty, "cache.conditional.match-no-body")

                let other = try await request(router, "/assets/site.css", headers: ["If-None-Match": "\"0000000000000000-4\""])
                try Expect.equal(other.status, .ok, "cache.conditional.mismatch")
                try Expect.equal(other.body, "p {}", "cache.conditional.mismatch-body")

                let list = try await request(router, "/assets/site.css", headers: ["If-None-Match": "\"abc\", W/\(etag) , \"def\""])
                try Expect.equal(list.status, .notModified, "cache.conditional.list-weak")

                let listMiss = try await request(router, "/assets/site.css", headers: ["If-None-Match": "\"abc\", \"def\""])
                try Expect.equal(listMiss.status, .ok, "cache.conditional.list-miss")

                let star = try await request(router, "/assets/site.css", headers: ["If-None-Match": "*"])
                try Expect.equal(star.status, .notModified, "cache.conditional.star")

                let immutable = try await request(router, "/assets/site.0a1b2c3d.css", headers: ["If-None-Match": etag])
                try Expect.equal(immutable.status, .notModified, "cache.conditional.same-bytes-same-tag")
                try Expect.equal(immutable.headers["Cache-Control"], "public, max-age=31536000, immutable", "cache.conditional.immutable-cache-control")
            }

            Test("HEAD gets GET's headers without a body") {
                let router = Self.router(publicPolicy)
                let get = try await request(router, "/")
                let head = try await request(router, "/", method: .head)

                try Expect.equal(head.status, .ok, "cache.head.status")
                try Expect.true(head.bodyData.isEmpty, "cache.head.no-body")
                try Expect.equal(head.headers["ETag"], get.headers["ETag"], "cache.head.etag")
                try Expect.equal(head.headers["Cache-Control"], get.headers["Cache-Control"], "cache.head.cache-control")
                try Expect.equal(head.headers["Content-Type"], get.headers["Content-Type"], "cache.head.content-type")
                try Expect.equal(head.headers["Content-Length"], "\(get.bodyData.count)", "cache.head.content-length")

                let conditional = try await request(router, "/", method: .head, headers: ["If-None-Match": get.headers["ETag"] ?? ""])
                try Expect.equal(conditional.status, .notModified, "cache.head.conditional")
                try Expect.equal(conditional.headers["Content-Length"], "\(get.bodyData.count)", "cache.head.conditional-length")

                let redirect = try await request(router, "/guide", method: .head)
                try Expect.equal(redirect.status, .movedPermanently, "cache.head.redirect")
                try Expect.equal(redirect.headers["Cache-Control"], "public, max-age=60", "cache.head.redirect-cache-control")
            }

            Test("ETags are stable for the same bytes and differ for others") {
                let first = try await request(Self.router(publicPolicy, site: sampleSite()), "/assets/site.css").headers["ETag"]
                let second = try await request(Self.router(publicPolicy, site: sampleSite()), "/assets/site.css").headers["ETag"]
                let changed = try await request(Self.router(publicPolicy, site: sampleSite(css: "p { color: red; }")), "/assets/site.css").headers["ETag"]

                try Expect.notNil(first, "cache.etag.present")
                try Expect.equal(first, second, "cache.etag.stable")
                try Expect.true(first != changed, "cache.etag.changes")

                // fixed value: FNV-1a 64 is the same in every process and on every machine
                try Expect.equal(WebEntityTag(data: Data()).value, "\"cbf29ce484222325-0\"", "cache.etag.empty")
                try Expect.equal(WebEntityTag(data: Data("a".utf8)).value, "\"af63dc4c8601ec8c-1\"", "cache.etag.known")
            }
        }
    }
}
