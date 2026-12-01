import AVFoundation
import Speech

struct DaySpeechUpdate {
    var text: String?
    var isFinal = false
    var error: Error?
    var audioStart: TimeInterval?
    var audioEnd: TimeInterval?
}

/// One microphone capture can feed several system recognition requests.
@MainActor
protocol DaySpeechCapture: AnyObject {
    func start(language: String, receive: @escaping (DaySpeechUpdate) -> Void) throws
    func nextUtterance(receive: @escaping (DaySpeechUpdate) -> Void) throws
    func finish()
    func cancel()
}

@MainActor
final class SystemDaySpeechCapture: DaySpeechCapture {
    private var recognizer: SFSpeechRecognizer?
    private var engine: AVAudioEngine?
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognition: SFSpeechRecognitionTask?
    private var hasTap = false
    private let audio = SpeechAudioSink()

    func start(language: String, receive: @escaping (DaySpeechUpdate) -> Void) throws {
        guard let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language)), recognizer.isAvailable else {
            throw captureError("Speech recognition is unavailable for this language. Try again or type your plan.")
        }
        self.recognizer = recognizer
        let engine = AVAudioEngine()
        self.engine = engine
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0, format.channelCount > 0,
              let output = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: format, to: output) else {
            throw captureError("No usable microphone was found. You can type your plan instead.")
        }
        let audio = self.audio
        input.installTap(onBus: 0, bufferSize: 1_024, format: format) { buffer, _ in
            let capacity = AVAudioFrameCount(ceil(Double(buffer.frameLength) * output.sampleRate / buffer.format.sampleRate) + 32)
            guard let converted = AVAudioPCMBuffer(pcmFormat: output, frameCapacity: capacity) else { return }
            var supplied = false; var conversionError: NSError?
            let status = converter.convert(to: converted, error: &conversionError) { _, inputStatus in
                guard !supplied else { inputStatus.pointee = .noDataNow; return nil }
                supplied = true; inputStatus.pointee = .haveData; return buffer
            }
            if conversionError == nil, status == .haveData || status == .inputRanDry, converted.frameLength > 0 { audio.append(converted) }
        }
        hasTap = true
        try nextUtterance(receive: receive)
        engine.prepare()
        try engine.start()
    }
    func nextUtterance(receive: @escaping (DaySpeechUpdate) -> Void) throws {
        guard let recognizer, recognizer.isAvailable else { throw captureError("Speech recognition is unavailable. Your transcript is still here.") }
        audio.replace(with: nil)
        request?.endAudio(); recognition?.cancel()
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true; request.addsPunctuation = true; request.taskHint = .dictation
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        self.request = request
        recognition = recognizer.recognitionTask(with: request) { result, failure in
            let segments = result?.bestTranscription.segments.filter { $0.duration > 0 } ?? []
            let update = DaySpeechUpdate(text: result?.bestTranscription.formattedString,
                                        isFinal: result?.isFinal == true, error: failure,
                                        audioStart: segments.first?.timestamp,
                                        audioEnd: segments.last.map { $0.timestamp + $0.duration })
            Task { @MainActor in receive(update) }
        }
        audio.replace(with: request)
    }
    func finish() { stopAudio(); request?.endAudio() }
    func cancel() {
        stopAudio(); request?.endAudio(); recognition?.cancel()
        request = nil; recognition = nil; engine = nil; recognizer = nil
    }
    private func stopAudio() {
        audio.stop(); engine?.stop()
        if hasTap { engine?.inputNode.removeTap(onBus: 0); hasTap = false }
    }
    private func captureError(_ message: String) -> NSError {
        NSError(domain: "NarzissSpeech", code: 1, userInfo: [NSLocalizedDescriptionKey: message])
    }
}

/// The audio callback runs off the main actor. Buffer a short handoff instead of
/// dropping the start of the next sentence while a recognition request rotates.
private final class SpeechAudioSink: @unchecked Sendable {
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var pending: [AVAudioPCMBuffer] = []
    private var accepting = true
    func append(_ buffer: AVAudioPCMBuffer) {
        lock.lock(); defer { lock.unlock() }
        guard accepting else { return }
        if let request { request.append(buffer) }
        else {
            pending.append(buffer)
            if pending.count > 32 { pending.removeFirst() }
        }
    }
    func replace(with request: SFSpeechAudioBufferRecognitionRequest?) {
        lock.lock(); defer { lock.unlock() }
        self.request = request
        if let request {
            for buffer in pending { request.append(buffer) }
            pending.removeAll()
        }
    }
    func stop() {
        lock.lock(); defer { lock.unlock() }
        accepting = false; request = nil; pending.removeAll()
    }
}
