import Foundation
import IO

/// A finished site in one file: an index, then every asset's bytes. Opening
/// one maps the file, so the site is served without holding it: the system
/// loads what is requested and may drop it again.
///
/// Requests never name a file here. An opened pack is a `WebSite` like any
/// other, answered from its fixed route table; a route only holds a range of
/// the mapped bytes.
///
/// A pack is written under a temporary name, synchronized and renamed into
/// place, and never changed afterwards. Replacing or removing one leaves the
/// processes serving it alone.
///
///     8 bytes   "WEBPACK1"
///     8 bytes   length of the whole file, little-endian
///     8 bytes   length of the index, little-endian
///     index     JSON
///     bytes     each asset's, in index order
public enum WebSitePack {
    public enum Failure: Error, Sendable, Equatable {
        /// Not a pack, a pack of another format, cut short, or an index that
        /// points outside it.
        case damaged(String)
        case write(String)
    }

    struct Index: Codable {
        struct Asset: Codable {
            let path: String
            let contentType: String
            let entityTag: String
            let isContentAddressed: Bool
            /// From the first byte after the index.
            let offset: Int
            let length: Int
        }

        let index: String
        let assets: [Asset]
    }

    static let magic = Array("WEBPACK1".utf8)
    static let headerLength = 24

    public static func write(
        _ site: WebSite,
        to url: URL
    ) throws {
        var offset = 0
        let index = Index(
            index: site.index,
            assets: site.assets.map { asset in
                defer { offset += asset.data.count }
                return .init(
                    path: asset.path,
                    contentType: asset.contentType,
                    entityTag: asset.entityTag.opaque,
                    isContentAddressed: asset.isContentAddressed,
                    offset: offset,
                    length: asset.data.count
                )
            }
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let encoded = try encoder.encode(index)

        var head = Data(magic)
        append(UInt64(headerLength + encoded.count + offset), to: &head)
        append(UInt64(encoded.count), to: &head)
        head.append(encoded)

        let files = FileSystem.default
        try files.directory.create(url.deletingLastPathComponent())
        let partial = url
            .deletingLastPathComponent()
            .appendingPathComponent(".\(url.lastPathComponent).\(UUID().uuidString)")

        do {
            var destination = try SystemFileDestination(
                path: partial.path,
                mode: .create,
                permissions: 0o644
            )
            try drain(head, into: &destination, partial)
            for asset in site.assets {
                try drain(asset.data, into: &destination, partial)
            }
            // before the rename: after a power cut the name must not stand
            // for bytes that never reached the disk
            try destination.synchronize()
            try destination.close()

            if files.exists(url) {
                try files.replace(url, with: partial)
            } else {
                try files.move(partial, to: url)
            }
        } catch {
            try? files.remove(partial)
            throw error
        }
    }

    /// The site in the pack at `url`. Its bytes stay mapped for as long as
    /// the site, or a response made from it, is around.
    public static func open(
        _ url: URL
    ) throws -> WebSite {
        let file = try MappedFile(url)

        guard let header = file.data(in: 0..<headerLength),
              Array(header.prefix(magic.count)) == magic
        else {
            throw Failure.damaged("not a site pack")
        }
        guard number(header, at: 8) == UInt64(file.byteCount) else {
            throw Failure.damaged("the file is \(file.byteCount) bytes, the pack says \(number(header, at: 8))")
        }
        guard let indexLength = Int(exactly: number(header, at: 16)),
              indexLength <= file.byteCount - headerLength,
              let encoded = file.data(in: headerLength..<(headerLength + indexLength)),
              let index = try? JSONDecoder().decode(Index.self, from: encoded)
        else {
            throw Failure.damaged("the index doesn't read")
        }

        let start = headerLength + indexLength
        let room = file.byteCount - start

        return WebSite(
            assets: try index.assets.map { asset in
                guard asset.offset >= 0, asset.length >= 0,
                      asset.offset <= room, asset.length <= room - asset.offset,
                      let data = file.data(in: (start + asset.offset)..<(start + asset.offset + asset.length))
                else {
                    throw Failure.damaged("\(asset.path) lies outside the pack")
                }
                return WebAsset(
                    path: asset.path,
                    data: data,
                    contentType: asset.contentType,
                    isContentAddressed: asset.isContentAddressed,
                    packedEntityTag: WebEntityTag(opaque: asset.entityTag)
                )
            },
            index: index.index
        )
    }

    private static func drain(
        _ data: Data,
        into destination: inout SystemFileDestination,
        _ url: URL
    ) throws {
        try data.withUnsafeBytes { bytes in
            var rest = bytes[...]
            while !rest.isEmpty {
                guard case .bytes(let count) = try destination.drain(UnsafeRawBufferPointer(rebasing: rest)) else {
                    throw Failure.write("\(url.path) takes no more bytes")
                }
                rest = rest.dropFirst(count.value)
            }
        }
    }

    private static func append(
        _ value: UInt64,
        to data: inout Data
    ) {
        withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) }
    }

    private static func number(
        _ data: Data,
        at offset: Int
    ) -> UInt64 {
        data.dropFirst(offset).prefix(8).reversed().reduce(0) { $0 << 8 | UInt64($1) }
    }
}
