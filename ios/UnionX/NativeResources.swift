import CoreGraphics
import Foundation

extension ResourceLibrary {
    func animation(_ path: String) throws -> UnionXLWF {
        let bytes = try data(path)
        let prefix = path.lastIndex(of: "/").map { String(path[...$0]) } ?? ""
        guard let clip = UnionXLWF(data: bytes, textureLoader: { [weak self] name in
            guard let self else { return nil }
            let components = name.split(separator: "/", omittingEmptySubsequences: false)
            guard !name.contains("\\"), !components.contains(where: { $0.isEmpty || $0 == "." || $0 == ".." })
            else { return nil }
            for candidate in [prefix + name, name] where self.contains(candidate) {
                if let bytes = try? self.data(candidate), let texture = try? ResourceImage.read(bytes) { return UnionXTexture(image: texture) }
            }
            return nil
        }) else {
            throw ResourceError.unsupported("LWF requires a script-free format 13/14 flat bitmap clip")
        }
        return clip
    }
}

final class SceneAnimation {
    let clip: UnionXLWF
    let position: CGPoint
    private var previous: Date?

    init(_ clip: UnionXLWF, position: CGPoint = .zero) {
        self.clip = clip
        self.position = position
    }

    func draw(in context: CGContext, at time: Date) {
        let delta = previous.map { max(0, time.timeIntervalSince($0)) } ?? 0
        previous = time
        clip.draw(in: context, delta: delta)
    }
}
