import Foundation

/// A recognition result may describe just the latest phrase. Keep earlier
/// phrases separate from the one hypothesis that is still being revised.
public struct DictationTranscript {
    private struct Phrase {
        var text: String
        var start: TimeInterval?
        var end: TimeInterval?
    }
    private var phrases: [Phrase] = []
    public init() {}
    public var text: String { phrases.map(\.text).joined(separator: "\n") }

    public mutating func receive(_ raw: String, audioStart: TimeInterval? = nil, audioEnd: TimeInterval? = nil) {
        var incoming = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !incoming.isEmpty else { return }
        let timed = audioStart != nil && audioEnd != nil && audioStart!.isFinite && audioEnd!.isFinite
            && audioStart! >= 0 && audioEnd! > audioStart!
        let start = timed ? audioStart : nil
        let end = timed ? audioEnd : nil
        guard let last = phrases.last else { phrases = [Phrase(text: incoming, start: start, end: end)]; return }

        // Timing distinguishes a repeated instruction from a revision of the
        // same words. Some partial results have no useful timing information.
        if let start, let oldStart = last.start, let oldEnd = last.end,
           start >= oldEnd - 0.1, start > oldStart + 0.1 {
            phrases.append(Phrase(text: incoming, start: start, end: end)); return
        }
        let archived = phrases.dropLast().map(\.text).joined(separator: " ")
        let archivedKey = Self.key(archived)
        let incomingKey = Self.key(incoming)
        if !archivedKey.isEmpty, incomingKey.hasPrefix(archivedKey) {
            // A later result can become cumulative again. Strip the already
            // retained prefix, so the final callback does not duplicate it.
            incoming = Self.dropping(archivedKey.count, from: incoming)
            guard !incoming.isEmpty else { return }
            replaceLast(incoming, start: last.start, end: end); return
        }
        let oldKey = Self.key(last.text)
        let nextKey = Self.key(incoming)
        // A shrinking partial can arrive while the decoder catches up again.
        if oldKey != nextKey, oldKey.hasPrefix(nextKey) { return }
        if let start, let end, let oldStart = last.start, let oldEnd = last.end,
           abs(start - oldStart) <= 0.25, end > oldStart, start < oldEnd {
            replaceLast(incoming, start: start, end: end); return
        }
        if nextKey == oldKey || nextKey.hasPrefix(oldKey) {
            replaceLast(incoming, start: start ?? last.start, end: end ?? last.end); return
        }
        let old = Array(oldKey), next = Array(nextKey)
        let cjk = last.text.contains(where: { $0.unicodeScalars.contains { (0x3400...0x9FFF).contains($0.value) } })
        let minimumOverlap = cjk ? 2 : 6
        let maxOverlap = min(old.count, next.count)
        if maxOverlap >= minimumOverlap {
            for count in stride(from: maxOverlap, through: minimumOverlap, by: -1) {
                if old.suffix(count).elementsEqual(next.prefix(count)) {
                    let suffix = Self.dropping(count, from: incoming)
                    let separator = cjk ? "" : " "
                    replaceLast(last.text + separator + suffix, start: last.start, end: end ?? last.end)
                    return
                }
            }
        }
        let boundary = last.text.last.map { ".!?。！？;；".contains($0) } == true
        let common = zip(old, next).prefix(while: { $0 == $1 }).count
        let revision = common >= (cjk ? 2 : 3) && Double(common) / Double(max(1, min(old.count, next.count))) >= 0.65
        let singleWord = last.text.split(whereSeparator: \.isWhitespace).count == 1 && old.count <= 12 && !cjk
        if !boundary && (revision || singleWord) {
            replaceLast(incoming, start: start ?? last.start, end: end ?? last.end)
        } else {
            // Without timing, preserve a distinct phrase instead of discarding
            // words when the recognizer resets its rolling hypothesis.
            phrases.append(Phrase(text: incoming, start: start, end: end))
        }
    }
    private mutating func replaceLast(_ text: String, start: TimeInterval?, end: TimeInterval?) {
        phrases[phrases.count - 1] = Phrase(text: text, start: start, end: end)
    }
    private static func key(_ text: String) -> String {
        String(text.lowercased().filter { $0.isLetter || $0.isNumber })
    }
    private static func dropping(_ count: Int, from text: String) -> String {
        var consumed = 0
        var index = text.startIndex
        while index < text.endIndex, consumed < count {
            let character = text[index]
            if character.isLetter || character.isNumber { consumed += 1 }
            index = text.index(after: index)
        }
        return String(text[index...].drop(while: { $0.isWhitespace || $0.isPunctuation })).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
