import Foundation
import HTTP
import Server
import ServerWeb
import TestFlows

enum ServerWebPackTestSuite {
    static func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("serverweb-pack-\(UUID().uuidString)")
    }

    static let site = WebSite(
        assets: [
            WebAsset(path: "/index.html", contents: "<p>hé</p>"),
            WebAsset(path: "/guide/index.html", contents: "<p>guide</p>"),
            WebAsset(path: "/empty.txt", contents: ""),
            WebAsset(path: "/font.woff2", data: Data((0..<200_000).map { UInt8(truncatingIfNeeded: $0 &* 31) })),
            WebAsset(path: "/site.0a1b.css", data: Data("p {}".utf8), isContentAddressed: true),
        ]
    )

    static var testSuite: TestSuite {
        TestSuite(
            "serverweb.pack",
            title: "Sites served from a packed file"
        ) {
            Test("a packed site answers like the built one, conditional requests included") {
                let folder = Self.folder()
                defer { try? FileManager.default.removeItem(at: folder) }
                let store = WebSitePackStore(directory: folder, fingerprint: "a")
                let packed = try store.store(Self.site, host: "example.com")
                try Expect.equal(packed.assets, Self.site.assets, "pack.assets")

                let policy = WebCachePolicy.public(isImmutable: \.isContentAddressed)
                let built = Router(routes: ServerWeb.site(Self.site, cache: policy))
                let served = Router(routes: ServerWeb.site(packed, cache: policy))
                // removed while served: the mapping stays
                try FileManager.default.removeItem(at: folder)

                for path in ["/", "/guide/", "/guide", "/empty.txt", "/font.woff2", "/site.0a1b.css", "/nothing"] {
                    for tag in [nil, "*"] {
                        let headers = tag.map { ["If-None-Match": $0] } ?? [:]
                        let a = await built.route(try HTTPRequest(method: .get, target: path, headers: headers))
                        let b = await served.route(try HTTPRequest(method: .get, target: path, headers: headers))
                        try Expect.equal(b.status, a.status, "pack.status \(path)")
                        try Expect.equal(b.bodyData, a.bodyData, "pack.body \(path)")
                        for name in ["ETag", "Cache-Control", "Content-Type", "Location"] {
                            try Expect.equal(b.headers[name], a.headers[name], "pack.\(name) \(path)")
                        }
                    }
                }
            }

            Test("a request path never reaches the file system") {
                let folder = Self.folder()
                defer { try? FileManager.default.removeItem(at: folder) }
                let store = WebSitePackStore(directory: folder, fingerprint: "a")
                let router = Router(routes: ServerWeb.site(try store.store(Self.site, host: "example.com")))
                try Data("secret".utf8).write(to: folder.appendingPathComponent("secret.txt"))

                for path in ["/../secret.txt", "/%2e%2e/secret.txt", "/guide/../../secret.txt", "/a/example.com.pack", "/example.com.pack"] {
                    // refused by the request parser or by the router
                    guard let request = try? HTTPRequest(method: .get, target: path) else { continue }
                    let response = await router.route(request)
                    try Expect.false(response.status == .ok, "pack.traversal \(path)")
                    try Expect.false(String(decoding: response.bodyData, as: UTF8.self).contains("secret\n"), "pack.traversal.body \(path)")
                }
            }

            Test("a pack that is missing, cut short or foreign is not served") {
                let folder = Self.folder()
                defer { try? FileManager.default.removeItem(at: folder) }
                let store = WebSitePackStore(directory: folder, fingerprint: "a")
                try Expect.true(store.open("example.com") == nil, "pack.missing")

                _ = try store.store(Self.site, host: "example.com")
                let file = folder.appendingPathComponent("a/example.com.pack")
                let whole = try Data(contentsOf: file)
                try Expect.true(store.open("example.com") != nil, "pack.whole")

                try whole.dropLast(1).write(to: file)
                try Expect.true(store.open("example.com") == nil, "pack.cut")
                try whole.prefix(10).write(to: file)
                try Expect.true(store.open("example.com") == nil, "pack.header-cut")
                try Data(repeating: 7, count: whole.count).write(to: file)
                try Expect.true(store.open("example.com") == nil, "pack.foreign")

                // and is written over
                try Expect.equal(try store.store(Self.site, host: "example.com").assets, Self.site.assets, "pack.rewritten")
                try Expect.equal(
                    try FileManager.default.contentsOfDirectory(atPath: file.deletingLastPathComponent().path),
                    ["example.com.pack"],
                    "pack.no-leftovers"
                )
            }

            Test("pruning keeps this build and the one before") {
                let folder = Self.folder()
                defer { try? FileManager.default.removeItem(at: folder) }
                for (age, name) in ["c", "b", "a"].enumerated() {
                    _ = try WebSitePackStore(directory: folder, fingerprint: name).store(Self.site, host: "example.com")
                    try FileManager.default.setAttributes(
                        [.modificationDate: Date(timeIntervalSinceNow: Double(-100 * (3 - age)))],
                        ofItemAtPath: folder.appendingPathComponent(name).path
                    )
                }
                try WebSitePackStore(directory: folder, fingerprint: "a").prune()
                try Expect.equal(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted(), ["a", "b"], "pack.prune")
            }

            Test("the fingerprint follows files and values") {
                let folder = Self.folder()
                defer { try? FileManager.default.removeItem(at: folder) }
                try FileManager.default.createDirectory(at: folder.appendingPathComponent("css"), withIntermediateDirectories: true)
                let file = folder.appendingPathComponent("css/site.css")
                try Data("a".utf8).write(to: file)

                func fingerprint(_ setting: String = "x") throws -> String {
                    var print = WebSiteFingerprint()
                    print.add("setting", setting)
                    try print.add(contentsOf: folder)
                    try print.add(contentsOf: folder.appendingPathComponent("absent"))
                    return print.value
                }

                let first = try fingerprint()
                try Expect.equal(try fingerprint(), first, "fingerprint.stable")
                try Expect.false(try fingerprint("y") == first, "fingerprint.setting")
                try Data("ab".utf8).write(to: file)
                let changed = try fingerprint()
                try Expect.false(changed == first, "fingerprint.file")
                try Data().write(to: folder.appendingPathComponent("new.js"))
                try Expect.false(try fingerprint() == changed, "fingerprint.new-file")
            }
        }
    }
}
