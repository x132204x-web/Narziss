import Foundation

public struct Clip: Identifiable, Codable, Equatable {
    public let id: UUID
    public let text: String
    public var isPinned: Bool
    public let imageBytes: Int?
    public var isImage: Bool { imageBytes != nil }
    public init(text: String, isPinned: Bool = false, imageBytes: Int? = nil) {
        id = UUID()
        self.text = text
        self.isPinned = isPinned
        self.imageBytes = imageBytes
    }
}

/// Bounded clipboard history. Pinned items count toward the cap and survive clearing recents.
public struct ClipboardHistory {
    public static let imageBudget = 128 * 1024 * 1024
    public private(set) var items: [Clip] = []
    public private(set) var limit: Int
    public init(limit: Int = 500, items: [Clip] = []) {
        self.limit = max(1, limit)
        var seen = Set<String>()
        var remaining = Self.imageBudget
        self.items = items.filter {
            if let bytes = $0.imageBytes {
                guard bytes > 0, bytes <= remaining else { return false }
                remaining -= bytes
                return true
            }
            return !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                $0.text.utf8.count <= 100_000 && seen.insert($0.text).inserted
        }
        setLimit(limit)
    }
    public mutating func setLimit(_ limit: Int) {
        self.limit = max(1, limit)
        while items.count > self.limit {
            guard let index = items.lastIndex(where: { !$0.isPinned }) else { break }
            items.remove(at: index)
        }
    }

    public mutating func record(_ text: String) {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              text.utf8.count <= 100_000 else { return }
        if let index = items.firstIndex(where: { !$0.isImage && $0.text == text }) {
            let existing = items.remove(at: index)
            items.insert(existing, at: 0)
            return
        }
        insert(Clip(text: text))
    }

    public mutating func recordImage(_ clip: Clip) {
        guard let bytes = clip.imageBytes, bytes > 0, bytes <= Self.imageBudget else { return }
        var total = items.compactMap(\.imageBytes).reduce(bytes, +)
        while total > Self.imageBudget {
            guard let index = items.lastIndex(where: { $0.isImage && !$0.isPinned }) else { return }
            total -= items.remove(at: index).imageBytes ?? 0
        }
        insert(clip)
    }

    private mutating func insert(_ clip: Clip) {
        if items.count >= limit {
            guard let index = items.lastIndex(where: { !$0.isPinned }) else { return }
            items.remove(at: index)
        }
        items.insert(clip, at: 0)
    }

    public mutating func togglePin(_ id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].isPinned.toggle()
    }
    public mutating func remove(_ id: UUID) { items.removeAll { $0.id == id } }
    public mutating func clearRecents() { items.removeAll { !$0.isPinned } }
    public mutating func clearAll() { items.removeAll() }
    public func matching(_ query: String) -> [Clip] {
        let filtered = items.filter { query.isEmpty || $0.text.localizedCaseInsensitiveContains(query) }
        return filtered.filter(\.isPinned) + filtered.filter { !$0.isPinned }
    }
}
