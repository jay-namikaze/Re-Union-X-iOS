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
                        return [".png", ".btf", ".plist", ".lwf", "_info.bin"].contains { name.hasSuffix($0) }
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
                let scene = try RoomScene(library: library, path: path, bytes: bytes)
                var warnings = scene.diagnostics
                var objects: [SceneAnimation] = []
                for dependency in scene.animations {
                    do { objects.append(try SceneAnimation(library.animation(dependency.path), position: dependency.position)) }
                    catch { warnings.append("\(dependency.path): \(error.localizedDescription)") }
                }
                selection = Preview(id: path, visual: .room(scene, objects, warnings))
            } else if path.lowercased().hasSuffix(".lwf") {
                selection = Preview(id: path, visual: .animation(try SceneAnimation(library.animation(path))))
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
        case room(RoomScene, [SceneAnimation], [String])
        case animation(SceneAnimation)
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
    @State private var probe: CGPoint?
    let preview: Preview
    let roomSprite: CGImage?
    let selectSprite: (CGImage) -> Void

    private var animated: Bool {
        switch preview.visual {
        case .animation: return true
        case .room(_, let objects, _): return !objects.isEmpty
        default: return playing
        }
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 10) {
                Text(preview.id).font(.caption).textSelection(.enabled).padding(.horizontal)
                TimelineView(.animation(minimumInterval: playing ? 0.125 : 1.0 / 60, paused: !animated)) { time in
                    GeometryReader { geometry in
                        Canvas { context, size in
                            switch preview.visual {
                            case .texture(let image):
                                draw(image, context: context, size: size)
                            case .atlas(let frames):
                                let index = playing
                                    ? Int(time.date.timeIntervalSinceReferenceDate * 8) % frames.count : frame
                                draw(frames[index].image, context: context, size: size)
                            case .animation(let object):
                                let canvas = object.clip.canvasSize
                                let fit = min(size.width / canvas.width, size.height / canvas.height)
                                context.withCGContext { native in
                                    native.saveGState()
                                    native.translateBy(x: (size.width - canvas.width * fit) / 2,
                                                       y: (size.height - canvas.height * fit) / 2)
                                    native.scaleBy(x: fit, y: fit)
                                    object.draw(in: native, at: time.date)
                                    native.restoreGState()
                                }
                            case .room(let scene, let objects, _):
                                let view = roomFrame(scene, in: size)
                                let fit = view.width / CGFloat(scene.width)
                                var map = context
                                map.translateBy(x: view.minX, y: view.minY)
                                map.scaleBy(x: fit, y: fit)
                                map.clip(to: Path(CGRect(x: 0, y: 0, width: scene.width, height: scene.height)))
                                for layer in scene.layers {
                                    var surface = map
                                    surface.clip(to: Path(layer.frame))
                                    for (i, image) in layer.tiles.enumerated() {
                                        let rect: CGRect
                                        if let tile = layer.tileSize {
                                            rect = CGRect(x: layer.frame.minX + CGFloat(i % layer.columns * tile),
                                                          y: layer.frame.minY + CGFloat(i / layer.columns * tile),
                                                          width: CGFloat(tile), height: CGFloat(tile))
                                        } else { rect = layer.frame }
                                        surface.draw(Image(decorative: image, scale: 1), in: rect)
                                    }
                                }
                                for object in objects {
                                    map.withCGContext { native in
                                        native.saveGState()
                                        native.translateBy(x: object.position.x, y: object.position.y)
                                        object.draw(in: native, at: time.date)
                                        native.restoreGState()
                                    }
                                }
                                if let sprite = roomSprite {
                                    map.draw(Image(decorative: sprite, scale: 1),
                                             in: CGRect(x: (scene.width - sprite.width) / 2,
                                                        y: scene.height / 2 - sprite.height,
                                                        width: sprite.width, height: sprite.height))
                                }
                                if let probe {
                                    map.stroke(Path(ellipseIn: CGRect(x: probe.x - 5, y: probe.y - 5,
                                                                      width: 10, height: 10)),
                                               with: .color(.yellow), lineWidth: 2)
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
                        .simultaneousGesture(SpatialTapGesture().onEnded { value in
                            guard case .room(let scene, _, _) = preview.visual else { return }
                            let fitFrame = roomFrame(scene, in: geometry.size)
                            let fitted = fitFrame.width / CGFloat(scene.width)
                            guard fitted > 0 else { return }
                            let center = CGPoint(x: geometry.size.width / 2, y: geometry.size.height / 2)
                            let point = CGPoint(x: (value.location.x - offset.width - center.x) / scale + center.x,
                                                y: (value.location.y - offset.height - center.y) / scale + center.y)
                            guard fitFrame.contains(point) else { return }
                            probe = CGPoint(x: (point.x - fitFrame.minX) / fitted,
                                            y: (point.y - fitFrame.minY) / fitted)
                        })
                        .frame(width: geometry.size.width, height: geometry.size.height)
                        .clipped()
                    }
                }
                .background(.black)
                if case .room(let scene, let objects, let warnings) = preview.visual {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(scene.width) × \(scene.height) · \(scene.layers.count) layers · \(objects.count) animations")
                        if let jumps = scene.jumps { Text("\(jumps.segments.count) JMP segments") }
                        if let probe {
                            let x = Int(probe.x), y = Int(probe.y)
                            let sample = scene.collision?.walkable(x: x, y: y).map { $0 ? "open" : "blocked" }
                            Text("Scene point \(x), \(y) · CLS sample \(sample ?? "unavailable")")
                        }
                        if !warnings.isEmpty {
                            DisclosureGroup("Room dependencies") {
                                ScrollView { Text(warnings.joined(separator: "\n")).textSelection(.enabled) }
                                    .frame(maxHeight: 120)
                            }
                        }
                    }.font(.footnote).padding(.horizontal)
                }
                if case .animation(let object) = preview.visual, object.clip.unresolvedTextures > 0 {
                    Text("\(object.clip.unresolvedTextures) unresolved texture bindings").font(.footnote).padding(.horizontal)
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

    private func roomFrame(_ scene: RoomScene, in size: CGSize) -> CGRect {
        let fit = min(size.width / CGFloat(scene.width), size.height / CGFloat(scene.height))
        let width = CGFloat(scene.width) * fit, height = CGFloat(scene.height) * fit
        return CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height)
    }

    private func draw(_ image: CGImage, context: GraphicsContext, size: CGSize) {
        let fit = min(size.width / CGFloat(image.width), size.height / CGFloat(image.height))
        let width = CGFloat(image.width) * fit, height = CGFloat(image.height) * fit
        context.draw(Image(decorative: image, scale: 1),
                     in: CGRect(x: (size.width - width) / 2, y: (size.height - height) / 2, width: width, height: height))
    }
}
