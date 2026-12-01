import SwiftUI
import UniformTypeIdentifiers

struct ResourceView: View {
    @State private var library: ResourceLibrary?
    @State private var choose = false
    @State private var filter = ""
    @State private var failure: String?
    @State private var selection: Preview?
    @State private var sprite: CGImage?

    var body: some View {
        NavigationStack {
            List {
                Button("Open resource folder or file", systemImage: "folder.badge.plus") { choose = true }
                if let library {
                    let candidates = library.names.filter {
                        let name = $0.lowercased()
                        return [".png", ".btf", ".plist", "_info.bin"].contains { name.hasSuffix($0) }
                            && (filter.isEmpty || $0.localizedCaseInsensitiveContains(filter))
                    }
                    Section("\(candidates.count) preview candidates · \(library.names.count) indexed") {
                        ForEach(candidates, id: \.self) { name in
                            Button(name) { open(name, from: library) }
                                .font(.callout)
                        }
                    }
                } else {
                    Text("Select an already-extracted resource directory, a standard ZIP, or a PNG/BTF texture. Files stay with their provider.")
                        .foregroundStyle(.secondary)
                }
            }
            .searchable(text: $filter, prompt: "Filter resources")
            .navigationTitle("Resources")
            .fileImporter(isPresented: $choose, allowedContentTypes: [.folder, .data]) { result in
                do {
                    let url = try result.get()
                    let imported = try ResourceLibrary(url)
                    library = imported
                    if imported.names.count == 1, let name = imported.names.first { open(name, from: imported) }
                } catch { failure = error.localizedDescription }
            }
            .sheet(item: $selection) { preview in
                AssetPreview(preview: preview, roomSprite: sprite) { sprite = $0 }
            }
            .alert("Resource could not be opened", isPresented: Binding(
                get: { failure != nil }, set: { if !$0 { failure = nil } }
            )) {
                Button("OK", role: .cancel) { failure = nil }
            } message: { Text(failure ?? "") }
        }
    }

    private func open(_ path: String, from library: ResourceLibrary) {
        do {
            let bytes = try library.data(path)
            if bytes.starts(with: [0x42, 0x4d, 0x49, 0]) {
                let info = try RoomBase(bytes)
                selection = Preview(id: path, visual: .room(info, try library.room(path, info: info)))
            } else if path.lowercased().hasSuffix(".plist") {
                selection = Preview(id: path, visual: .atlas(try library.atlas(path, bytes: bytes)))
            } else {
                selection = Preview(id: path, visual: .texture(try ResourceImage.read(bytes)))
            }
        } catch { failure = "\(path)\n\(error.localizedDescription)" }
    }
}

private struct Preview: Identifiable {
    enum Visual {
        case texture(CGImage)
        case atlas([AtlasFrame])
        case room(RoomBase, [CGImage])
    }
    let id: String
    let visual: Visual
}

private struct AssetPreview: View {
    @Environment(\.dismiss) private var dismiss
    @State private var scale = 1.0
    @State private var offset = CGSize.zero
    @GestureState private var magnification = 1.0
    @GestureState private var translation = CGSize.zero
    @State private var playing = false
    @State private var frame = 0
    let preview: Preview
    let roomSprite: CGImage?
    let selectSprite: (CGImage) -> Void

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                Text(preview.id).font(.caption).textSelection(.enabled).padding(.horizontal)
                TimelineView(.animation(minimumInterval: 0.125, paused: !playing)) { time in
                    GeometryReader { geometry in
                        Canvas { context, size in
                            switch preview.visual {
                            case .texture(let image):
                                draw(image, context: context, size: size)
                            case .atlas(let frames):
                                let index = playing
                                    ? Int(time.date.timeIntervalSinceReferenceDate * 8) % frames.count : frame
                                draw(frames[index].image, context: context, size: size)
                            case .room(let info, let tiles):
                                let fit = min(size.width / CGFloat(info.width), size.height / CGFloat(info.height))
                                var map = context
                                let origin = CGPoint(x: (size.width - CGFloat(info.width) * fit) / 2,
                                                     y: (size.height - CGFloat(info.height) * fit) / 2)
                                map.clip(to: Path(CGRect(origin: origin,
                                                         size: CGSize(width: CGFloat(info.width) * fit, height: CGFloat(info.height) * fit))))
                                for (i, tile) in tiles.enumerated() {
                                    let x = origin.x + CGFloat(i % info.columns * 256) * fit
                                    let y = origin.y + CGFloat(i / info.columns * 256) * fit
                                    map.draw(Image(decorative: tile, scale: 1),
                                             in: CGRect(x: x, y: y, width: 256 * fit, height: 256 * fit))
                                }
                                if let sprite = roomSprite {
                                    let width = CGFloat(sprite.width) * fit, height = CGFloat(sprite.height) * fit
                                    map.draw(Image(decorative: sprite, scale: 1),
                                             in: CGRect(x: size.width / 2 - width / 2, y: size.height / 2 - height,
                                                        width: width, height: height))
                                }
                            }
                        }
                        .scaleEffect(max(0.5, min(8, scale * magnification)))
                        .offset(x: offset.width + translation.width, y: offset.height + translation.height)
                        .contentShape(Rectangle())
                        .gesture(DragGesture().updating($translation) { value, state, _ in state = value.translation }
                            .onEnded { value in
                                offset.width += value.translation.width
                                offset.height += value.translation.height
                            })
                        .simultaneousGesture(MagnifyGesture().updating($magnification) { value, state, _ in
                            state = value.magnification
                        }.onEnded { value in scale = max(0.5, min(8, scale * value.magnification)) })
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                    }
                }
                .background(.black)
                if case .room(let info, _) = preview.visual {
                    Text("Base layer · \(info.width) × \(info.height) · \(info.extraLayers) additional records not rendered")
                        .font(.footnote).padding(.horizontal)
                }
                if case .texture(let image) = preview.visual {
                    Button("Use as room overlay") { selectSprite(image); dismiss() }.padding(.horizontal)
                }
                if case .atlas(let frames) = preview.visual {
                    Button("Use selected frame as room overlay") { selectSprite(frames[frame].image); dismiss() }
                        .padding(.horizontal).disabled(playing)
                    Toggle("Play frame sequence", isOn: $playing).padding(.horizontal)
                    if !playing {
                        Stepper(frames[frame].id, value: $frame, in: 0...(frames.count - 1)).padding(.horizontal)
                    }
                }
            }
            .navigationTitle("Resource preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem { Button("Reset view") { scale = 1; offset = .zero } }
            }
        }
    }

    private func draw(_ image: CGImage, context: GraphicsContext, size: CGSize) {
        let fit = min(size.width / CGFloat(image.width), size.height / CGFloat(image.height))
        let width = CGFloat(image.width) * fit, height = CGFloat(image.height) * fit
        context.draw(Image(decorative: image, scale: 1),
                     in: CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height))
    }
}
