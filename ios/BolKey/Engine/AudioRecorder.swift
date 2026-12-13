import AVFoundation
import Foundation

/// Native 16 kHz mono Float32 PCM recorder using AVAudioEngine (learned from Bolkit's ScribeAudioRecorder).
/// Resamples hardware mic input directly to 16 kHz Float32 for sherpa-onnx, emits live RMS levels,
/// and supports hands-free auto-stop after trailing silence.
final class AudioRecorder {
    private let engine = AVAudioEngine()
    private var converter: AVAudioConverter?
    private let targetFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 16_000,
        channels: 1,
        interleaved: false
    )!

    private let lock = NSLock()
    private var samples: [Float] = []
    private var isRecording = false
    private var heardSpeech = false
    private var startTime: Date = .distantPast
    private var lastVoiceTime: Date = .distantPast
    private var autoSilenceStop = true
    private var onLevel: ((Float) -> Void)?
    private var onAutoSilence: (() -> Void)?

    func start(
        autoSilenceStop: Bool,
        onLevel: @escaping (Float) -> Void,
        onAutoSilence: @escaping () -> Void
    ) throws {
        guard !isRecording else { return }

        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: [.allowBluetooth])
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let input = engine.inputNode
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0 else {
            throw NSError(domain: "BolKey", code: 10, userInfo: [
                NSLocalizedDescriptionKey: "No microphone input available."
            ])
        }

        converter = AVAudioConverter(from: inputFormat, to: targetFormat)
        self.autoSilenceStop = autoSilenceStop
        self.onLevel = onLevel
        self.onAutoSilence = onAutoSilence

        lock.lock()
        samples.removeAll(keepingCapacity: true)
        heardSpeech = false
        startTime = Date()
        lastVoiceTime = Date()
        lock.unlock()

        input.removeTap(onBus: 0)
        input.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] buffer, _ in
            self?.process(buffer: buffer)
        }

        engine.prepare()
        try engine.start()
        isRecording = true
    }

    func stopAndCollect() -> [Float] {
        teardown()
        lock.lock()
        let result = samples
        samples.removeAll(keepingCapacity: false)
        lock.unlock()
        return result
    }

    func cancel() {
        _ = stopAndCollect()
    }

    private func teardown() {
        if isRecording {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
            isRecording = false
        }
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    private func process(buffer: AVAudioPCMBuffer) {
        guard let converter else { return }
        let ratio = targetFormat.sampleRate / buffer.format.sampleRate
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
        guard let out = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else { return }

        var consumed = false
        var err: NSError?
        converter.convert(to: out, error: &err) { _, status in
            if consumed {
                status.pointee = .noDataNow
                return nil
            }
            consumed = true
            status.pointee = .haveData
            return buffer
        }
        if err != nil { return }

        let n = Int(out.frameLength)
        guard n > 0, let channel = out.floatChannelData?[0] else { return }

        let slice = Array(UnsafeBufferPointer(start: channel, count: n))
        var sumSq: Float = 0
        for s in slice { sumSq += s * s }
        let rms = sqrt(sumSq / Float(n))

        var shouldAutoStop = false
        let now = Date()

        lock.lock()
        samples.append(contentsOf: slice)
        if rms >= 0.018 {
            heardSpeech = true
            lastVoiceTime = now
        }
        if now.timeIntervalSince(startTime) >= 60.0 {
            shouldAutoStop = true
        } else if autoSilenceStop && heardSpeech && now.timeIntervalSince(lastVoiceTime) >= 1.5 {
            shouldAutoStop = true
        }
        lock.unlock()

        let levelCb = onLevel
        DispatchQueue.main.async { levelCb?(rms) }

        if shouldAutoStop {
            let stopCb = onAutoSilence
            DispatchQueue.main.async { stopCb?() }
        }
    }
}
