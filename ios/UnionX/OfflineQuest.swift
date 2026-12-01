import Foundation

struct Cell: Codable, Hashable {
    var x: Int
    var y: Int

    func distance(to other: Cell) -> Int { abs(x - other.x) + abs(y - other.y) }
}

struct QuestEnemy: Codable, Identifiable {
    let id: String
    let name: String
    let cell: Cell
    let health: Int
    let power: Int
    let affinity: Medal

    enum Medal: String, CaseIterable, Codable, Identifiable {
        case ember, tide, thorn
        var id: String { rawValue }
        var title: String { rawValue.capitalized }
        var icon: String {
            switch self {
            case .ember: return "flame.fill"
            case .tide: return "drop.fill"
            case .thorn: return "leaf.fill"
            }
        }
        func beats(_ other: Self) -> Bool {
            switch (self, other) {
            case (.ember, .thorn), (.thorn, .tide), (.tide, .ember): return true
            default: return false
            }
        }
        func damage(against other: Self) -> Int {
            if beats(other) { return 9 }
            return other.beats(self) ? 2 : 5
        }
    }
}

struct OfflineQuest: Codable {
    let id: String
    let title: String
    let rows: [String]
    let start: Cell
    let exit: Cell
    let enemies: [QuestEnemy]
    let reward: Int

    static let lantern = OfflineQuest(
        id: "lantern-marsh", title: "The Lantern Marsh",
        rows: [
            "#########",
            "#.......#",
            "#.###...#",
            "#...#.#.#",
            "###.#.#.#",
            "#...#...#",
            "#.###.#.#",
            "#.....#.#",
            "#.###...#",
            "#...#...#",
            "#########",
        ],
        start: Cell(x: 1, y: 9), exit: Cell(x: 7, y: 1),
        enemies: [
            QuestEnemy(id: "moth", name: "Reed Moth", cell: Cell(x: 3, y: 7), health: 12, power: 3, affinity: .thorn),
            QuestEnemy(id: "guardian", name: "Cinder Warden", cell: Cell(x: 4, y: 1), health: 16, power: 4, affinity: .ember),
        ], reward: 30)

    func walkable(_ cell: Cell) -> Bool {
        guard rows.indices.contains(cell.y), cell.x >= 0 else { return false }
        let row = Array(rows[cell.y])
        return row.indices.contains(cell.x) && row[cell.x] == "."
    }

    func route(from start: Cell, to goal: Cell) -> [Cell] {
        guard walkable(start), walkable(goal), start != goal else { return [] }
        var tail = 0
        var queue = [start]
        var previous = [start: start]
        while tail < queue.count {
            let cell = queue[tail]
            tail += 1
            for next in [Cell(x: cell.x - 1, y: cell.y), Cell(x: cell.x + 1, y: cell.y),
                         Cell(x: cell.x, y: cell.y - 1), Cell(x: cell.x, y: cell.y + 1)] {
                guard previous[next] == nil, walkable(next) else { continue }
                previous[next] = cell
                if next == goal {
                    var steps = [goal]
                    while let parent = previous[steps.last!], parent != start { steps.append(parent) }
                    return steps.reversed()
                }
                queue.append(next)
            }
        }
        return []
    }

    var valid: Bool {
        guard let width = rows.first?.count, (3...18).contains(width), (3...22).contains(rows.count),
              rows.allSatisfy({ $0.count == width && $0.allSatisfy { $0 == "." || $0 == "#" } }),
              (1...6).contains(enemies.count), Set(enemies.map(\.id)).count == enemies.count,
              Set(enemies.map(\.cell)).count == enemies.count, (1...100).contains(reward),
              !id.isEmpty, id.count <= 60, !title.isEmpty, title.count <= 60,
              start != exit, !route(from: start, to: exit).isEmpty else { return false }
        guard enemies.allSatisfy({
            !$0.id.isEmpty && !$0.name.isEmpty && $0.name.count <= 40
                && (1...12).contains($0.power) && (1...24).contains($0.health)
                && $0.cell != exit && !route(from: start, to: $0.cell).isEmpty
        }) else { return false }
        let minimumDamage = enemies.reduce(0) { $0 + (($1.health - 1) / 9) * $1.power }
        return minimumDamage < OfflineRun.maximumHP
    }
}

struct OfflineRun {
    enum Phase: Equatable { case exploring, combat, defeated, complete }
    static let maximumHP = 24
    let quest: OfflineQuest
    private(set) var position: Cell
    private(set) var phase = Phase.exploring
    private(set) var hp = OfflineRun.maximumHP
    private(set) var enemy: QuestEnemy?
    private(set) var enemyHP = 0
    private(set) var cleared = Set<String>()
    private(set) var message = "Defeat every sentinel and reach the lantern."

    init(quest: OfflineQuest) {
        self.quest = quest
        position = quest.start
    }

    mutating func step(to next: Cell) {
        guard phase == .exploring, position.distance(to: next) == 1, quest.walkable(next) else { return }
        position = next
        if let encounter = quest.enemies.first(where: { $0.cell == next && !cleared.contains($0.id) }) {
            enemy = encounter
            enemyHP = encounter.health
            phase = .combat
            message = "Choose a medal to strike."
        } else if next == quest.exit {
            if cleared.count == quest.enemies.count {
                phase = .complete
            } else {
                message = "Defeat the remaining sentinels to light the lantern."
            }
        }
    }

    mutating func strike(with medal: QuestEnemy.Medal) {
        guard phase == .combat, let enemy else { return }
        let damage = medal.damage(against: enemy.affinity)
        enemyHP = max(0, enemyHP - damage)
        if enemyHP == 0 {
            cleared.insert(enemy.id)
            self.enemy = nil
            phase = .exploring
            message = "\(enemy.name) defeated. \(cleared.count)/\(quest.enemies.count) sentinels cleared."
        } else {
            hp = max(0, hp - enemy.power)
            message = "\(medal.title) dealt \(damage). \(enemy.name) dealt \(enemy.power)."
            if hp == 0 { phase = .defeated }
        }
    }
}

struct OfflineProgress: Codable {
    var version = 1
    private(set) var stars = 0
    private(set) var cleared = Set<String>()

    mutating func claim(_ run: OfflineRun) {
        guard run.phase == .complete, cleared.insert(run.quest.id).inserted else { return }
        stars += run.quest.reward
    }
}

struct OfflineSave {
    let url: URL

    func read() throws -> OfflineProgress {
        guard FileManager.default.fileExists(atPath: url.path) else { return OfflineProgress() }
        let result = try JSONDecoder().decode(OfflineProgress.self, from: Data(contentsOf: url))
        guard result.version == 1 else { throw CocoaError(.fileReadCorruptFile) }
        return result
    }

    func write(_ progress: OfflineProgress) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(progress).write(to: url, options: .atomic)
    }
}
