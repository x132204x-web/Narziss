import AppKit
import SwiftUI
import EventKit
import NotchCore

enum Ink {
    static let muted = Color(white: 0.65)
    static let surface = Color(white: 0.085)
    static let accent = Color(red: 0.75, green: 0.87, blue: 0.63)
}

struct NotchView: View {
    @ObservedObject var state: NotchState
    @ObservedObject var clipboard: ClipboardStore
    @ObservedObject var calendar: CalendarStore
    @ObservedObject var dayTasks: DayTaskStore
    @ObservedObject var music: MusicStore
    @ObservedObject var timer: CountdownStore
    @ObservedObject var appearance: NotchAppearance
    @ObservedObject var alarm: TimerAlarm
    @ObservedObject var ideas: IdeaStore
    var onSettings: () -> Void
    var body: some View {
        VStack(spacing: 0) {
            if state.expanded {
                compactHeader
                HStack(spacing: 4) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 4) {
                            ForEach(NotchTab.allCases) { tab in
                                Button { state.tab = tab } label: {
                                    Text(LocalizedStringKey(tab.rawValue)).lineLimit(1)
                                        .notchFont(size: 12, weight: .semibold)
                                        .padding(.horizontal, 6).frame(height: 28)
                                        .background(state.tab == tab ? Color.white.opacity(0.12) : .clear, in: Capsule())
                                }
                                .foregroundStyle(state.tab == tab ? .white : Ink.muted)
                                .help(LocalizedStringKey(tab.rawValue)).accessibilityLabel(LocalizedStringKey(tab.rawValue))
                                .accessibilityAddTraits(state.tab == tab ? .isSelected : [])
                            }
                        }
                    }.frame(height: 28)
                    iconButton(state.pinned ? "pin.fill" : "pin", "Keep notch open") { state.pinned.toggle() }
                        .foregroundStyle(state.pinned ? Ink.accent : Ink.muted)
                    iconButton("chevron.up", "Fold notch") { state.close() }
                }
                .padding(.horizontal, 12).padding(.top, 8)
                Group {
                    switch state.tab {
                    case .clock: ClockPane(timer: timer, alarm: alarm)
                    case .calendar: CalendarPane(store: calendar, tasks: dayTasks, isPreview: clipboard.isPreview, onModal: { state.interacting = $0 })
                    case .clipboard: ClipboardPane(store: clipboard, onModal: { state.interacting = $0 })
                    case .music: MusicPane(store: music)
                    case .ideas: IdeasPane(store: ideas, onModal: { state.interacting = $0 })
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .frame(width: state.width / state.contentScale, height: state.height / state.contentScale, alignment: .top)
        .scaleEffect(state.contentScale, anchor: .top)
        .frame(width: state.width, height: state.height, alignment: .top)
        .background(state.expanded ? Color.black : Color.clear, in: UnevenRoundedRectangle(bottomLeadingRadius: state.expanded ? 30 : 16,
                                                        bottomTrailingRadius: state.expanded ? 30 : 16))
        .foregroundStyle(.white).preferredColorScheme(.dark)
        .buttonStyle(.plain).tint(Ink.accent)
        .contentShape(Rectangle())
        .environmentObject(appearance)
        .environment(\.locale, appearance.language.locale)
        .onChange(of: appearance.textScale) { _, _ in state.resize?() }
        .onChange(of: appearance.width) { _, _ in state.resize?() }
        .onHover { state.hover($0) }
        .onExitCommand { state.close() }
    }
    private var compactHeader: some View {
        HStack(spacing: 0) {
            TimelineView(.periodic(from: .now, by: 1)) { context in
                Text(context.date, format: .dateTime.hour().minute())
                    .notchFont(size: 12, weight: .medium, design: .rounded).monospacedDigit()
                    .frame(maxWidth: .infinity)
            }
            .contentShape(Rectangle()).onTapGesture { state.close() }
            Color.clear.frame(width: state.cameraWidth / state.contentScale, height: state.topHeight / state.contentScale)
                .contentShape(Rectangle()).onTapGesture { state.close() }
                .accessibilityHidden(true)
            Button(action: onSettings) {
                Label(clipboard.isPreview ? "Preview" : "Narziss", systemImage: "gearshape")
                    .notchFont(size: 11, weight: .medium)
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .help("Settings").accessibilityLabel("Settings")
            .frame(maxWidth: .infinity)
        }
        .frame(height: state.topHeight / state.contentScale)
        .contentShape(Rectangle())
        .accessibilityLabel("Narziss Notch")
    }
}

func iconButton(_ symbol: String, _ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
    Button(action: action) {
        Image(systemName: symbol).notchFont(size: 12, weight: .medium).frame(width: 24, height: 24)
            .contentShape(Rectangle())
    }.help(title).accessibilityLabel(title)
}

struct ActionButton: View {
    let title: LocalizedStringKey
    let symbol: String
    var action: () -> Void
    var body: some View {
        Button(action: action) {
            Label(title, systemImage: symbol).notchFont(size: 12, weight: .semibold)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .foregroundStyle(.black).background(Ink.accent, in: Capsule())
        }
    }
}

private struct ClockPane: View {
    @ObservedObject var timer: CountdownStore
    @ObservedObject var alarm: TimerAlarm
    var body: some View {
        TimelineView(.periodic(from: .now, by: 0.25)) { context in
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Countdown").notchFont(size: 15, weight: .semibold)
                    Spacer()
                    Text(timer.countdown.isFinished ? "Time’s up" : (timer.countdown.isPaused ? "Paused" : (timer.countdown.isRunning ? "Counting down" : "Ready")))
                        .notchFont(size: 11).foregroundStyle(Ink.muted)
                }
                HStack(spacing: 12) {
                    Text(timer.displayLabel(at: context.date))
                        .notchFont(size: 44, weight: .light, design: .rounded).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.7).layoutPriority(1)
                        .contentTransition(.numericText()).foregroundStyle(timer.countdown.isFinished ? Ink.accent : .white)
                    Spacer(minLength: 0)
                    if timer.countdown.isRunning || timer.countdown.isPaused || timer.countdown.isFinished {
                        iconButton("arrow.counterclockwise", "Reset timer") { timer.reset() }
                    }
                    ActionButton(title: alarm.isRinging ? "Stop Alarm" : timer.countdown.isRunning ? "Pause" : (timer.countdown.isPaused ? "Resume" : "Start"),
                                 symbol: alarm.isRinging ? "stop.fill" : timer.countdown.isRunning ? "pause.fill" : "play.fill") {
                        if alarm.isRinging { alarm.stop() }
                        else if timer.countdown.isRunning { timer.pause() }
                        else if timer.countdown.isPaused { timer.countdown.resume() }
                        else { timer.start() }
                    }
                    .disabled(!timer.countdown.isRunning && !timer.countdown.isPaused && (timer.duration?.seconds ?? 0) <= 0)
                    .opacity(!timer.countdown.isRunning && !timer.countdown.isPaused && (timer.duration?.seconds ?? 0) <= 0 ? 0.45 : 1)
                }
                HStack(spacing: 8) {
                    ForEach([5, 15, 25], id: \.self) { minutes in
                        Button { timer.preset(minutes) } label: {
                            Text("\(minutes) min").notchFont(size: 12, weight: .medium)
                                .padding(.horizontal, 10).frame(height: 30)
                                .background(timer.duration?.seconds == Double(minutes * 60) ? .white.opacity(0.16) : Ink.surface, in: Capsule())
                        }
                    }
                    Spacer(minLength: 0)
                    HStack(spacing: 4) {
                        durationField("Hours", text: $timer.hoursInput)
                        Text("hr").foregroundStyle(Ink.muted).fixedSize()
                        durationField("Minutes", text: $timer.minutesInput)
                        Text("min").foregroundStyle(Ink.muted).fixedSize()
                    }.notchFont(size: 11).fixedSize(horizontal: true, vertical: false)
                }
                .disabled(timer.countdown.isRunning || timer.countdown.isPaused)
            }
        }
    }
    private func durationField(_ title: String, text: Binding<String>) -> some View {
        TextField("0", text: text)
            .textFieldStyle(.plain).multilineTextAlignment(.center)
            .notchFont(size: 12, weight: .medium, design: .monospaced)
            .frame(width: 28, height: 28)
            .background(Ink.surface, in: RoundedRectangle(cornerRadius: 7))
            .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(timer.duration == nil ? Color.orange : Color.white.opacity(0.12)))
            .accessibilityLabel(LocalizedStringKey(title))
            .help(title == "Hours" ? "Type hours (0–99)" : "Type minutes (0–59)")
    }

}

private struct CalendarPane: View {
    @ObservedObject var store: CalendarStore
    @ObservedObject var tasks: DayTaskStore
    let isPreview: Bool
    var onModal: (Bool) -> Void
    @State private var planning = false
    @Environment(\.locale) private var locale
    private var cal: Calendar {
        var calendar = Calendar.current
        calendar.locale = locale
        return calendar
    }
    private var daily: [DayTask] { tasks.tasks(on: store.selectedDate) }
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            month
            Rectangle().fill(.white.opacity(0.12)).frame(width: 1)
            VStack(alignment: .leading, spacing: 10) {
                Text(store.selectedDate, format: .dateTime.month(.abbreviated).day())
                    .notchFont(size: 16, weight: .medium)
                ActionButton(title: "Add tasks", symbol: "plus") { planning = true }
                    .help("Add tasks for the selected day")
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Tasks · \(daily.filter { !$0.isDone }.count) to do").notchFont(size: 12, weight: .semibold)
                        if daily.isEmpty {
                            Text("Add tasks for this day to make a checklist.").notchFont(size: 11).foregroundStyle(Ink.muted)
                        }
                        ForEach(daily) { item in
                            HStack(alignment: .top, spacing: 6) {
                                Button { tasks.toggleDone(item.id, sync: isPreview ? nil : { try store.syncTaskEvent($0) }) } label: {
                                    Image(systemName: item.isDone ? "checkmark.circle.fill" : "circle")
                                        .notchFont(size: 15).frame(width: 22, height: 24)
                                }.foregroundStyle(item.isDone ? Ink.accent : Ink.muted)
                                    .accessibilityLabel(item.isDone ? "Reopen daily task: \(item.title)" : "Complete daily task: \(item.title)")
                                Text(item.title).notchFont(size: 12).strikethrough(item.isDone)
                                    .foregroundStyle(item.isDone ? Ink.muted : .white)
                                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                                if item.needsSync { Image(systemName: "arrow.triangle.2.circlepath").notchFont(size: 10).help("Apple Calendar sync pending") }
                            }
                        }
                        if tasks.pending(on: store.selectedDate) > 0, !isPreview {
                            Button("Retry Calendar Sync") { tasks.synchronize(on: store.selectedDate, using: store.syncTaskEvent) }
                                .notchFont(size: 11).foregroundStyle(Ink.accent)
                        }
                        if let error = tasks.error { Text(error).notchFont(size: 10).foregroundStyle(.orange) }
                        Divider().overlay(.white.opacity(0.12))
                        events
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }
                Button("Open Calendar ↗") { NSWorkspace.shared.open(URL(string: "ical://")!) }
                    .notchFont(size: 11).foregroundStyle(Ink.muted)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .task { await store.activate() }
        .sheet(isPresented: $planning) { DayTaskSheet(calendar: store, tasks: tasks, isPreview: isPreview) { store.select($0) } }
        .onChange(of: planning) { _, active in onModal(active) }
        .onDisappear { onModal(false) }
    }
    private var month: some View {
        VStack(spacing: 8) {
            HStack(spacing: 2) {
                Text(store.month, format: .dateTime.month(.wide).year()).notchFont(size: 13, weight: .semibold)
                Spacer(minLength: 0)
                iconButton("chevron.left", "Previous month") { store.moveMonth(-1) }
                iconButton("chevron.right", "Next month") { store.moveMonth(1) }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 7), spacing: 2) {
                ForEach(0..<7, id: \.self) { index in
                    Text(cal.veryShortStandaloneWeekdaySymbols[(cal.firstWeekday - 1 + index) % 7])
                        .notchFont(size: 10, weight: .medium).foregroundStyle(Ink.muted).frame(height: 14)
                }
                ForEach(CalendarMonth.days(containing: store.month, calendar: cal), id: \.self) { day in
                    let selected = cal.isDate(day, inSameDayAs: store.selectedDate)
                    Button { store.select(day) } label: {
                        VStack(spacing: 1) {
                            Text("\(cal.component(.day, from: day))").notchFont(size: 11, weight: cal.isDateInToday(day) ? .bold : .regular)
                            Circle().fill(tasks.tasks(on: day).isEmpty ? .clear : (selected ? Color.black : Ink.accent)).frame(width: 3, height: 3)
                        }
                        .frame(maxWidth: .infinity).frame(height: 26)
                        .foregroundStyle(selected ? .black : (cal.isDate(day, equalTo: store.month, toGranularity: .month) ? .white : Ink.muted.opacity(0.55)))
                        .background(selected ? Ink.accent : .clear, in: RoundedRectangle(cornerRadius: 6))
                        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(cal.isDateInToday(day) && !selected ? Ink.accent : .clear))
                    }
                    .accessibilityLabel(day.formatted(.dateTime.weekday(.wide).month(.wide).day().year().locale(locale)))
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
            }
            Button("Back to today") { store.today() }.notchFont(size: 11).foregroundStyle(Ink.accent)
        }.frame(width: 174)
    }
    @ViewBuilder private var events: some View {
        Text("Apple Calendar").notchFont(size: 12, weight: .semibold)
        if store.hasAccess {
            if store.events.isEmpty { Text("No events for this day.").notchFont(size: 11).foregroundStyle(Ink.muted) }
            ForEach(Array(store.events.enumerated()), id: \.offset) { _, event in
                VStack(alignment: .leading, spacing: 3) {
                    (event.title.map { Text(verbatim: $0) } ?? Text("Untitled event")).notchFont(size: 12, weight: .medium)
                    (event.isAllDay ? Text("All day") : Text(event.startDate, format: .dateTime.hour().minute()))
                        .notchFont(size: 10).foregroundStyle(Ink.muted)
                }
            }
        } else {
            (store.message.map { Text(verbatim: $0) } ?? Text("Allow Calendar access to show events and save tasks.")).notchFont(size: 11).foregroundStyle(Ink.muted)
            Button(store.isDenied ? "Calendar Settings" : "Allow Calendar Access") {
                if store.isDenied { openPrivacy("Calendars") } else { store.connect() }
            }.notchFont(size: 11).foregroundStyle(Ink.accent).disabled(store.isRequestingAccess)
        }
    }
}

private struct ClipThumbnail: View {
    let clip: Clip
    let store: ClipboardStore
    @State private var thumbnail: NSImage?

    var body: some View {
        Group {
            if let thumbnail {
                Image(nsImage: thumbnail).resizable().scaledToFit()
            } else {
                Image(systemName: "photo").foregroundStyle(Ink.muted)
            }
        }
        .frame(width: 68, height: 42)
        .clipShape(RoundedRectangle(cornerRadius: 5))
        .accessibilityHidden(true)
        .task(id: clip.id) { thumbnail = store.thumbnail(for: clip) }
    }
}

private struct ClipboardPane: View {
    @ObservedObject var store: ClipboardStore
    @EnvironmentObject private var appearance: NotchAppearance
    var onModal: (Bool) -> Void
    @State private var confirmClear = false
    @State private var editing = false
    @State private var editingID: UUID?
    @State private var draftTitle = ""
    @State private var draftText = ""
    @State private var deleting: SavedSnippet?
    var body: some View {
        let clips = store.filtered(language: appearance.language)
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Clipboard history").notchFont(size: 15, weight: .medium)
                Spacer()
                Toggle("Capture", isOn: $store.isEnabled).toggleStyle(.switch).controlSize(.mini)
                    .notchFont(size: 11).help("Pause or resume clipboard and screenshot capture")
                Menu {
                    Button("Clear Recent History…", role: .destructive) { confirmClear = true }
                } label: { Image(systemName: "ellipsis").frame(width: 26, height: 26) }
                .menuStyle(.borderlessButton).fixedSize().help("Manage history")
            }
            HStack(spacing: 12) {
                Button("Recent") { store.showingSaved = false }
                    .foregroundStyle(store.showingSaved ? Ink.muted : Ink.accent)
                Button("Starred (\(store.saved.count))") { store.showingSaved = true }
                    .foregroundStyle(store.showingSaved ? Ink.accent : Ink.muted)
                Spacer()
                if store.showingSaved {
                    iconButton("plus", "Add a clip") {
                        editingID = nil; draftTitle = ""; draftText = ""; editing = true
                    }
                }
            }.notchFont(size: 12, weight: .semibold)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(Ink.muted)
                TextField("Search your clips", text: $store.query).textFieldStyle(.plain)
                if !store.query.isEmpty { iconButton("xmark.circle.fill", "Clear search") { store.query = "" } }
            }
            .notchFont(size: 12).padding(.horizontal, 12).frame(height: 28).background(Ink.surface, in: RoundedRectangle(cornerRadius: 9))
            if store.showingSaved {
                if store.filteredSaved.isEmpty {
                    VStack(spacing: 8) {
                        Text(store.query.isEmpty ? "Keep useful information close." : "No matching starred clips.").notchFont(size: 13, weight: .medium)
                        Text("Star a recent clip to keep it here.").notchFont(size: 11).foregroundStyle(Ink.muted)
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    ScrollView {
                        LazyVStack(spacing: 6) {
                            ForEach(store.filteredSaved) { snippet in
                                HStack(spacing: 4) {
                                    Button { store.copySaved(snippet) } label: {
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(snippet.title).notchFont(size: 12, weight: .semibold).lineLimit(1)
                                            (store.copiedID == snippet.id ? Text("Copied") : Text(verbatim: snippet.text)).notchFont(size: 11)
                                                .foregroundStyle(Ink.muted).lineLimit(2)
                                        }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                    }.help("Copy starred clip")
                                    iconButton("pencil", "Edit starred clip") {
                                        editingID = snippet.id; draftTitle = snippet.title; draftText = snippet.text; editing = true
                                    }
                                    iconButton("trash", "Delete starred clip") { deleting = snippet }
                                }.padding(8).background(Ink.surface, in: RoundedRectangle(cornerRadius: 10))
                            }
                        }
                    }
                }
            } else if clips.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "doc.on.clipboard").notchFont(size: 28).foregroundStyle(Ink.accent)
                    Text(store.query.isEmpty ? (store.isEnabled ? "Copy something. Find it here." : "Keep useful things close.") : "No matching clips.")
                        .notchFont(size: 14, weight: .medium)
                    Text(store.query.isEmpty ? (store.isEnabled ? "New clips appear here automatically." : "Turn on Capture to save new clips.") : "Try a different search.")
                        .notchFont(size: 12).foregroundStyle(Ink.muted)
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 6) {
                        ForEach(clips) { clip in
                            HStack(spacing: 8) {
                                Button { store.copy(clip) } label: {
                                    HStack(spacing: 10) {
                                        if clip.isImage {
                                            ClipThumbnail(clip: clip, store: store)
                                        }
                                        VStack(alignment: .leading, spacing: 4) {
                                            Text(store.displayTitle(for: clip, language: appearance.language)).notchFont(size: 12).lineLimit(2).multilineTextAlignment(.leading)
                                            Text(store.copiedID == clip.id ? "Copied to clipboard" :
                                                    (clip.isImage ? "Click to copy image" : "\(clip.text.count) characters · Click to copy"))
                                                .notchFont(size: 10).foregroundStyle(store.copiedID == clip.id ? Ink.accent : Ink.muted)
                                        }
                                    }.frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                                }.help(clip.isImage ? "Copy image" : "Copy this item")
                                if !clip.isImage {
                                    iconButton(store.isStarred(clip) ? "star.fill" : "star", store.isStarred(clip) ? "Unstar clip" : "Star clip permanently") {
                                        store.toggleStar(clip)
                                    }.foregroundStyle(store.isStarred(clip) ? Ink.accent : Ink.muted)
                                }
                                iconButton("xmark", "Delete item") { store.remove(clip) }.foregroundStyle(Ink.muted)
                            }.padding(8).background(Ink.surface, in: RoundedRectangle(cornerRadius: 10))
                        }
                    }
                }
            }
            HStack {
                Text(store.isPreview ? "Preview · Temporary clips" : (store.showingSaved ? "Starred clips stay after quitting" : "\(store.history.items.count)/\(store.history.limit) clips · Saved locally")).notchFont(size: 10)
                Spacer()
                Text(store.isEnabled ? "Capturing" : "Capture paused").notchFont(size: 10)
            }.foregroundStyle(Ink.muted)
        }
        .onChange(of: editing) { _, open in onModal(open) }
        .sheet(isPresented: $editing) {
            VStack(alignment: .leading, spacing: 12) {
                Text(editingID == nil ? "Add a clip" : "Edit clip").notchFont(size: 18, weight: .semibold)
                TextField("Title (optional)", text: $draftTitle).textFieldStyle(.roundedBorder)
                TextEditor(text: $draftText).notchFont(size: 13).frame(minHeight: 160)
                HStack {
                    Button("Cancel") { editing = false }.keyboardShortcut(.cancelAction)
                    Spacer()
                    ActionButton(title: "Save", symbol: "square.and.arrow.down") {
                        if store.save(title: draftTitle, text: draftText, id: editingID) { editing = false; store.showingSaved = true }
                    }.disabled(draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }.padding(20).frame(width: 340).preferredColorScheme(.dark).buttonStyle(.plain)
        }
        .alert("Clipboard storage", isPresented: Binding(get: { store.storageError != nil }, set: { if !$0 { store.storageError = nil } })) {
            Button("OK") { store.storageError = nil }
        } message: { Text(store.storageError ?? "") }
        .alert("Delete starred clip?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } })) {
            Button("Cancel", role: .cancel) { deleting = nil }
            Button("Delete", role: .destructive) { if let snippet = deleting { store.deleteSaved(snippet) }; deleting = nil }
        } message: { Text("This removes the starred clip from this Mac.") }
        .alert("Clear recent history?", isPresented: $confirmClear) {
            Button("Cancel", role: .cancel) {}
            Button("Clear all", role: .destructive) { store.clearAll() }
        } message: { Text("Saved recent clips will be removed from this Mac. Starred clips and your current system clipboard stay as they are.") }
    }
}

private struct MusicPane: View {
    @ObservedObject var store: MusicStore
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("NOW PLAYING").notchFont(size: 10, weight: .medium).tracking(1.5).foregroundStyle(Ink.muted)
                Spacer()
                Text("Automatic").notchFont(size: 10).foregroundStyle(Ink.muted)
            }
            if let track = store.track {
                HStack(spacing: 14) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 20).fill(Ink.surface)
                        Circle().stroke(Ink.accent.opacity(0.35), lineWidth: 1).padding(12)
                        Circle().stroke(Ink.accent.opacity(0.2), lineWidth: 1).padding(22)
                        Image(systemName: "music.note").notchFont(size: 34, weight: .light).foregroundStyle(Ink.accent)
                    }.frame(width: 76, height: 76)
                    VStack(alignment: .leading, spacing: 8) {
                        (track.title.isEmpty ? Text("Untitled media") : Text(verbatim: track.title)).notchFont(size: 18, weight: .medium).lineLimit(2)
                        Text(track.artist).notchFont(size: 13).foregroundStyle(Ink.muted).lineLimit(1)
                        Text(track.appName).notchFont(size: 10, weight: .medium).foregroundStyle(Ink.accent)
                    }
                    Spacer(minLength: 0)
                }
                VStack(spacing: 6) {
                    ProgressView(value: min(max(track.position, 0), max(track.duration, 1)), total: max(track.duration, 1)).tint(Ink.accent)
                    HStack {
                        Text(timestamp(track.position)); Spacer(); Text(timestamp(track.duration))
                    }.notchFont(size: 10, design: .monospaced).foregroundStyle(Ink.muted)
                }
                HStack(spacing: 30) {
                    Spacer()
                    iconButton("backward.end.fill", "Previous track") { store.send("previous track") }
                    Button { store.send("playpause") } label: {
                        Image(systemName: track.playing ? "pause.fill" : "play.fill").notchFont(size: 22)
                            .frame(width: 42, height: 42).foregroundStyle(.black).background(Ink.accent, in: Circle())
                    }.accessibilityLabel(track.playing ? "Pause" : "Play")
                    iconButton("forward.end.fill", "Next track") { store.send("next track") }
                    Spacer()
                }
                if let message = store.message { Text(LocalizedStringKey(message)).notchFont(size: 11).foregroundStyle(Ink.muted).lineLimit(2) }
            } else {
                VStack(spacing: 14) {
                    Image(systemName: "hifispeaker.fill").notchFont(size: 42, weight: .light).foregroundStyle(Ink.accent)
                    Text("Give your day a soundtrack.")
                        .notchFont(size: 18, weight: .medium)
                    (store.message.map { Text(LocalizedStringKey($0)) } ?? Text("Play a video, podcast, or track. Media connects automatically."))
                        .notchFont(size: 12).foregroundStyle(Ink.muted).multilineTextAlignment(.center)
                    HStack(spacing: 14) {
                        Button("Open Music ↗") { openPlayer("com.apple.Music") }
                        Button("Open Spotify ↗") { openPlayer("com.spotify.client") }
                    }.notchFont(size: 12).foregroundStyle(Ink.accent)
                    if store.message != nil {
                        Button("Try again") { Task { await store.refresh() } }.notchFont(size: 11).foregroundStyle(Ink.muted)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }
    private func timestamp(_ value: Double) -> String {
        let seconds = Int(max(0, value.isFinite ? value : 0))
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
    private func openPlayer(_ id: String) {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: .init())
    }
}

func openPrivacy(_ pane: String) {
    if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_\(pane)") {
        NSWorkspace.shared.open(url)
    }
}
