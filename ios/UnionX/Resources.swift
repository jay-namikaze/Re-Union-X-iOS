import Compression
import CoreGraphics
import Foundation
import ImageIO

enum ResourceError: LocalizedError {
    case invalid, unsupported(String), missing(String)
    var errorDescription: String? {
        switch self {
        case .invalid: return "The resource is malformed or exceeds the viewer limits."
        case .unsupported(let format): return "Unsupported resource format: \(format)."
        case .missing(let name): return "Required resource missing: \(name)."
        }
    }
}

extension Data {
    func word(_ i: Int) throws -> Int {
        guard i >= 0, i <= count - 2 else { throw ResourceError.invalid }
        return Int(self[i]) | Int(self[i + 1]) << 8
    }
    func dword(_ i: Int) throws -> Int { try word(i) | word(i + 2) << 16 }
}

enum ResourceImage {
    static func read(_ bytes: Data) throws -> CGImage {
        if bytes.starts(with: [0x89, 0x42, 0x54, 0x46]) {
            return try btf(bytes)
        }
        guard bytes.starts(with: [0x89, 0x50, 0x4e, 0x47, 13, 10, 26, 10]) else {
            throw ResourceError.unsupported("expected PNG or BTF")
        }
        guard let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              (1...4096).contains(width), (1...4096).contains(height),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw ResourceError.invalid }
        return image
    }

    static func btf(_ bytes: Data) throws -> CGImage {
        guard bytes.count >= 38, bytes.starts(with: [0x89, 0x42, 0x54, 0x46]) else { throw ResourceError.invalid }
        let kind = bytes[16]
        guard [1, 8, 9].contains(kind) else { throw ResourceError.unsupported("BTF type \(kind)") }
        guard bytes[17] != 4 else { throw ResourceError.unsupported("half-resolution BTF") }
        let x = try bytes.word(26), y = try bytes.word(28)
        let w = try bytes.word(30), h = try bytes.word(32)
        let declaredWidth = try bytes.word(22), declaredHeight = try bytes.word(24)
        let width = declaredWidth == 0 || declaredHeight == 0 ? w : declaredWidth
        let height = declaredWidth == 0 || declaredHeight == 0 ? h : declaredHeight
        guard (1...4096).contains(width), (1...4096).contains(height),
              w > 0, h > 0, x + w <= width, y + h <= height else { throw ResourceError.invalid }
        let colors = kind == 8 ? 0 : try bytes.word(34)
        guard kind == 8 || (1...256).contains(colors) else { throw ResourceError.invalid }
        let offset = kind == 8 ? 38 : 40
        let expected = kind == 8 ? w * h * 4 : colors * 4 + w * h
        guard bytes.count >= offset else { throw ResourceError.invalid }
        let payload = Data(bytes.dropFirst(offset))
        let raw = kind == 1 ? payload : try inflateZlib(payload, size: expected)
        guard raw.count >= expected else { throw ResourceError.invalid }
        var canvas = Data(count: width * height * 4)
        if kind == 8 {
            for row in 0..<h {
                let destination = ((row + y) * width + x) * 4
                let origin = row * w * 4
                canvas.replaceSubrange(destination..<destination + w * 4, with: raw[origin..<origin + w * 4])
            }
        } else {
            for row in 0..<h {
                for col in 0..<w {
                    let index = Int(raw[colors * 4 + row * w + col])
                    guard index < colors else { continue }
                    let destination = ((row + y) * width + x + col) * 4
                    canvas[destination] = raw[index * 4]
                    canvas[destination + 1] = raw[index * 4 + 1]
                    canvas[destination + 2] = raw[index * 4 + 2]
                    canvas[destination + 3] = raw[index * 4 + 3]
                }
            }
        }
        guard let provider = CGDataProvider(data: canvas as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: [.byteOrder32Big, CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)],
                                  provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { throw ResourceError.invalid }
        return image
    }

    private static func inflateZlib(_ bytes: Data, size: Int) throws -> Data {
        guard bytes.count > 6, bytes[0] & 15 == 8, bytes[0] >> 4 <= 7, bytes[1] & 32 == 0,
              (Int(bytes[0]) * 256 + Int(bytes[1])) % 31 == 0 else { throw ResourceError.invalid }
        let result = try inflate(Data(bytes[2..<bytes.count - 4]), size: size)
        var a = 1, b = 0
        for value in result {
            a = (a + Int(value)) % 65521
            b = (b + a) % 65521
        }
        let checksum = bytes.suffix(4).reduce(0) { ($0 << 8) | Int($1) }
        guard checksum == (b << 16 | a) else { throw ResourceError.invalid }
        return result
    }

    static func inflate(_ input: Data, size: Int) throws -> Data {
        guard !input.isEmpty, size > 0, size <= 67_108_864 else { throw ResourceError.invalid }
        var result = Data(count: size + 1)
        let count = result.withUnsafeMutableBytes { target in
            input.withUnsafeBytes { source in
                compression_decode_buffer(target.bindMemory(to: UInt8.self).baseAddress!, size + 1,
                                          source.bindMemory(to: UInt8.self).baseAddress!, input.count, nil, COMPRESSION_ZLIB)
            }
        }
        guard count == size else { throw ResourceError.invalid }
        result.count = size
        return result
    }
}

struct RoomBase {
    let alias: String
    let width: Int
    let height: Int
    let extraLayers: Int
    let columns: Int
    let tiles: [String]

    init(_ bytes: Data) throws {
        guard bytes.starts(with: [0x42, 0x4d, 0x49, 0]), bytes.count >= 40 else { throw ResourceError.invalid }
        let name = bytes[16..<32].prefix { $0 != 0 }
        guard let alias = String(bytes: name, encoding: .ascii),
              alias.range(of: "^[A-Za-z0-9_]+$", options: .regularExpression) != nil else { throw ResourceError.invalid }
        self.alias = alias
        width = try bytes.dword(32)
        height = try bytes.dword(36)
        extraLayers = try bytes.word(10) + bytes.word(12) + bytes.word(14)
        guard (1...4096).contains(width), (1...4096).contains(height) else { throw ResourceError.invalid }
        columns = (width + 255) / 256
        let total = columns * ((height + 255) / 256)
        guard total <= 128 else { throw ResourceError.invalid }
        tiles = (1...total).map { "map/\(alias)/\(alias)_base1/\(alias)_base1_\(String(format: "%03d", $0)).png" }
    }
}

struct ResourceZIP {
    private struct Entry { let offset: Int; let method: Int; let compressed: Int; let size: Int; let crc: Int }
    private let bytes: Data
    private let entries: [String: Entry]

    init(_ bytes: Data) throws {
        guard bytes.count >= 22, bytes.count <= 67_108_864 else { throw ResourceError.invalid }
        let lower = max(0, bytes.count - 65_557)
        guard let end = try (lower...bytes.count - 22).reversed().first(where: {
            try bytes.dword($0) == 0x06054b50 && $0 + 22 + bytes.word($0 + 20) == bytes.count
        }) else { throw ResourceError.invalid }
        let count = try bytes.word(end + 10)
        let size = try bytes.dword(end + 12)
        var cursor = try bytes.dword(end + 16)
        guard try bytes.word(end + 4) == 0, try bytes.word(end + 6) == 0, try bytes.word(end + 8) == count,
              count <= 4096, cursor + size == end else { throw ResourceError.unsupported("ZIP64, segmented or oversized ZIP") }
        var result: [String: Entry] = [:]
        for _ in 0..<count {
            guard cursor <= end - 46, try bytes.dword(cursor) == 0x02014b50 else { throw ResourceError.invalid }
            let flags = try bytes.word(cursor + 8)
            let method = try bytes.word(cursor + 10)
            let crc = try bytes.dword(cursor + 16)
            let compressed = try bytes.dword(cursor + 20)
            let expanded = try bytes.dword(cursor + 24)
            let nameLength = try bytes.word(cursor + 28)
            let next = try cursor + 46 + nameLength + bytes.word(cursor + 30) + bytes.word(cursor + 32)
            let offset = try bytes.dword(cursor + 42)
            guard next <= end, flags & 1 == 0, [0, 8].contains(method) else {
                throw ResourceError.unsupported("encrypted ZIP or unsupported compression")
            }
            guard let name = String(data: bytes[cursor + 46..<cursor + 46 + nameLength], encoding: .utf8)
            else { throw ResourceError.unsupported("ZIP name encoding") }
            if !name.hasSuffix("/") {
                let parts = name.split(separator: "/", omittingEmptySubsequences: false)
                guard !parts.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." }),
                      !name.contains("\\"), !name.contains("\0"), result[name] == nil else { throw ResourceError.invalid }
                result[name] = Entry(offset: offset, method: method, compressed: compressed, size: expanded, crc: crc)
            }
            cursor = next
        }
        guard cursor == end else { throw ResourceError.invalid }
        self.bytes = bytes
        entries = result
    }

    var names: [String] { entries.keys.sorted() }

    func read(_ name: String) throws -> Data {
        guard let entry = entries[name] else { throw ResourceError.missing(name) }
        let o = entry.offset
        guard entry.size <= 20_000_000, try bytes.dword(o) == 0x04034b50,
              try bytes.word(o + 8) == entry.method else { throw ResourceError.invalid }
        let start = try o + 30 + bytes.word(o + 26) + bytes.word(o + 28)
        guard start <= bytes.count, entry.compressed <= bytes.count - start else { throw ResourceError.invalid }
        let payload = Data(bytes[start..<start + entry.compressed])
        let result = entry.method == 0 ? payload : try ResourceImage.inflate(payload, size: entry.size)
        guard result.count == entry.size, Self.crc32(result) == entry.crc else { throw ResourceError.invalid }
        return result
    }

    private static let crcTable: [UInt32] = (0..<256).map { value in
        var value = UInt32(value)
        for _ in 0..<8 { value = value & 1 == 0 ? value >> 1 : (value >> 1) ^ 0xedb88320 }
        return value
    }

    private static func crc32(_ data: Data) -> Int {
        var crc: UInt32 = 0xffffffff
        for byte in data { crc = (crc >> 8) ^ crcTable[Int((crc ^ UInt32(byte)) & 255)] }
        return Int(crc ^ 0xffffffff)
    }
}
