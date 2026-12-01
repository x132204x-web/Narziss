import Combine
import Foundation
import NotchCore

/// Suggestions are a preview only. Nothing is written to a checklist or Calendar
/// until the user reviews and saves the finished plan.
@MainActor
final class LiveTaskSuggestions: ObservableObject {
    @Published private(set) var titles: [String] = []
    @Published private(set) var isUpdating = false
    @Published private(set) var note: String?
    private let debounce: Duration
    private let extract: (String) async throws -> ExtractedTasks
    private var work: Task<Void, Never>?
    private var generation = UUID()
    private var input = ""

    init(debounce: Duration = .milliseconds(700), extract: ((String) async throws -> ExtractedTasks)? = nil) {
        self.debounce = debounce
        self.extract = extract ?? { try await VoiceTaskExtraction.extract($0) }
    }
    func update(_ transcript: String) {
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text != input else { return }
        input = text; stop()
        // Immediate suggestions keep up with speech. Refine after a short pause
        // rather than sending a model request for every recognized word.
        titles = TaskSuggestions.basicExtraction(text)
        guard !text.isEmpty, text.count <= 12_000 else { return }
        let token = generation
        work = Task { [weak self] in
            guard let self else { return }
            do {
                try await Task.sleep(for: debounce)
                try Task.checkCancellation()
                guard token == generation else { return }
                isUpdating = true
                let result = try await extract(text)
                guard !Task.isCancelled, token == generation else { return }
                let refined = TaskSuggestions.cleaned(result.titles)
                if !refined.isEmpty || titles.isEmpty { titles = refined }
                note = result.note
                isUpdating = false
            } catch {
                guard token == generation else { return }
                isUpdating = false
            }
        }
    }
    func stop() {
        generation = UUID(); work?.cancel(); work = nil; isUpdating = false
    }
}
