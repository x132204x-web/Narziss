import SwiftUI
import Foundation
import NotchCore

@MainActor
final class DayTaskStore: ObservableObject {
    @Published private(set) var items: [DayTask] = []
    @Published var error: LocalizedStringKey?
    private let url: URL
    private var readable = true
    init(url: URL? = nil, isPreview: Bool = ProcessInfo.processInfo.arguments.contains("--preview")) {
        let root = isPreview
            ? FileManager.default.temporaryDirectory.appendingPathComponent("NarzissNotch-preview-\(ProcessInfo.processInfo.processIdentifier)")
            : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Narziss Notch")
        self.url = url ?? root.appendingPathComponent("daily-tasks.json")
        do { items = try DayTaskLibrary.load(from: self.url) }
        catch { readable = false; self.error = "Could not read daily tasks. The existing file was preserved: \(error.localizedDescription)" }
    }
    func tasks(on date: Date) -> [DayTask] {
        let tasks = items.filter { $0.day == DayTask.dayKey(date) }
        return tasks.filter { !$0.isDone } + tasks.filter(\.isDone)
    }
    func pending(on date: Date) -> Int { tasks(on: date).filter(\.needsSync).count }
    @discardableResult func add(_ titles: [String], on date: Date, calendarID: String?, sync: ((DayTask) throws -> String)? = nil) -> Bool {
        let titles = TaskSuggestions.cleaned(titles)
        guard !titles.isEmpty else { error = "Add at least one task before saving."; return false }
        guard titles.allSatisfy({ $0.count <= 500 }) else { error = "Keep each task under 500 characters."; return false }
        let key = DayTask.dayKey(date)
        var updated = items
        for title in titles {
            if let i = updated.firstIndex(where: { $0.day == key && $0.title.caseInsensitiveCompare(title) == .orderedSame }) {
                if let calendarID, updated[i].calendarID == nil || (updated[i].eventID == nil && updated[i].needsSync) { updated[i].calendarID = calendarID; updated[i].needsSync = true }
            } else { updated.append(DayTask(title: title, day: key, calendarID: calendarID)) }
        }
        guard persist(updated) else { return false }
        return synchronize(on: date, using: sync)
    }
    func toggleDone(_ id: UUID, sync: ((DayTask) throws -> String)? = nil) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        var updated = items
        updated[index].isDone.toggle()
        updated[index].needsSync = updated[index].calendarID != nil
        guard persist(updated), let date = updated[index].date() else { return }
        _ = synchronize(on: date, using: sync)
    }
    @discardableResult func synchronize(on date: Date, using sync: ((DayTask) throws -> String)?) -> Bool {
        let pending = tasks(on: date).filter(\.needsSync)
        guard !pending.isEmpty else { return true }
        guard let sync else { error = "Tasks are saved locally. Apple Calendar sync is pending."; return false }
        for task in pending {
            do {
                let eventID = try sync(task)
                guard let index = items.firstIndex(where: { $0.id == task.id }) else { continue }
                var updated = items; updated[index].eventID = eventID; updated[index].needsSync = false
                guard persist(updated) else { return false }
            } catch { self.error = "Tasks are saved locally, but Apple Calendar sync failed: \(error.localizedDescription)"; return false }
        }
        return true
    }
    private func persist(_ updated: [DayTask]) -> Bool {
        guard readable else { error = "Restore daily-tasks.json before making changes."; return false }
        do { try DayTaskLibrary.write(updated, to: url); items = updated; error = nil; return true }
        catch { self.error = "Could not save daily tasks: \(error.localizedDescription)"; return false }
    }
}
