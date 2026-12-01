import Foundation

private enum TestError: Error { case failed(String) }

private func expect(_ condition: @autoclosure () -> Bool, _ description: String) throws {
    guard condition() else { throw TestError.failed(description) }
}

@main
struct OfflineTests {
    static func main() throws {
        let quest = OfflineQuest.lantern
        try expect(quest.valid, "bundled map validation")
        var run = OfflineRun(quest: quest)
        run.step(to: Cell(x: 0, y: 9))
        try expect(run.position == quest.start, "wall collision")
        run.step(to: quest.exit)
        try expect(run.position == quest.start, "no teleport")
        for cell in quest.route(from: run.position, to: quest.enemies[0].cell) { run.step(to: cell) }
        try expect(run.phase == .combat, "enemy contact")
        run.strike(with: .tide)
        try expect(run.enemyHP == 10 && run.hp == 21, "weak medal and counterattack")
        while run.phase == .combat { run.strike(with: .ember) }
        try expect(run.cleared.contains("moth"), "first encounter completion")
        for cell in quest.route(from: run.position, to: quest.enemies[1].cell) { run.step(to: cell) }
        try expect(run.phase == .combat, "second enemy contact")
        while run.phase == .combat { run.strike(with: .tide) }
        for cell in quest.route(from: run.position, to: quest.exit) { run.step(to: cell) }
        try expect(run.phase == .complete, "finish the quest")

        var loss = OfflineRun(quest: quest)
        for cell in quest.route(from: loss.position, to: quest.enemies[0].cell) { loss.step(to: cell) }
        while loss.phase == .combat { loss.strike(with: .ember) }
        for cell in quest.route(from: loss.position, to: quest.enemies[1].cell) { loss.step(to: cell) }
        while loss.phase == .combat { loss.strike(with: .thorn) }
        try expect(loss.phase == .defeated, "poor medal choices can defeat the player")

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = OfflineSave(url: folder.appendingPathComponent("offline-progress.json"))
        var progress = try store.read()
        progress.claim(loss)
        progress.claim(run)
        try store.write(progress)
        progress = try store.read()
        progress.claim(run)
        try expect(progress.stars == 30 && progress.cleared == [quest.id], "persisted idempotent reward")

        let imported = OfflineQuest(id: "fixture-quest", title: "Synthetic Bridge", rows: quest.rows,
                                    start: quest.start, exit: quest.exit, enemies: quest.enemies, reward: 5)
        let file = folder.appendingPathComponent("renamed.bin")
        try JSONEncoder().encode(ContentPack(format: "unionx-quest-v1", quest: imported, portraitPNG: nil)).write(to: file)
        let pack = try ContentPack.read(file)
        try expect(pack.quest.id == imported.id, "content detection independent of extension")
        try JSONEncoder().encode(ContentPack(format: "unionx-quest-v1", quest: imported, portraitPNG: Data([1]))).write(to: file)
        do {
            _ = try ContentPack.read(file)
            throw TestError.failed("invalid image accepted")
        } catch PackError.invalid {}
        print("Offline checks passed: movement, encounters, medal combat, completion, saving, content detection.")
    }
}
