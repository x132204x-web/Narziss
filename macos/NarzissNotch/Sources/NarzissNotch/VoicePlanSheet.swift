import AppKit
import SwiftUI
import NotchCore

struct VoicePlanSheet: View {
    @ObservedObject var calendar: CalendarStore
    @ObservedObject var tasks: DayTaskStore
    let isPreview: Bool
    let onSaved: (Date) -> Void
    @StateObject private var speech = DaySpeechRecorder()
    @StateObject private var live = LiveTaskSuggestions()
    @Environment(\.dismiss) private var dismiss
    @AppStorage("voicePlan.language") private var language = "en-US"
    @State private var day = Date()
    @State private var tasksText = ""
    @State private var exportEvents: Bool
    @State private var calendarID = ""
    @State private var reviewing = false
    @State private var optionsExpanded = false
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
    private var hasPlan: Bool { !speech.transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    private var languageName: String { language == "en-US" ? "English" : language == "zh-CN" ? "中文" : "System language" }
    private var dayName: String { Calendar.current.isDateInToday(day) ? "Today" : day.formatted(date: .abbreviated, time: .omitted) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(reviewing ? "Review your tasks" : "Plan your day").notchFont(size: 20, weight: .semibold)
                        Spacer()
                        Text(dayName).notchFont(size: 12).foregroundStyle(.secondary)
                    }
                    Text(reviewing ? "Edit anything before saving. One task per line." : "Say your whole plan. Pause whenever you need.")
                        .notchFont(size: 12).foregroundStyle(.secondary)
                    if reviewing { reviewEditor } else {
                        planEditor
                        if !live.titles.isEmpty { livePreview }
                    }
                    if let message = speech.error ?? error ?? tasks.error {
                        Text(message).notchFont(size: 11).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    }
                    if reviewing {
                        Text(isPreview ? "Preview · temporary checklist" : exportEvents ? "Notch + Apple Calendar" : "Notch checklist")
                            .notchFont(size: 11).foregroundStyle(.secondary)
                    }
                    DisclosureGroup("Options", isExpanded: $optionsExpanded) { options.padding(.top, 10) }
                        .notchFont(size: 11).foregroundStyle(.secondary)
                        .disabled(busy || speech.isRecording)
                }.padding(24)
            }
            Divider()
            HStack(spacing: 12) {
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                if reviewing { Button("Back") { reviewing = false; error = nil } }
                Spacer()
                if busy { ProgressView().controlSize(.small) }
                primaryAction
            }.padding(18)
        }
        .frame(width: 480, height: !reviewing && !live.titles.isEmpty ? 520 : 440).preferredColorScheme(.dark)
        .task { chooseCalendar() }
        .onChange(of: calendar.authorization) { _, _ in chooseCalendar() }
        .onReceive(speech.$transcript) { text in
            if !reviewing && !extracting { live.update(text) }
        }
        .onDisappear { operation?.cancel(); live.stop(); speech.cancel() }
    }

    private var planEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label(speech.isRecording ? "Listening · keep going" : languageName,
                      systemImage: speech.isRecording ? "waveform" : "mic")
                    .foregroundStyle(speech.isRecording ? Ink.accent : Color.secondary)
                Spacer()
                if hasPlan && !speech.isRecording {
                    Button("Record more") { record() }.disabled(busy)
                }
            }.notchFont(size: 11)
            ZStack(alignment: .topLeading) {
                TextEditor(text: $speech.transcript).notchFont(size: 13)
                    .accessibilityLabel("Spoken or typed daily plan")
                    .disabled(speech.isRecording || busy)
                if !hasPlan {
                    Text(speech.isRecording ? "Your words will appear here…" : "Speak freely, or type your plan here…")
                        .notchFont(size: 13).foregroundStyle(.tertiary)
                        .padding(.horizontal, 5).padding(.top, 7).allowsHitTesting(false)
                }
            }.frame(height: live.titles.isEmpty ? 150 : 100).padding(8).background(Ink.surface, in: RoundedRectangle(cornerRadius: 10))
        }
    }
    private var livePreview: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("\(live.titles.count) \(live.titles.count == 1 ? "task" : "tasks") so far").notchFont(size: 12, weight: .medium)
                Spacer()
                if live.isUpdating { ProgressView().controlSize(.mini).accessibilityLabel("Updating task suggestions") }
            }
            ForEach(Array(live.titles.suffix(3).enumerated()), id: \.offset) { _, title in
                HStack(alignment: .top, spacing: 8) {
                    Text("•").foregroundStyle(Ink.accent)
                    Text(title).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }.notchFont(size: 12)
            }
            if live.titles.count > 3 {
                Text("+\(live.titles.count - 3) earlier · Review all when finished")
                    .notchFont(size: 10).foregroundStyle(.secondary)
            }
        }.accessibilityElement(children: .contain).accessibilityLabel("Live task suggestions")
    }
    private var reviewEditor: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(titles.count) tasks").notchFont(size: 11).foregroundStyle(.secondary)
            TextEditor(text: $tasksText).notchFont(size: 13).frame(height: 150)
                .padding(8).background(Ink.surface, in: RoundedRectangle(cornerRadius: 10))
                .accessibilityLabel("Tasks to save, one per line").disabled(busy)
        }
    }
    @ViewBuilder private var primaryAction: some View {
        if reviewing {
            Button("Save \(titles.count) Tasks") { save() }.buttonStyle(.borderedProminent)
                .disabled(titles.isEmpty || busy || (exportEvents && (!calendar.hasAccess || calendarID.isEmpty)))
        } else if speech.isRecording {
            Button { extract() } label: { Label("Stop & Review", systemImage: "stop.fill") }
                .buttonStyle(.borderedProminent)
        } else if hasPlan {
            Button(extracting ? "Finding tasks…" : "Review tasks") { extract() }
                .buttonStyle(.borderedProminent).disabled(busy)
        } else {
            Button { record() } label: { Label(speech.isPreparing ? "Requesting access…" : "Start recording", systemImage: "mic.fill") }
                .buttonStyle(.borderedProminent).disabled(busy)
        }
    }
    private var options: some View {
        VStack(alignment: .leading, spacing: 12) {
            DatePicker("Day", selection: $day, displayedComponents: .date)
            Picker("Language", selection: $language) {
                Text("English").tag("en-US")
                Text("Chinese / 中文").tag("zh-CN")
                Text("System language").tag("system")
            }
            Toggle("Add to Apple Calendar", isOn: $exportEvents).disabled(isPreview)
            if exportEvents {
                if calendar.hasAccess, !calendar.writableCalendars.isEmpty {
                    Picker("Calendar", selection: $calendarID) {
                        ForEach(calendar.writableCalendars, id: \.calendarIdentifier) { Text($0.title).tag($0.calendarIdentifier) }
                    }
                } else {
                    Text("Choose an editable calendar to save events.").fixedSize(horizontal: false, vertical: true)
                    Button(calendar.isDenied ? "Open Settings" : "Allow Calendar Access") {
                        if calendar.isDenied { openPrivacy("Calendars") }
                        else { Task { await calendar.activate(); chooseCalendar() } }
                    }
                }
            }
            if let message = note ?? live.note { Text(message).fixedSize(horizontal: false, vertical: true) }
            Text(isPreview ? "Sample tasks stay in temporary storage. Calendar export is disabled." : "Speech is handled by macOS; some languages use Apple’s servers. Only saved task titles are kept by Notch.")
                .fixedSize(horizontal: false, vertical: true)
        }.notchFont(size: 11)
    }
    private func record() {
        operation?.cancel(); error = nil
        operation = Task { await speech.start(language: language == "system" ? Locale.current.identifier : language) }
    }
    private func chooseCalendar() {
        if !calendar.writableCalendars.contains(where: { $0.calendarIdentifier == calendarID }) {
            calendarID = calendar.defaultTaskCalendarID ?? ""
        }
    }
    private func extract() {
        operation?.cancel(); live.stop(); extracting = true; error = nil
        operation = Task {
            if speech.isRecording { _ = await speech.finish() }
            let text = speech.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !Task.isCancelled else { extracting = false; return }
            guard !text.isEmpty else { error = "Nothing captured yet. Try again or type your plan."; extracting = false; return }
            guard text.count <= 12_000 else { error = "Please split this into shorter plans (under 12,000 characters)."; extracting = false; return }
            do {
                let result = try await VoiceTaskExtraction.extract(text)
                guard !Task.isCancelled else { extracting = false; return }
                tasksText = result.titles.joined(separator: "\n"); note = result.note; reviewing = true
                if exportEvents && (!calendar.hasAccess || calendarID.isEmpty) { optionsExpanded = true }
                if result.titles.isEmpty { error = "No clear tasks found. Add them below, or go back to your plan." }
            } catch is CancellationError { }
            catch { self.error = "Could not find tasks. Add them below."; reviewing = true }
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
