import Foundation

public struct DayTask: Identifiable, Codable, Equatable {
    public let id: UUID
    public var title: String
    public let day: String
    public var isDone: Bool
    public var calendarID: String?
    public var eventID: String?
    public var needsSync: Bool
    public init(id: UUID = UUID(), title: String, day: String, calendarID: String? = nil) {
        self.id = id; self.title = title; self.day = day; self.calendarID = calendarID
        isDone = false; eventID = nil; needsSync = calendarID != nil
    }
    public var eventMarker: String { "Narziss task ID: \(id.uuidString)" }
    public static func dayKey(_ date: Date, calendar: Calendar = .current) -> String {
        var civil = Calendar(identifier: .gregorian); civil.timeZone = calendar.timeZone
        let parts = civil.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year!, parts.month!, parts.day!)
    }
    public func date(calendar: Calendar = .current) -> Date? {
        let values = day.split(separator: "-").compactMap { Int($0) }
        guard values.count == 3 else { return nil }
        var civil = Calendar(identifier: .gregorian); civil.timeZone = calendar.timeZone
        return civil.date(from: DateComponents(year: values[0], month: values[1], day: values[2]))
    }
}

public enum DayTaskLibrary {
    public static func load(from url: URL) throws -> [DayTask] {
        guard FileManager.default.fileExists(atPath: url.path) else { return [] }
        return try JSONDecoder().decode([DayTask].self, from: Data(contentsOf: url))
    }
    public static func write(_ tasks: [DayTask], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true,
                                               attributes: [.posixPermissions: 0o700])
        try JSONEncoder().encode(tasks).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

public enum TaskSuggestions {
    public static func cleaned(_ titles: [String]) -> [String] {
        var seen = Set<String>()
        return titles.compactMap { raw in
            let title = raw.replacingOccurrences(of: #"^\s*(?:[-•*]\s+|\d+[.)]\s+)"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, seen.insert(title.lowercased()).inserted else { return nil }
            return title
        }
    }
}
