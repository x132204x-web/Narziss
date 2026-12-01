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
    @State private var exportEvents: Bool
    @State private var calendarID = ""
    @State private var optionsExpanded = false

    init(calendar: CalendarStore, tasks: DayTaskStore, isPreview: Bool, onSaved: @escaping (Date) -> Void) {
        self.calendar = calendar; self.tasks = tasks; self.isPreview = isPreview; self.onSaved = onSaved
        _day = State(initialValue: calendar.selectedDate)
        _exportEvents = State(initialValue: !isPreview)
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
                    DisclosureGroup("Calendar options", isExpanded: $optionsExpanded) {
                        VStack(alignment: .leading, spacing: 12) {
                            Toggle("Add to Apple Calendar", isOn: $exportEvents).disabled(isPreview)
                            if exportEvents {
                                if calendar.hasAccess, !calendar.writableCalendars.isEmpty {
                                    Picker("Calendar", selection: $calendarID) {
                                        ForEach(calendar.writableCalendars, id: \.calendarIdentifier) { Text($0.title).tag($0.calendarIdentifier) }
                                    }
                                } else {
                                    Button(calendar.isDenied ? "Open Settings" : "Allow Calendar Access") {
                                        if calendar.isDenied { openPrivacy("Calendars") }
                                        else { Task { await calendar.activate(); chooseCalendar() } }
                                    }
                                }
                            }
                        }.padding(.top, 10)
                    }.notchFont(size: 11).foregroundStyle(.secondary)
                    if let error = tasks.error { Text(error).notchFont(size: 11).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                }.padding(24)
            }
            Divider()
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save \(titles.count) Tasks") { save() }.buttonStyle(.borderedProminent)
                    .disabled(titles.isEmpty || (exportEvents && (!calendar.hasAccess || calendarID.isEmpty)))
            }.padding(18)
        }
        .frame(width: 480, height: 380).preferredColorScheme(.dark)
        .task {
            chooseCalendar()
            if exportEvents && (!calendar.hasAccess || calendarID.isEmpty) { optionsExpanded = true }
        }
        .onChange(of: calendar.authorization) { _, _ in chooseCalendar() }
    }
    private func chooseCalendar() {
        if !calendar.writableCalendars.contains(where: { $0.calendarIdentifier == calendarID }) {
            calendarID = calendar.defaultTaskCalendarID ?? ""
        }
    }
    private func save() {
        let sync: ((DayTask) throws -> String)?
        if exportEvents { sync = { try calendar.syncTaskEvent($0) } } else { sync = nil }
        if tasks.add(titles, on: day, calendarID: exportEvents ? calendarID : nil, sync: sync) { onSaved(day); dismiss() }
    }
}
