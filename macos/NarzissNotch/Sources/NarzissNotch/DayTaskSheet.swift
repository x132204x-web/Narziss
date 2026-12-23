import AppKit
import SwiftUI
import NotchCore

struct DayTaskSheet: View {
    @ObservedObject var calendar: CalendarStore
    @ObservedObject var tasks: DayTaskStore
    let isPreview: Bool
    let onSaved: (Date) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var day: Date
    @State private var tasksText = ""
    @State private var calendarID = ""

    init(calendar: CalendarStore, tasks: DayTaskStore, isPreview: Bool, onSaved: @escaping (Date) -> Void) {
        self.calendar = calendar; self.tasks = tasks; self.isPreview = isPreview; self.onSaved = onSaved
        _day = State(initialValue: calendar.selectedDate)
    }
    private var titles: [String] { TaskSuggestions.cleaned(tasksText.components(separatedBy: .newlines)) }
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    HStack {
                        Text("Add tasks").notchFont(size: 20, weight: .semibold)
                        Spacer()
                        DatePicker("Day", selection: $day, displayedComponents: .date).labelsHidden()
                    }
                    Text("One task per line.").notchFont(size: 12).foregroundStyle(.secondary)
                    TextEditor(text: $tasksText).notchFont(size: 13).frame(height: 130)
                        .padding(8).background(Ink.surface, in: RoundedRectangle(cornerRadius: 10))
                        .accessibilityLabel("Tasks to save, one per line")
                    if !isPreview {
                        if !calendar.hasAccess {
                            Button(calendar.isDenied ? "Open Calendar Settings" : "Allow Calendar Access") {
                                if calendar.isDenied { openPrivacy("Calendars") }
                                else { Task { await calendar.activate(); chooseCalendar() } }
                            }.disabled(calendar.isRequestingAccess)
                        } else if calendar.writableCalendars.isEmpty {
                            Text("Add a writable calendar in Apple Calendar to save tasks.")
                                .notchFont(size: 12).foregroundStyle(.orange)
                        } else {
                            Picker("Apple Calendar", selection: $calendarID) {
                                ForEach(calendar.writableCalendars, id: \.calendarIdentifier) {
                                    Text($0.title).tag($0.calendarIdentifier)
                                }
                            }
                            Text("Each task becomes an all-day event on the selected date.")
                                .notchFont(size: 11).foregroundStyle(.secondary)
                        }
                    }
                    if let error = tasks.error { Text(error).notchFont(size: 11).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                }.padding(24)
            }
            Divider()
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button(isPreview ? "Save Tasks" : "Save to Apple Calendar") { save() }
                    .buttonStyle(.borderedProminent)
                    .disabled(titles.isEmpty || (!isPreview && !hasDestination))
            }.padding(18)
        }
        .frame(width: 480, height: 400).preferredColorScheme(.dark)
        .onChange(of: calendar.writableCalendars.map(\.calendarIdentifier), initial: true) { _, _ in
            chooseCalendar()
        }
    }
    private var hasDestination: Bool {
        calendar.writableCalendars.contains { $0.calendarIdentifier == calendarID }
    }
    private func chooseCalendar() {
        if !hasDestination { calendarID = calendar.defaultTaskCalendarID ?? "" }
    }
    private func save() {
        let saved: Bool
        if isPreview {
            saved = tasks.add(titles, on: day, calendarID: nil)
        } else {
            guard hasDestination else { return }
            saved = tasks.add(titles, on: day, calendarID: calendarID, sync: calendar.syncTaskEvent)
        }
        if saved { onSaved(day); dismiss() }
    }
}
