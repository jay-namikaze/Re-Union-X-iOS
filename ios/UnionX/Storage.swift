import Foundation

struct LocalStore: Sendable {
    var root: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("UnionX", isDirectory: true)
    }

    private var snapshotFile: URL { root.appendingPathComponent("snapshot.json") }
    private var assetRoot: URL { root.appendingPathComponent("ImportedAssets", isDirectory: true) }

    func read() throws -> Snapshot? {
        guard FileManager.default.fileExists(atPath: snapshotFile.path) else { return nil }
        return try JSONDecoder().decode(Snapshot.self, from: Data(contentsOf: snapshotFile))
    }

    func save(_ snapshot: Snapshot) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try JSONEncoder().encode(snapshot).write(to: snapshotFile, options: [.atomic, .completeFileProtection])
    }

    struct Asset: Identifiable {
        let id: String
        let name: String
        let size: Int64
    }

    func assets() throws -> [Asset] {
        let fm = FileManager.default
        guard fm.fileExists(atPath: assetRoot.path) else { return [] }
        return try fm.contentsOfDirectory(at: assetRoot, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            .compactMap { folder in
                guard UUID(uuidString: folder.lastPathComponent) != nil,
                      let file = try fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.fileSizeKey]).first
                else { return nil }
                let size = try file.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
                let quest = try? loadQuest(id: folder.lastPathComponent)
                return Asset(id: folder.lastPathComponent, name: quest?.title ?? file.lastPathComponent, size: Int64(size))
            }.sorted { ($0.name, $0.id) < ($1.name, $1.id) }
    }

    func importAsset(_ source: URL) throws {
        let accessing = source.startAccessingSecurityScopedResource()
        defer { if accessing { source.stopAccessingSecurityScopedResource() } }
        let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true else {
            throw CocoaError(.fileReadUnsupportedScheme)
        }
        let fm = FileManager.default
        try fm.createDirectory(at: assetRoot, withIntermediateDirectories: true)
        let id = UUID().uuidString
        let staging = assetRoot.appendingPathComponent("." + id, isDirectory: true)
        try fm.createDirectory(at: staging, withIntermediateDirectories: false)
        defer { try? fm.removeItem(at: staging) }
        let pack = try ContentPack.read(source)
        try JSONEncoder().encode(pack.quest).write(to: staging.appendingPathComponent("quest.json"))
        try pack.portraitPNG?.write(to: staging.appendingPathComponent("portrait.png"))
        var final = assetRoot.appendingPathComponent(id, isDirectory: true)
        var backup = URLResourceValues()
        backup.isExcludedFromBackup = true
        var staged = staging
        try staged.setResourceValues(backup)
        try fm.moveItem(at: staged, to: final)
        // Reapply the attribute to the published directory if the provider changed it on move.
        do { try final.setResourceValues(backup) }
        catch { try? fm.removeItem(at: final); throw error }
    }

    func loadQuest(id: String) throws -> OfflineQuest {
        guard UUID(uuidString: id) != nil else { throw PackError.invalid }
        let data = try Data(contentsOf: assetRoot.appendingPathComponent(id).appendingPathComponent("quest.json"))
        let quest = try JSONDecoder().decode(OfflineQuest.self, from: data)
        guard quest.valid else { throw PackError.invalid }
        return quest
    }

    func portrait(id: String) -> Data? {
        guard UUID(uuidString: id) != nil else { return nil }
        return try? Data(contentsOf: assetRoot.appendingPathComponent(id).appendingPathComponent("portrait.png"))
    }

    func removeAsset(_ asset: Asset) throws {
        guard UUID(uuidString: asset.id) != nil else { return }
        try FileManager.default.removeItem(at: assetRoot.appendingPathComponent(asset.id))
    }
}
