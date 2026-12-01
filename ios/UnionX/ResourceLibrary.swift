import CoreGraphics
import Foundation

final class ResourceLibrary {
    private let directory: URL?
    private let archive: ResourceZIP?
    private let selected: URL
    private let hasAccess: Bool
    let names: [String]
    private let paths: Set<String>

    init(_ url: URL) throws {
        let access = url.startAccessingSecurityScopedResource()
        do {
            let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .isRegularFileKey]
            let properties = try url.resourceValues(forKeys: keys)
            guard properties.isSymbolicLink != true else { throw ResourceError.invalid }
            if properties.isDirectory == true {
                let root = url.resolvingSymlinksInPath().standardizedFileURL
                let rootPath = root.path + "/"
                var enumerationError: Error?
                guard let iterator = FileManager.default.enumerator(
                    at: root, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles],
                    errorHandler: { _, error in enumerationError = error; return false }
                ) else { throw ResourceError.invalid }
                var found: [String] = []
                var visited = 0
                for case let file as URL in iterator {
                    visited += 1
                    guard visited <= 100_000 else { throw ResourceError.unsupported("directory exceeds 100,000 entries") }
                    let values = try file.resourceValues(forKeys: keys)
                    if values.isSymbolicLink == true { iterator.skipDescendants(); continue }
                    guard values.isRegularFile == true, file.path.hasPrefix(rootPath) else { continue }
                    found.append(String(file.path.dropFirst(rootPath.count)))
                }
                if let enumerationError { throw enumerationError }
                names = found.sorted()
                directory = root
                archive = nil
            } else {
                let fileSize = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                guard (1...67_108_864).contains(fileSize) else { throw ResourceError.invalid }
                let bytes = try Data(contentsOf: url, options: .mappedIfSafe)
                if bytes.starts(with: [0x50, 0x4b, 3, 4]) || bytes.starts(with: [0x50, 0x4b, 5, 6]) {
                    let zip = try ResourceZIP(bytes)
                    archive = zip
                    names = zip.names
                } else {
                    archive = nil
                    names = [url.lastPathComponent]
                }
                directory = nil
            }
            paths = Set(names)
            selected = url
            hasAccess = access
        } catch {
            if access { url.stopAccessingSecurityScopedResource() }
            throw error
        }
    }

    deinit { if hasAccess { selected.stopAccessingSecurityScopedResource() } }

    func contains(_ name: String) -> Bool { paths.contains(name) }

    func data(_ name: String) throws -> Data {
        guard paths.contains(name) else { throw ResourceError.missing(name) }
        if let archive { return try archive.read(name) }
        let url: URL
        if let directory {
            url = directory.appendingPathComponent(name).resolvingSymlinksInPath().standardizedFileURL
            guard url.path.hasPrefix(directory.path + "/") else { throw ResourceError.invalid }
        } else { url = selected }
        let size = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard size.isRegularFile == true, let count = size.fileSize, (1...20_000_000).contains(count) else {
            throw ResourceError.invalid
        }
        return try Data(contentsOf: url, options: .mappedIfSafe)
    }

    func room(_ path: String, info: RoomBase) throws -> [CGImage] {
        let prefix = path.hasPrefix("map/") ? "" :
            path.range(of: "/map/", options: .backwards).map { String(path[...$0.lowerBound]) } ?? ""
        return try info.tiles.map { name in
            let full = prefix + name
            do {
                return try roomTile(full)
            } catch {
                throw ResourceError.unsupported("\(full): \(error.localizedDescription)")
            }
        }
    }

    func roomTile(_ full: String) throws -> CGImage {
        let bytes = try data(full)
        let tile = try ResourceImage.read(bytes)
        if tile.width == 256 && tile.height == 256 { return tile }
        // Upstream documents a one-pixel transparent palette record in otherwise 256-pixel tile sets.
        if tile.width == 1, tile.height == 1, bytes.starts(with: [0x89, 0x42, 0x54, 0x46]),
           bytes[16] == 1, let pixels = tile.dataProvider?.data, (pixels as Data).prefix(4).allSatisfy({ $0 == 0 }) {
            return tile
        }
        throw ResourceError.unsupported("expected 256×256 room tile or transparent BTF placeholder")
    }

    func atlas(_ path: String, bytes: Data) throws -> [AtlasFrame] {
        guard let plist = try PropertyListSerialization.propertyList(from: bytes, format: nil) as? [String: Any],
              let metadata = plist["metadata"] as? [String: Any],
              let format = metadata["format"] as? Int, format == 2,
              let texture = metadata["realTextureFileName"] as? String ?? metadata["textureFileName"] as? String,
              !texture.isEmpty, !texture.contains("/"), !texture.contains("\\"), texture != ".", texture != "..",
              let definitions = plist["frames"] as? [String: [String: Any]], (1...512).contains(definitions.count)
        else { throw ResourceError.unsupported("expected Cocos2d plist atlas format 2 with a sibling texture") }
        let prefix = path.lastIndex(of: "/").map { String(path[...$0]) } ?? ""
        let image = try ResourceImage.read(data(prefix + texture))
        return try definitions.keys.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map { name in
            guard let definition = definitions[name], let frame = definition["frame"] as? String,
                  let rotated = definition["rotated"] as? Bool, !rotated else {
                throw ResourceError.unsupported("rotated or malformed atlas frame \(name)")
            }
            let fields = frame.split(whereSeparator: { !"-0123456789".contains($0) }).compactMap { Int($0) }
            guard fields.count == 4, fields[0] >= 0, fields[1] >= 0,
                  fields[2] > 0, fields[3] > 0, fields[2] <= image.width, fields[3] <= image.height,
                  fields[0] <= image.width - fields[2], fields[1] <= image.height - fields[3],
                  let crop = image.cropping(to: CGRect(x: fields[0], y: fields[1], width: fields[2], height: fields[3]))
            else { throw ResourceError.unsupported("invalid atlas bounds for \(name)") }
            return AtlasFrame(id: name, image: crop)
        }
    }
}

struct AtlasFrame: Identifiable {
    let id: String
    let image: CGImage
}
