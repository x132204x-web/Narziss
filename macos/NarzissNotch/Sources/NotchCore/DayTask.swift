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
    /// Conservative fallback when Apple Intelligence isn't available. Keep compound objects intact.
    public static func basicExtraction(_ transcript: String) -> [String] {
        let verbs = "finish|complete|submit|send|email|call|buy|review|write|prepare|read|study|pay|book|schedule|attend|meet|pick up|clean|wash|do|make|check|visit|collect|return|plan|practice|take|go|work|bring|renew|deliver|exercise|decide|discuss|organize|organise|choose|arrange|confirm|update|resolve|fix|order|compare|research|contact"
        let prefix = #"(?:(?:I\s+)?(?:need\s+to|have\s+to|want\s+to|must|should|will)\s+)?"#
        var text = transcript.replacingOccurrences(of: #"(?i)(?:,\s*(?:and\s+)?|\s+and(?:\s+then)?\s+)(?="# + prefix + "(?:" + verbs + #")\b)"#, with: "\n", options: .regularExpression)
        text = text.replacingOccurrences(of: #"(?<=[.!?])\s+|[。；，、]|然后|接着|还要|还有"#, with: "\n", options: .regularExpression)
        let titles = text.components(separatedBy: .newlines).compactMap { raw -> String? in
            var title = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            title = title.replacingOccurrences(of: #"(?i)^(?:(?:today|first|second|third|next|then|finally|also|and)[,:]?\s+)+"#, with: "", options: .regularExpression)
            guard title.range(of: #"(?i)^(?:I\s+)?(?:already\b|have already\b|finished\b|completed\b|don't need to\b|do not need to\b|won't\b|will not\b)"#, options: .regularExpression) == nil,
                  title.range(of: #"^(?:我)?(?:已经|已經|不需要|不用|已完成|取消)"#, options: .regularExpression) == nil else { return nil }
            // Explicit intent is actionable even when its verb is outside our
            // small fallback vocabulary. Spoken lead-ins need not start with I.
            let intent = #"(?i)^(?:.*?\bI\s+(?:also\s+)?)?(?:need to|have to|want to|must|should|will|plan to|would like to|don't forget to|remember to)\s+"#
            let explicitIntent = title.range(of: intent, options: .regularExpression) != nil
            title = title.replacingOccurrences(of: intent, with: "", options: .regularExpression)
            title = title.replacingOccurrences(of: #"^(?:今天|今日|首先|最后|最後)*(?:我需要|我要|我得|我应该|我應該|需要|要)?"#, with: "", options: .regularExpression)
            title = title.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".!?。；;")))
            let actionable = title.range(of: "(?i)^(?:" + verbs + #")\b"#, options: .regularExpression) != nil
                || title.range(of: #"^(?:完成|提交|发送|發送|买|買|打电话|打電話|写|寫|复习|複習|准备|準備|阅读|閱讀|支付|预约|預約|参加|參加|整理|学习|學習|联系|聯繫|取|去|做|检查|檢查|练习|練習)"#, options: .regularExpression) != nil
            return (actionable || explicitIntent) && !title.isEmpty ? title : nil
        }
        return cleaned(titles)
    }
}
