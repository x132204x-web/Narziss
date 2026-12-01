import AppKit
import SwiftUI
import NotchCore

struct VoicePlanSheet: View {
    @ObservedObject var calendar: CalendarStore
    @ObservedObject var tasks: DayTaskStore
    let isPreview: Bool
    let onSaved: (Date) -> Void
    @StateObject private var speech = DaySpeechRecorder()
    @Environment(\.dismiss) private var dismiss
    @AppStorage("voicePlan.language") private var language = "en-US"
    @State private var day = Date()
    @State private var tasksText = ""
    @State private var exportEvents: Bool
    @State private var calendarID = ""
    @State private var extracting = false
    @State private var note: String?
    @State private var error: String?
    @State private var operation: Task<Void, Never>?
    init(calendar: CalendarStore, tasks: DayTaskStore, isPreview: Bool, onSaved: @escaping (Date) -> Void) {
        self.calendar = calendar; self.tasks = tasks; self.isPreview = isPreview; self.onSaved = onSaved
        _exportEvents = State(initialValue: !isPreview)
    }
    private var titles: [String] { TaskSuggestions.cleaned(tasksText.components(separatedBy: .newlines)) }
    private var busy: Bool { speech.isBusy || extracting }
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Plan your day").notchFont(size: 19, weight: .semibold)
                        Spacer()
                        DatePicker("Day", selection: $day, displayedComponents: .date).labelsHidden().accessibilityLabel("Task day")
                    }
                    Text("Speak what you want to finish, then review one task per line before saving.")
                        .notchFont(size: 12).foregroundStyle(.secondary)
                    HStack {
                        Picker("Language", selection: $language) {
                            Text("English").tag("en-US")
                            Text("Chinese / 中文").tag("zh-CN")
                            Text("System language").tag("system")
                        }.frame(width: 230).disabled(speech.isRecording || busy)
                        Spacer()
                        if speech.isRecording {
                            Button { extract() } label: { Label("Stop & Extract", systemImage: "stop.circle.fill") }
                        } else {
                            Button {
                                operation?.cancel()
                                operation = Task { await speech.start(language: language == "system" ? Locale.current.identifier : language) }
                            } label: { Label(speech.isPreparing ? "Requesting access…" : "Start Recording", systemImage: "mic.fill") }
                            .disabled(busy)
                        }
                    }.notchFont(size: 12)
                    if speech.isRecording { Text("Listening… Press Stop & Extract when you’re finished.").notchFont(size: 11).foregroundStyle(Ink.accent) }
                    TextEditor(text: $speech.transcript).notchFont(size: 13).frame(height: 100)
                        .padding(6).background(Ink.surface, in: RoundedRectangle(cornerRadius: 8))
                        .accessibilityLabel("Spoken or typed daily plan")
                        .disabled(speech.isRecording || busy)
                    HStack {
                        Text("You can also type or edit your plan above.").notchFont(size: 11).foregroundStyle(.secondary)
                        Spacer()
                        if busy { ProgressView().controlSize(.small) }
                        Button("Extract Tasks") { extract() }
                            .disabled(speech.isRecording || busy || speech.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                    if let message = speech.error ?? error { Text(message).notchFont(size: 11).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                    HStack {
                        Text("Review tasks").notchFont(size: 13, weight: .semibold)
                        Spacer()
                        Text("\(titles.count) tasks · one per line").notchFont(size: 11).foregroundStyle(.secondary)
                    }
                    TextEditor(text: $tasksText).notchFont(size: 13).frame(height: 100)
                        .padding(6).background(Ink.surface, in: RoundedRectangle(cornerRadius: 8))
                        .accessibilityLabel("Tasks to save, one per line").disabled(busy || speech.isRecording)
                    if let note { Text(note).notchFont(size: 10).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                    Toggle("Also add all-day events to Apple Calendar", isOn: $exportEvents)
                        .disabled(isPreview || speech.isRecording || busy)
                    if exportEvents {
                        if calendar.hasAccess, !calendar.writableCalendars.isEmpty {
                            Picker("Calendar", selection: $calendarID) {
                                ForEach(calendar.writableCalendars, id: \.calendarIdentifier) { item in
                                    Text(item.title).tag(item.calendarIdentifier)
                                }
                            }
                            Text("Tick tasks off in Notch. Completed events get a ✓ in Apple Calendar.").notchFont(size: 10).foregroundStyle(.secondary)
                        } else {
                            HStack {
                                Text("Calendar access and an editable calendar are needed.").notchFont(size: 11).foregroundStyle(.orange)
                                Button(calendar.isDenied ? "Open Settings" : "Allow Calendar Access") {
                                    if calendar.isDenied { openPrivacy("Calendars") }
                                    else { Task { await calendar.activate(); chooseCalendar() } }
                                }
                            }
                        }
                    }
                    if let message = tasks.error { Text(message).notchFont(size: 11).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true) }
                    Text(isPreview ? "Preview: sample tasks stay in temporary storage; Apple Calendar export is disabled." : "macOS handles speech recognition; some languages may use Apple’s servers. Notch keeps only the task titles you save.")
                        .notchFont(size: 10).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }.padding(22)
            }
            Divider()
            HStack {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save \(titles.count) Tasks") { save() }.buttonStyle(.borderedProminent)
                    .disabled(titles.isEmpty || busy || speech.isRecording || (exportEvents && (!calendar.hasAccess || calendarID.isEmpty)))
            }.padding(18)
        }
        .frame(width: 550, height: 660).preferredColorScheme(.dark)
        .task { chooseCalendar() }
        .onChange(of: calendar.authorization) { _, _ in chooseCalendar() }
        .onDisappear { operation?.cancel(); speech.cancel() }
    }
    private func chooseCalendar() {
        if !calendar.writableCalendars.contains(where: { $0.calendarIdentifier == calendarID }) {
            calendarID = calendar.defaultTaskCalendarID ?? ""
        }
    }
    private func extract() {
        operation?.cancel(); extracting = true; error = nil
        operation = Task {
            if speech.isRecording { _ = await speech.finish() }
            let text = speech.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !Task.isCancelled else { extracting = false; return }
            guard !text.isEmpty else { error = "No speech was captured. Try recording again or type your plan."; extracting = false; return }
            guard text.count <= 12_000 else { error = "Please split this into shorter plans (under 12,000 characters)."; extracting = false; return }
            do {
                let result = try await VoiceTaskExtraction.extract(text)
                guard !Task.isCancelled else { extracting = false; return }
                tasksText = result.titles.joined(separator: "\n"); note = result.note
                if result.titles.isEmpty { error = "No unfinished tasks were found. Edit your plan or add tasks to the review list yourself." }
            } catch is CancellationError { }
            catch { self.error = "Could not extract tasks. You can enter them in the review list." }
            extracting = false
        }
    }
    private func save() {
        speech.cancel()
        let sync: ((DayTask) throws -> String)?
        if exportEvents { sync = { try calendar.syncTaskEvent($0) } } else { sync = nil }
        if tasks.add(titles, on: day, calendarID: exportEvents ? calendarID : nil, sync: sync) {
            onSaved(day); dismiss()
        }
    }
}
