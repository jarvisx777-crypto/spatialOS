import Foundation
import UniformTypeIdentifiers

/// Videos the user has imported, kept in the app's Documents folder. A sample video ships with the
/// app so the cinema works out of the box.
@MainActor
final class MediaLibrary: ObservableObject {
    struct Clip: Identifiable, Equatable {
        let id: URL
        var name: String { id.lastPathComponent }
        var is360: Bool {
            let lower = name.lowercased()
            return lower.contains("360") || lower.contains("equirect") || lower.contains("180")
        }
    }

    @Published private(set) var clips: [Clip] = []
    private var folder: URL

    init() {
        folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Videos", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        refresh()
        copySamples()
        refresh()
    }

    /// Files added through the Files app or iTunes sharing, before this screen opens.
    func refresh() {
        let found = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        clips = found
            .filter { $0.pathExtension.lowercased() == "mp4" || $0.pathExtension.lowercased() == "mov" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
            .map(Clip.init)
    }

    /// Saves a picked video and returns it immediately.
    @discardableResult
    func importVideo(at url: URL) -> Clip? {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let destination = folder.appendingPathComponent(url.lastPathComponent)
        try? FileManager.default.removeItem(at: destination)
        do {
            try FileManager.default.copyItem(at: url, to: destination)
        } catch {
            return nil
        }
        refresh()
        return Clip(id: destination)
    }

    private func copySamples() {
        for name in ["sample-360"] {
            let destination = folder.appendingPathComponent("\(name).mp4")
            guard !FileManager.default.fileExists(atPath: destination.path),
                  let source = Bundle.main.url(forResource: name, withExtension: "mp4") else { continue }
            try? FileManager.default.copyItem(at: source, to: destination)
        }
    }
}

extension UTType {
    static var movies: [UTType] { [.movie, .mpeg4Movie, .quickTimeMovie, .video] }
}
