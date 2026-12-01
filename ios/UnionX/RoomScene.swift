import CoreGraphics
import Foundation

struct RoomCollision {
    let width: Int
    let height: Int
    private let stride: Int
    private let bitmap: Data

    init(_ bytes: Data) throws {
        guard bytes.starts(with: [67, 76, 83, 0]), bytes.count >= 16 else {
            throw ResourceError.unsupported("expected a CLS bitmap header")
        }
        let width = try bytes.dword(4), height = try bytes.dword(8), stride = try bytes.dword(12)
        guard (1...8192).contains(width), (1...8192).contains(height),
              stride >= (width + 7) / 8, stride <= 8192, stride * height == bytes.count - 16 else {
            throw ResourceError.unsupported("invalid CLS dimensions or row stride")
        }
        self.width = width
        self.height = height
        self.stride = stride
        bitmap = Data(bytes.dropFirst(16))
    }

    func walkable(x: Int, y: Int) -> Bool? {
        guard (0..<width).contains(x), (0..<height).contains(y) else { return nil }
        return bitmap[y * stride + x / 8] & (0x80 >> (x % 8)) == 0
    }
}

struct RoomJumps {
    struct Segment {
        let cell: Int32
        let start: CGPoint
        let end: CGPoint
        let height: Int32
    }
    let segments: [Segment]

    init(_ bytes: Data) throws {
        guard bytes.starts(with: [74, 77, 80, 0]), bytes.count >= 16 else {
            throw ResourceError.unsupported("expected a JMP header")
        }
        let count = try bytes.dword(4)
        guard count <= (bytes.count - 16) / 8, try bytes.dword(8) == 0, try bytes.dword(12) == 0 else {
            throw ResourceError.unsupported("invalid JMP group count or reserved fields")
        }
        func signed(_ offset: Int) throws -> Int32 { try Int32(bitPattern: UInt32(bytes.dword(offset))) }
        var cursor = 16
        var result: [Segment] = []
        for _ in 0..<count {
            let cell = try signed(cursor)
            let n = try bytes.dword(cursor + 4)
            cursor += 8
            guard n <= (bytes.count - cursor) / 20 else { throw ResourceError.unsupported("truncated JMP group") }
            for _ in 0..<n {
                result.append(try Segment(
                    cell: cell, start: CGPoint(x: Int(signed(cursor)), y: Int(signed(cursor + 4))),
                    end: CGPoint(x: Int(signed(cursor + 8)), y: Int(signed(cursor + 12))),
                    height: signed(cursor + 16)))
                cursor += 20
            }
        }
        guard cursor == bytes.count else { throw ResourceError.unsupported("unexpected trailing JMP data") }
        segments = result
    }
}

struct RoomScene {
    struct Layer {
        let frame: CGRect
        let tiles: [CGImage]
        let columns: Int
        let tileSize: Int?
    }
    struct Animation {
        let path: String
        let position: CGPoint
    }
    let width: Int
    let height: Int
    let layers: [Layer]
    let animations: [Animation]
    let collision: RoomCollision?
    let jumps: RoomJumps?
    let diagnostics: [String]

    init(library: ResourceLibrary, path: String, bytes: Data) throws {
        let info = try RoomBase(bytes)
        width = info.width
        height = info.height
        let prefix = path.hasPrefix("map/") ? "" :
            path.range(of: "/map/", options: .backwards).map { String(path[...$0.lowerBound]) } ?? ""
        let tiled = try bytes.word(10), images = try bytes.word(12), objects = try bytes.word(14)
        guard tiled + images + objects <= 128,
              bytes.count >= 40 + 60 * tiled + 52 * (images + objects) else {
            throw ResourceError.unsupported("truncated BMI layer table")
        }
        func name(_ offset: Int) throws -> String {
            let field = bytes[offset..<offset + 16].prefix { $0 != 0 }
            guard let result = String(bytes: field, encoding: .ascii), !result.isEmpty,
                  result.range(of: "^[A-Za-z0-9_]+$", options: .regularExpression) != nil
            else { throw ResourceError.unsupported("invalid BMI dependency name") }
            return result
        }
        func dimension(_ offset: Int) throws -> Int {
            let value = try bytes.dword(offset)
            guard (1...4096).contains(value) else { throw ResourceError.unsupported("invalid BMI layer dimension") }
            return value
        }
        func position(_ offset: Int) throws -> Int { try Int(Int32(bitPattern: UInt32(bytes.dword(offset)))) }
        var warnings: [String] = []
        var resolved = [Layer(frame: CGRect(x: 0, y: 0, width: info.width, height: info.height),
                              tiles: try library.room(path, info: info), columns: info.columns, tileSize: 256)]
        var budget = 160 - info.tiles.count
        for i in 0..<tiled {
            let offset = 40 + i * 60
            do {
                let room = try name(offset), layer = try name(offset + 16)
                let w = try dimension(offset + 32), h = try dimension(offset + 36)
                let rect = try CGRect(x: position(offset + 40), y: position(offset + 44), width: w, height: h)
                let columns = (w + 255) / 256, count = columns * ((h + 255) / 256)
                guard count <= budget else { throw ResourceError.unsupported("BMI tile budget exceeded") }
                let basename = room + "_" + layer
                let tiles = try (1...count).map { i in
                    try library.roomTile(prefix + "map/\(room)/\(basename)/\(basename)_\(String(format: "%03d", i)).png")
                }
                budget -= count
                resolved.append(Layer(frame: rect, tiles: tiles, columns: columns, tileSize: 256))
            } catch { warnings.append("Tiled layer \(i + 1): \(error.localizedDescription)") }
        }
        for i in 0..<images {
            let offset = 40 + tiled * 60 + i * 52
            do {
                let room = try name(offset), layer = try name(offset + 16)
                let w = try dimension(offset + 32), h = try dimension(offset + 36)
                let rect = try CGRect(x: position(offset + 40), y: position(offset + 44), width: w, height: h)
                let file = prefix + "map/\(room)/\(room)_\(layer).png"
                let image = try ResourceImage.read(library.data(file))
                let cost = ((image.width + 255) / 256) * ((image.height + 255) / 256)
                guard cost <= budget else { throw ResourceError.unsupported("BMI texture budget exceeded") }
                budget -= cost
                resolved.append(Layer(frame: rect, tiles: [image], columns: 1, tileSize: nil))
            } catch { warnings.append("Image layer \(i + 1): \(error.localizedDescription)") }
        }
        var animations: [Animation] = []
        for i in 0..<objects {
            let offset = 40 + tiled * 60 + images * 52 + i * 52
            do {
                let object = try name(offset)
                let file = prefix + "lwf/map/\(object)/\(object).lwf"
                guard library.contains(file) else { throw ResourceError.missing(file) }
                animations.append(try Animation(path: file,
                                                position: CGPoint(x: position(offset + 32), y: position(offset + 36))))
            } catch { warnings.append("Object \(i + 1): \(error.localizedDescription)") }
        }
        layers = resolved
        self.animations = animations
        let stem = path.hasSuffix("_info.bin") ? String(path.dropLast(9)) : path
        func companion<T>(_ suffix: String, _ parse: (Data) throws -> T) -> T? {
            do { return try parse(library.data(stem + suffix)) }
            catch { warnings.append("\(suffix): \(error.localizedDescription)"); return nil }
        }
        collision = companion("_cls.bin", RoomCollision.init)
        jumps = companion("_jmp.bin", RoomJumps.init)
        if library.contains(stem + "_chp.bin") {
            warnings.append("CHP located. Its full grid binary layout is unverified.")
        } else {
            warnings.append("Missing \(stem)_chp.bin.")
        }
        diagnostics = warnings
    }
}
