import Foundation

public enum ClipboardArchive {
    public static func load(from url: URL) throws -> [Clip] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode([Clip].self, from: Data(contentsOf: url))
    }
    public static func write(_ clips: [Clip], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(clips).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

/// Full-resolution PNGs live outside the text index so recording text never rewrites images.
public struct ClipImages {
    private let directory: URL
    public init(root: URL) {
        directory = root.appendingPathComponent("clipboard-images", isDirectory: true)
    }
    public func url(for clip: Clip) -> URL {
        directory.appendingPathComponent(clip.id.uuidString + ".png")
    }
    public func write(_ data: Data, for clip: Clip) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        let target = url(for: clip)
        try data.write(to: target, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: target.path)
    }
    public func removeUnused(keeping clips: [Clip]) throws {
        guard FileManager.default.fileExists(atPath: directory.path) else { return }
        let ids = Set(clips.filter(\.isImage).map(\.id))
        for file in try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) {
            guard file.pathExtension == "png", let id = UUID(uuidString: file.deletingPathExtension().lastPathComponent),
                  !ids.contains(id) else { continue }
            try FileManager.default.removeItem(at: file)
        }
    }
}
