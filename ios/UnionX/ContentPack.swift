import Foundation

// A .unionpack is UTF-8 JSON. Data decodes from base64; the output path is always fixed.
struct ContentPack: Codable {
    let format: String
    let quest: OfflineQuest
    let portraitPNG: Data?

    static func read(_ url: URL) throws -> ContentPack {
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard (1...4_000_000).contains(size) else { throw PackError.invalid }
        let data = try Data(contentsOf: url)
        guard data.count <= 4_000_000, let pack = try? JSONDecoder().decode(Self.self, from: data),
              pack.format == "unionx-quest-v1", pack.quest.valid, pack.quest.id != OfflineQuest.lantern.id,
              pack.portraitPNG.map(validPNG) ?? true else { throw PackError.invalid }
        return pack
    }

    private static func validPNG(_ image: Data) -> Bool {
        let magic: [UInt8] = [137, 80, 78, 71, 13, 10, 26, 10]
        guard (33...2_000_000).contains(image.count), image.prefix(8).elementsEqual(magic) else { return false }
        let header = Array(image.prefix(24))
        guard header[12...15].elementsEqual([73, 72, 68, 82]) else { return false }
        func dimension(_ offset: Int) -> Int {
            header[offset..<offset + 4].reduce(0) { ($0 << 8) | Int($1) }
        }
        return (1...1024).contains(dimension(16)) && (1...1024).contains(dimension(20))
    }
}

enum PackError: LocalizedError {
    case invalid
    var errorDescription: String? {
        "Unsupported asset package. Choose an authorized unionx-quest-v1 content pack."
    }
}
