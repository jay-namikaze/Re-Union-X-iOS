import SwiftUI
import UIKit

struct GameView: View {
    private enum Screen { case journal, quest }
    @State private var screen = Screen.journal
    @State private var run = OfflineRun(quest: .lantern)
    @State private var progress = OfflineProgress()
    @State private var packs: [LocalStore.Asset] = []
    @State private var portrait: UIImage?
    @State private var settings = false
    @State private var walking = false
    @State private var showError = false
    @State private var error = ""
    @State private var rewardEarned = 0

    private let store = LocalStore()
    private let gold = Color(red: 0.98, green: 0.78, blue: 0.39)
    private let ink = Color(red: 0.03, green: 0.09, blue: 0.10)
    private var save: OfflineSave { OfflineSave(url: store.root.appendingPathComponent("offline-progress.json")) }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 18) {
                    header
                    if screen == .journal {
                        journal
                    } else {
                        questScreen
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
                .frame(minHeight: geometry.size.height, alignment: .top)
            }
            .scrollIndicators(.hidden)
        }
        .background {
            LinearGradient(colors: [Color(red: 0.09, green: 0.21, blue: 0.22), ink, .black],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .ignoresSafeArea()
        }
        .preferredColorScheme(.dark)
        .sheet(isPresented: $settings, onDismiss: reloadPacks) {
            VStack(spacing: 0) {
                HStack {
                    Text("Settings").font(.headline)
                    Spacer()
                    Button("Done") { settings = false }
                }
                .padding()
                ClientView()
            }
        }
        .task {
            do { progress = try save.read() } catch { report(error) }
            reloadPacks()
        }
        .alert("Offline quest", isPresented: $showError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(error)
        }
    }

    private var header: some View {
        HStack {
            if screen == .quest {
                Button { screen = .journal } label: {
                    Label("Journal", systemImage: "chevron.left")
                }.disabled(walking)
            } else {
                Text("Quest Journal").font(.system(.headline, design: .serif))
            }
            Spacer()
            Label("\(progress.stars)", systemImage: "star.fill").monospacedDigit()
            Button { settings = true } label: {
                Image(systemName: "gearshape").padding(8)
            }
            .accessibilityLabel("Settings")
        }
        .foregroundStyle(gold)
    }

    private var journal: some View {
        VStack(alignment: .leading, spacing: 16) {
            ZStack(alignment: .bottomLeading) {
                RoundedRectangle(cornerRadius: 22)
                    .fill(LinearGradient(colors: [.teal.opacity(0.45), ink], startPoint: .top, endPoint: .bottom))
                Image(systemName: "moon.haze.fill")
                    .font(.system(size: 105))
                    .foregroundStyle(gold.opacity(0.55))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .offset(y: -28)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(OfflineQuest.lantern.title).font(.system(.largeTitle, design: .serif).bold())
                    Text("Light the lantern beyond the marsh sentinels.")
                        .foregroundStyle(.secondary)
                }.padding(20)
            }
            .frame(height: 260)
            .overlay(RoundedRectangle(cornerRadius: 22).strokeBorder(gold.opacity(0.3)))
            Button {
                begin(.lantern)
            } label: {
                Label(progress.cleared.contains(OfflineQuest.lantern.id) ? "Replay quest" : "Begin quest",
                      systemImage: "arrow.right.circle.fill")
                    .font(.headline).frame(maxWidth: .infinity).padding(6)
            }
            .buttonStyle(.borderedProminent)
            .tint(gold)
            .foregroundStyle(ink)

            if !packs.isEmpty {
                Text("Imported quests").font(.headline)
                ForEach(packs) { pack in
                    Button {
                        do { begin(try store.loadQuest(id: pack.id), image: store.portrait(id: pack.id)) }
                        catch { report(error) }
                    } label: {
                        HStack {
                            Text(pack.name)
                            Spacer()
                            Image(systemName: "chevron.right")
                        }.padding(8)
                    }.buttonStyle(.bordered).tint(gold)
                }
            }
        }
    }

    private var questScreen: some View {
        VStack(spacing: 14) {
            Text(run.quest.title).font(.system(.title, design: .serif).bold())
            HStack {
                Label("\(run.hp) / \(OfflineRun.maximumHP)", systemImage: "heart.fill").foregroundStyle(.pink)
                Spacer()
                Label("\(run.cleared.count) / \(run.quest.enemies.count)", systemImage: "scope").foregroundStyle(gold)
            }
            .monospacedDigit()
            if let portrait {
                Image(uiImage: portrait).resizable().scaledToFit().frame(height: 52).accessibilityHidden(true)
            }
            board
            if run.phase == .combat, let enemy = run.enemy {
                combat(enemy)
            } else if run.phase == .complete {
                VStack(spacing: 8) {
                    Text("Lantern lit").font(.system(.title2, design: .serif).bold()).foregroundStyle(gold)
                    Text(rewardEarned > 0 ? "+\(rewardEarned) stars" : "Quest complete")
                    Button("Return to journal") { screen = .journal }.buttonStyle(.borderedProminent).tint(.teal)
                }
            } else if run.phase == .defeated {
                Text("The marsh has claimed this attempt.").foregroundStyle(.pink)
                Button("Retry quest") {
                    run = OfflineRun(quest: run.quest)
                    rewardEarned = 0
                }.buttonStyle(.borderedProminent).tint(.teal)
            } else {
                Text(run.message).foregroundStyle(.secondary)
                Text("Tap an open tile to move.").font(.footnote).foregroundStyle(gold)
            }
        }
    }

    private var board: some View {
        let columns = run.quest.rows.first?.count ?? 1
        let rows = run.quest.rows.map(Array.init)
        return VStack(spacing: 2) {
            ForEach(rows.indices, id: \.self) { y in
                HStack(spacing: 2) {
                    ForEach(0..<columns, id: \.self) { x in
                        let cell = Cell(x: x, y: y)
                        let walkable = rows[y][x] == "."
                        Button { Task { await walk(to: cell) } } label: {
                            tile(cell, walkable: walkable)
                        }
                        .buttonStyle(.plain)
                        .disabled(!walkable || walking || run.phase != .exploring)
                        .accessibilityLabel(tileLabel(cell))
                        .accessibilityHidden(!walkable)
                    }
                }
            }
        }
        .padding(7)
        .background(ink)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(gold.opacity(0.24)).allowsHitTesting(false))
    }

    private func tile(_ cell: Cell, walkable: Bool) -> some View {
        GeometryReader { proxy in
            ZStack {
                RoundedRectangle(cornerRadius: 3)
                    .fill(walkable ? Color.teal.opacity((cell.x + cell.y) % 2 == 0 ? 0.28 : 0.20) : Color.black.opacity(0.6))
                if cell == run.position {
                    Circle().fill(gold.gradient).padding(proxy.size.width * 0.13)
                    Image(systemName: "figure.walk").foregroundStyle(ink)
                } else if cell == run.quest.exit {
                    Image(systemName: "lightbulb.fill").foregroundStyle(gold)
                } else if run.quest.enemies.contains(where: { $0.cell == cell && !run.cleared.contains($0.id) }) {
                    Image(systemName: "sparkle").foregroundStyle(.pink)
                } else if !walkable && (cell.x + 2 * cell.y) % 4 == 0 {
                    Image(systemName: "leaf").foregroundStyle(.teal.opacity(0.45))
                }
            }
            .font(.system(size: max(7, proxy.size.width * 0.50), weight: .semibold))
        }
        .aspectRatio(1, contentMode: .fit)
    }

    private func tileLabel(_ cell: Cell) -> String {
        let coordinates = "column \(cell.x + 1), row \(cell.y + 1)"
        if cell == run.position { return "Player, " + coordinates }
        if cell == run.quest.exit { return "Lantern, " + coordinates }
        if let enemy = run.quest.enemies.first(where: { $0.cell == cell && !run.cleared.contains($0.id) }) {
            return enemy.name + ", " + coordinates
        }
        return coordinates
    }

    private func combat(_ enemy: QuestEnemy) -> some View {
        VStack(spacing: 10) {
            HStack {
                Label(enemy.name, systemImage: enemy.affinity.icon).font(.headline)
                Spacer()
                Text("\(run.enemyHP) HP").monospacedDigit()
            }
            ProgressView(value: Double(run.enemyHP), total: Double(enemy.health)).tint(.pink)
            Text(run.message).font(.subheadline).foregroundStyle(.secondary)
            HStack {
                ForEach(QuestEnemy.Medal.allCases) { medal in
                    Button {
                        run.strike(with: medal)
                    } label: {
                        VStack {
                            Image(systemName: medal.icon).font(.title3)
                            Text(medal.title).font(.caption.bold())
                            Text("\(medal.damage(against: enemy.affinity)) DMG").font(.caption2)
                        }.frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(medal == .ember ? .orange : medal == .tide ? .blue : .green)
                }
            }
        }
        .padding(12)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
    }

    private func reloadPacks() {
        do { packs = try store.assets().filter { (try? store.loadQuest(id: $0.id)) != nil } }
        catch { report(error) }
    }

    private func begin(_ quest: OfflineQuest, image: Data? = nil) {
        run = OfflineRun(quest: quest)
        portrait = image.flatMap { UIImage(data: $0) }
        rewardEarned = 0
        screen = .quest
    }

    @MainActor private func walk(to cell: Cell) async {
        guard !walking, screen == .quest, run.phase == .exploring else { return }
        walking = true
        defer { walking = false }
        for step in run.quest.route(from: run.position, to: cell) {
            withAnimation(.easeOut(duration: 0.10)) { run.step(to: step) }
            if run.phase == .complete { persistReward(); break }
            if run.phase != .exploring { break }
            do { try await Task.sleep(for: .milliseconds(100)) }
            catch { break }
        }
    }

    private func persistReward() {
        do {
            var updated = try save.read()
            let previousStars = updated.stars
            updated.claim(run)
            try save.write(updated)
            progress = updated
            rewardEarned = updated.stars - previousStars
        } catch { report(error) }
    }

    private func report(_ failure: Error) {
        error = failure.localizedDescription
        showError = true
    }
}
