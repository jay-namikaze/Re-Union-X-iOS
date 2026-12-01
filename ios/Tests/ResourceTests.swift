import Foundation

private enum TestFailure: Error { case failed(String) }

@main
struct ResourceTests {
    static func main() throws {
        let root = URL(fileURLWithPath: CommandLine.arguments[1])
        for (filename, prefix) in [("resources", ""), ("resources.zip", "bundle/")] {
            let library = try ResourceLibrary(root.appendingPathComponent(filename))
            let roomPath = prefix + "map/FIXTURE/room_info.bin"
            let info = try RoomBase(library.data(roomPath))
            let tiles = try library.room(roomPath, info: info)
            guard info.width == 600, info.columns == 3, tiles.count == 3,
                  tiles.prefix(2).allSatisfy({ $0.width == 256 && $0.height == 256 }),
                  tiles[2].width == 1, tiles[2].height == 1
            else { throw TestFailure.failed("BTF tile dimensions or BMI dependency resolution") }
            for tile in tiles.prefix(2) {
                guard let data = tile.dataProvider?.data,
                      Data(data as Data).prefix(4).elementsEqual([24, 40, 50, 255])
                else { throw TestFailure.failed("BTF RGBA or palette bytes") }
            }
            let scene = try RoomScene(library: library, path: roomPath, bytes: library.data(roomPath))
            guard scene.layers.count == 2, scene.layers[1].frame.origin.y == -2,
                  scene.collision?.walkable(x: 0, y: 0) == false,
                  scene.collision?.walkable(x: 1, y: 0) == true,
                  scene.jumps?.segments.first?.height == 5
            else { throw TestFailure.failed("BMI layer, CLS bitmap or JMP parsing") }
            let atlasPath = prefix + "sprite.plist"
            let frames = try library.atlas(atlasPath, bytes: library.data(atlasPath))
            guard frames.map(\.id) == ["frame_1", "frame_2"], frames[0].image.width == 1
            else { throw TestFailure.failed("atlas frames") }
        }
        do {
            _ = try ResourceImage.btf(Data([0x89, 0x42, 0x54, 0x46]))
            throw TestFailure.failed("truncated BTF was accepted")
        } catch ResourceError.invalid {}
        print("Synthetic directory, ZIP, BTF types 1/8/9, BMI base tiles and atlas frames passed.")
    }
}
