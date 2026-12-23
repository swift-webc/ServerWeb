import Foundation

/// A strong `ETag` from an asset's bytes: 64-bit FNV-1a and the length, both
/// hex, quoted (`"<hash>-<length>"`). The same bytes give the same tag in
/// every process and on every machine.
public struct WebEntityTag: Sendable, Hashable, CustomStringConvertible {
    /// The opaque tag without quotes.
    public let opaque: String

    init(
        opaque: String
    ) {
        self.opaque = opaque
    }

    public init(
        data: Data
    ) {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325

        data.withUnsafeBytes { bytes in
            for byte in bytes {
                hash ^= UInt64(byte)
                hash &*= 0x0000_0100_0000_01b3
            }
        }

        self.opaque = Self.hex(hash, width: 16) + "-" + String(data.count, radix: 16)
    }

    /// The header value, quoted.
    public var value: String {
        "\"" + opaque + "\""
    }

    public var description: String {
        value
    }

    /// Whether an `If-None-Match` value names this tag: `*`, or a list of
    /// (possibly weak) tags compared by their opaque part (the weak
    /// comparison GET uses, RFC 9110 §13.1.2).
    public func matches(
        ifNoneMatch field: String
    ) -> Bool {
        var rest = Substring(field)

        while true {
            rest = rest.drop(while: { $0 == " " || $0 == "\t" || $0 == "," })

            guard !rest.isEmpty else {
                return false
            }

            if rest.first == "*" {
                return true
            }

            if rest.hasPrefix("W/") {
                rest = rest.dropFirst(2)
            }

            if rest.first == "\"" {
                let body = rest.dropFirst()
                guard let close = body.firstIndex(of: "\"") else {
                    return false
                }
                if body[..<close] == opaque {
                    return true
                }
                rest = body[body.index(after: close)...]
            } else {
                // not a tag: skip to the next list member
                guard let comma = rest.firstIndex(of: ",") else {
                    return false
                }
                rest = rest[comma...]
            }
        }
    }

    private static func hex(
        _ value: UInt64,
        width: Int
    ) -> String {
        let digits = String(value, radix: 16)
        return String(repeating: "0", count: max(0, width - digits.count)) + digits
    }
}

public extension WebAsset {
    /// The asset's `ETag`: a packed asset's own, otherwise hashed from its
    /// bytes on each call, so compute it once per built site, not per request.
    var entityTag: WebEntityTag {
        packedEntityTag ?? WebEntityTag(data: data)
    }
}
