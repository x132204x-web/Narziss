import AVFoundation
import Combine
import Speech

@MainActor
final class DaySpeechRecorder: ObservableObject {
    @Published var transcript = ""
    @Published private(set) var isRecording = false
    @Published private(set) var isPreparing = false
    @Published private(set) var isFinishing = false
    @Published private(set) var error: String?
    private let authorize: () async -> Bool
    private var generation = UUID()
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var hasTap = false
    private var finishWaiter: CheckedContinuation<String, Never>?
    private var timeout: Task<Void, Never>?
    var isBusy: Bool { isPreparing || isFinishing }

    init(authorize: (() async -> Bool)? = nil) {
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
        guard allowed else { error = "Allow microphone and speech recognition access in System Settings → Privacy & Security to record. You can also type your plan."; return }
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language)), recognizer.isAvailable else {
            error = "Speech recognition isn't available for this language right now. Try again or type your plan."; return
        }
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true; request.addsPunctuation = true; request.taskHint = .dictation
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              let output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: format, to: output) else {
            error = "No usable microphone input was found. You can type your plan instead."; return
        }
        let prefix = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        self.engine = engine; self.request = request
        input.installTap(onBus: 0, bufferSize: 1_024, format: format) { buffer, _ in
            let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * output.sampleRate / buffer.format.sampleRate) + 32)
            guard let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return }
            var supplied = false; var conversionError: NSError?
            let status = converter.convert(to: converted, error: &conversionError) { _, inputStatus in
                guard !supplied else { inputStatus.pointee = .noDataNow; return nil }
                supplied = true; inputStatus.pointee = .haveData; return buffer
            }
            if conversionError == nil, status == .haveData || status == .inputRanDry, converted.frameLength > 0 { request.append(converted) }
        }
        hasTap = true
        recognition = recognizer.recognitionTask(with: request) { [weak self] result, failure in
            Task { @MainActor [weak self] in
                guard let self, self.generation == token else { return }
                if let result {
                    let latest = result.bestTranscription.formattedString.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !latest.isEmpty { self.transcript = prefix.isEmpty ? latest : prefix + "\n" + latest }
                    if result.isFinal { self.complete(); return }
                }
                if let failure {
                    if !self.isFinishing { self.error = "Recording stopped: \(failure.localizedDescription). Your transcript is still available." }
                    self.complete()
                }
            }
        }
        isRecording = true
        engine.prepare()
        do { try engine.start() }
        catch { self.error = "Could not start recording: \(error.localizedDescription)"; complete() }
    }
    func finish() async -> String {
        guard isRecording else { return transcript }
        isRecording = false; isFinishing = true; stopAudio()
        return await withCheckedContinuation { continuation in
            finishWaiter = continuation
            request?.endAudio()
            timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(2))
                guard !Task.isCancelled else { return }
                self?.complete()
            }
        }
    }
    func cancel() { complete() }
    private func stopAudio() {
        engine?.stop()
        if hasTap { engine?.inputNode.removeTap(onBus: 0); hasTap = false }
    }
    private func complete() {
        generation = UUID(); timeout?.cancel(); timeout = nil
        stopAudio(); request?.endAudio(); recognition?.cancel()
        request = nil; recognition = nil; engine = nil
        isRecording = false; isPreparing = false; isFinishing = false
        let waiter = finishWaiter; finishWaiter = nil; waiter?.resume(returning: transcript)
    }
}
