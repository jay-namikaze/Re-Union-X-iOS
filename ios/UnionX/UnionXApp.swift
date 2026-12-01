import SwiftUI
import UniformTypeIdentifiers

@main
struct UnionXApp: App {
    var body: some Scene {
        WindowGroup { ClientView() }
    }
}

@MainActor
final class ClientModel: ObservableObject {
    @Published var snapshot: Snapshot?
    @Published var assets: [LocalStore.Asset] = []
    @Published var busy = false
    @Published var message: String?
    private let store = LocalStore()

    func load() {
        do {
            snapshot = try store.read()
            assets = try store.assets()
        } catch { message = error.localizedDescription }
    }

    func refresh(endpoint: String, deviceID: UUID) async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            let client = try ReunionClient(endpoint: endpoint)
            let result = try await client.inspect(deviceID: deviceID)
            try store.save(result)
            snapshot = result
        } catch { message = error.localizedDescription }
    }

    func importFile(_ selection: Result<URL, Error>) async {
        guard !busy else { return }
        busy = true
        message = nil
        defer { busy = false }
        do {
            let url = try selection.get()
            let store = self.store
            try await Task.detached(priority: .userInitiated) { try store.importAsset(url) }.value
            assets = try store.assets()
        } catch { message = error.localizedDescription }
    }

    func delete(_ asset: LocalStore.Asset) {
        do {
            try store.removeAsset(asset)
            assets = try store.assets()
        } catch { message = error.localizedDescription }
    }
}

struct ClientView: View {
    @AppStorage("serverEndpoint") private var endpoint = ""
    @AppStorage("installationID") private var installationID = ""
    @StateObject private var model = ClientModel()
    @State private var importing = false

    var body: some View {
        TabView {
            ResourceView()
                .tabItem { Label("Resources", systemImage: "photo.on.rectangle") }

            NavigationStack {
                Form {
                    Section("Server") {
                        TextField("https://server.example", text: $endpoint)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.URL)
                            .disabled(model.busy)
                        Button("Connect and refresh") {
                            let deviceID = UUID(uuidString: installationID) ?? UUID()
                            installationID = deviceID.uuidString
                            Task { await model.refresh(endpoint: endpoint, deviceID: deviceID) }
                        }
                        .disabled(model.busy || endpoint.trimmingCharacters(in: .whitespaces).isEmpty)
                        if model.busy { ProgressView() }
                    }
                    if let snapshot = model.snapshot {
                        Section("Last successful refresh") {
                            LabeledContent("Server", value: snapshot.endpoint.absoluteString)
                            LabeledContent("Updated", value: snapshot.updated.formatted())
                            LabeledContent("Player", value: snapshot.player?.userName ?? "New player")
                            LabeledContent("Master revision", value: String(snapshot.masterRevision))
                            LabeledContent("Resource version", value: String(snapshot.resourceVersion))
                        }
                    }
                }
                .navigationTitle("Re-Union-X")
            }
            .tabItem { Label("Connection", systemImage: "network") }

            NavigationStack {
                if let snapshot = model.snapshot {
                    List {
                        Section {
                            if snapshot.quests.isEmpty { Text("The server returned no story stages.") }
                            ForEach(snapshot.quests) { quest in
                                NavigationLink {
                                    questDetail(quest, snapshot: snapshot)
                                } label: {
                                    VStack(alignment: .leading) {
                                        Text("Stage \(quest.stageId)")
                                        Text(quest.playStatus == 2 ? "Cleared" : "Status \(quest.playStatus)")
                                            .font(.caption).foregroundStyle(.secondary)
                                    }
                                }
                            }
                        } header: {
                            Text(snapshot.endpoint.host ?? "Cached story stages")
                        } footer: {
                            Text("Cached \(snapshot.updated.formatted()).")
                        }
                    }
                    .navigationTitle("Story quests")
                } else {
                    ContentUnavailableView("No quest data", systemImage: "list.bullet",
                                           description: Text("Connect to a Re-Union-X server to load story stages."))
                }
            }
            .tabItem { Label("Quests", systemImage: "list.bullet") }

            NavigationStack {
                List {
                    Section {
                        Button("Import authorized asset file") { importing = true }
                            .disabled(model.busy)
                    } footer: {
                        Text("Imported files are stored on this device for future use.")
                    }
                    Section("Imported files") {
                        ForEach(model.assets) { asset in
                            LabeledContent(asset.name, value: ByteCountFormatter.string(fromByteCount: asset.size, countStyle: .file))
                                .swipeActions {
                                    Button("Delete", role: .destructive) { model.delete(asset) }.disabled(model.busy)
                                }
                        }
                    }
                }
                .navigationTitle("Assets")
                .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
                    Task { await model.importFile(result) }
                }
            }
            .tabItem { Label("Assets", systemImage: "folder") }
        }
        .task { model.load() }
        .alert("Re-Union-X", isPresented: Binding(get: { model.message != nil }, set: { if !$0 { model.message = nil } })) {
            Button("OK", role: .cancel) { model.message = nil }
        } message: {
            Text(model.message ?? "")
        }
    }

    private func questDetail(_ quest: Quest, snapshot: Snapshot) -> some View {
        Form {
            LabeledContent("Action points", value: String(quest.useAp))
            LabeledContent("Lux record", value: String(quest.score))
            LabeledContent("Play status", value: String(quest.playStatus))
            LabeledContent("Cleared objectives", value: quest.clearMissionIds.isEmpty ? "None" :
                quest.clearMissionIds.map { String($0) }.joined(separator: ", "))
            if let stage = snapshot.stages.first(where: { $0.stageId == quest.stageId }) {
                LabeledContent("Quest number", value: String(stage.id))
                LabeledContent("Stage kind", value: String(stage.stageKind))
            } else {
                Text("The server stage table has no matching row.")
            }
            if snapshot.nextStageId == quest.stageId { Text("Next story stage") }
        }
        .navigationTitle("Stage \(quest.stageId)")
    }
}
