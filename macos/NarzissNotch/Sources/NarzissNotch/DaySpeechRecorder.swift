import AVFoundation
import Combine
import Speech
import NotchCore

@MainActor
final class DaySpeechRecorder: ObservableObject {
    @Published var transcript = ""
    @Published private(set) var isRecording = false
    @Published private(set) var isPreparing = false
    @Published private(set) var isFinishing = false
    @Published private(set) var error: String?
    private let authorize: () async -> Bool
    private let makeCapture: () -> DaySpeechCapture
    private var capture: DaySpeechCapture?
    private var generation = UUID()
    private var utterance = UUID()
    private var finishWaiter: CheckedContinuation<String, Never>?
    private var timeout: Task<Void, Never>?
    var isBusy: Bool { isPreparing || isFinishing }

    init(authorize: (() async -> Bool)? = nil, makeCapture: (() -> DaySpeechCapture)? = nil) {
        self.makeCapture = makeCapture ?? { SystemDaySpeechCapture() }
        self.authorize = authorize ?? {
            guard await AVAudioApplication.requestRecordPermission() else { return false }
            return await withCheckedContinuation { continuation in
                SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
            }
        }
    }
    func start(language: String) async {
        guard !isRecording, !isBusy else { return }
        cancel(); error = nil; isPreparing = true
        let token = generation
        let allowed = await authorize()
        guard token == generation, !Task.isCancelled else { return }
        isPreparing = false
        guard allowed else { error = "Allow microphone and speech recognition in System Settings → Privacy & Security, or type your plan."; return }
        let capture = makeCapture(); self.capture = capture
        isRecording = true
        do { try capture.start(language: language, receive: receiver()) }
        catch { self.error = error.localizedDescription; complete() }
    }
    private func receiver() -> (DaySpeechUpdate) -> Void {
        let token = generation
        utterance = UUID(); let segment = utterance
        let prefix = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        var accumulated = DictationTranscript()
        return { [weak self] update in
            guard let self, self.generation == token, self.utterance == segment else { return }
            if let text = update.text?.trimmingCharacters(in: .whitespacesAndNewlines), !text.isEmpty {
                accumulated.receive(text, audioStart: update.audioStart, audioEnd: update.audioEnd)
                self.transcript = prefix.isEmpty ? accumulated.text : prefix + "\n" + accumulated.text
            }
            // A system utterance is smaller than the user's recording session.
            // Keep the microphone alive and collect the next sentence until Stop.
            let failure = update.error as NSError?
            let silence = failure?.domain == "kAFAssistantErrorDomain" && failure?.code == 1110
            if update.isFinal || silence {
                if self.isRecording {
                    do { try self.capture?.nextUtterance(receive: self.receiver()) }
                    catch { self.error = error.localizedDescription; self.complete() }
                } else { self.complete() }
                return
            }
            if let failure = update.error {
                if !self.isFinishing { self.error = "Recording stopped: \(failure.localizedDescription). Your transcript is still available." }
                self.complete()
            }
        }
    }
    func finish() async -> String {
        guard isRecording else { return transcript }
        isRecording = false; isFinishing = true
        return await withCheckedContinuation { continuation in
            finishWaiter = continuation
            timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                self?.complete()
            }
            capture?.finish()
        }
    }
    func cancel() { complete() }
    private func complete() {
        generation = UUID(); utterance = UUID(); timeout?.cancel(); timeout = nil
        capture?.cancel(); capture = nil
        isRecording = false; isPreparing = false; isFinishing = false
        let waiter = finishWaiter; finishWaiter = nil; waiter?.resume(returning: transcript)
    }
}
