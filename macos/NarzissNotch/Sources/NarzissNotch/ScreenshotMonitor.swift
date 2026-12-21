import Foundation
import NotchCore
import ImageIO
import UniformTypeIdentifiers

struct Screenshot {
    let png: Data
    let width: Int
    let height: Int

    init?(data: Data) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetStatus(source) == .statusComplete,
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let w = info[kCGImagePropertyPixelWidth] as? Int,
              let h = info[kCGImagePropertyPixelHeight] as? Int,
              w > 0, h > 0, w <= 100_000_000 / h else { return nil }
        width = w
        height = h
        if CGImageSourceGetType(source) as String? == UTType.png.identifier {
            png = data
        } else {
            let output = NSMutableData()
            guard let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil) else { return nil }
            CGImageDestinationAddImageFromSource(destination, source, 0, nil)
            guard CGImageDestinationFinalize(destination) else { return nil }
            png = output as Data
        }
    }
}

/// Observe the save directory without taking over the system screenshot shortcuts.
final class ScreenshotMonitor {
    static var saveDirectory: URL {
        let settings = UserDefaults.standard.persistentDomain(forName: "com.apple.screencapture")
        if let path = settings?["location"] as? String, !path.isEmpty {
            return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
        }
        return URL.desktopDirectory
    }

    private let queue = DispatchQueue(label: "app.narziss.notch.screenshots", qos: .utility)
    private let source: DispatchSourceFileSystemObject
    private let directory: URL
    private let started = Date()
    private let receive: (Screenshot, Date) -> Void
    private var seen = Set<UInt64>()
    private var pending: DispatchWorkItem?

    init?(directory: URL, receive: @escaping (Screenshot, Date) -> Void) {
        let fd = open(directory.path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        self.directory = directory
        self.receive = receive
        source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: queue)
        source.setCancelHandler { close(fd) }
        source.setEventHandler { [weak self] in self?.scheduleScan() }
        source.resume()
    }

    deinit { source.cancel() }

    private func scheduleScan() {
        // Wait for the screenshot utility to finish writing the image and its metadata.
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.scan(retry: true) }
        pending = work
        queue.asyncAfter(deadline: .now() + .milliseconds(200), execute: work)
    }

    private func scan(retry: Bool) {
        let keys: Set<URLResourceKey> = [.creationDateKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory,
            includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles) else { return }
        var unfinished = false
        var candidates: [(URL, Date, UInt64)] = []
        for file in files {
            guard let values = try? file.resourceValues(forKeys: keys), values.isRegularFile == true,
                  values.isSymbolicLink == false, let created = values.creationDate, created >= started,
                  let type = UTType(filenameExtension: file.pathExtension), type.conforms(to: .image),
                  let size = values.fileSize, size <= ClipboardHistory.imageBudget,
                  let attributes = try? FileManager.default.attributesOfItem(atPath: file.path),
                  let inode = attributes[.systemFileNumber] as? UInt64, !seen.contains(inode) else { continue }
            guard size > 0, Self.hasScreenshotMarker(file) else {
                if created.timeIntervalSinceNow > -2 { unfinished = true }
                continue
            }
            candidates.append((file, created, inode))
        }
        for (url, created, inode) in candidates.sorted(by: { $0.1 < $1.1 }) {
            guard let data = try? Data(contentsOf: url), let image = Screenshot(data: data) else {
                unfinished = true
                continue
            }
            seen.insert(inode)
            receive(image, created)
        }
        if retry && unfinished {
            queue.asyncAfter(deadline: .now() + .seconds(1)) { [weak self] in self?.scan(retry: false) }
        }
    }

    private static func hasScreenshotMarker(_ url: URL) -> Bool {
        var bytes = [UInt8](repeating: 0, count: 256)
        let count = getxattr(url.path, "com.apple.metadata:kMDItemIsScreenCapture", &bytes, bytes.count, 0, XATTR_NOFOLLOW)
        guard count > 0 else { return false }
        return (try? PropertyListSerialization.propertyList(from: Data(bytes.prefix(count)), format: nil)) as? Bool == true
    }
}
