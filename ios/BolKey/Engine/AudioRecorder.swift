import AVFoundation
import Foundation

/// Native 16 kHz mono Float32 PCM recorder using AVAudioEngine.
/// Resamples hardware mic input directly to 16 kHz Float32 for sherpa-onnx, emits live RMS levels,
/// and supports hands-free auto-stop after trailing silence.
final class AudioRecorder: ObservableObject {
    private var engine: AVAudioEngine?
    private var converter: AVAudioConverter?
    private var converterInputFormat: AVAudioFormat?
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
    private var didTriggerAutoStop = false
    private var startTime: Date = .distantPast
    private var lastVoiceTime: Date = .distantPast
    private var autoSilenceStop = true
    private var keepSessionActiveOnStop = false
    private var onLevel: ((Float) -> Void)?
    private var onAutoSilence: (() -> Void)?

    deinit {
        teardown()
    }

    func start(
        autoSilenceStop: Bool,
        keepSessionActiveOnStop: Bool = false,
        onLevel: @escaping (Float) -> Void,
        onAutoSilence: @escaping () -> Void
    ) throws {
        guard !isRecording else { return }

        let session = AVAudioSession.sharedInstance()
        do {
            var opts: AVAudioSession.CategoryOptions = [.defaultToSpeaker, .allowBluetooth]
            if keepSessionActiveOnStop {
                opts.insert(.mixWithOthers)
            }
            try session.setCategory(
                .playAndRecord,
                mode: .default,
                options: opts
            )
        } catch {
            // Fallback for routes or iOS versions that reject Bluetooth/speaker options.
            try session.setCategory(.record, mode: .default, options: [])
        }
        try session.setActive(true, options: .notifyOthersOnDeactivation)

        let freshEngine = AVAudioEngine()
        let input = freshEngine.inputNode
        let hwFormat = input.outputFormat(forBus: 0)
        guard hwFormat.sampleRate > 0, hwFormat.channelCount > 0 else {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw NSError(domain: "BolKey", code: 10, userInfo: [
                NSLocalizedDescriptionKey: "No microphone input available."
            ])
        }

        self.autoSilenceStop = autoSilenceStop
        self.keepSessionActiveOnStop = keepSessionActiveOnStop
        self.onLevel = onLevel
        self.onAutoSilence = onAutoSilence

        lock.lock()
        samples.removeAll(keepingCapacity: true)
        converter = nil
        converterInputFormat = nil
        heardSpeech = false
        didTriggerAutoStop = false
        startTime = Date()
        lastVoiceTime = Date()
        lock.unlock()

        input.removeTap(onBus: 0)
        // Passing format: nil uses the live hardware format and avoids tap-format mismatch exceptions.
        input.installTap(onBus: 0, bufferSize: 4096, format: nil) { [weak self] buffer, _ in
            self?.process(buffer: buffer)
        }

        freshEngine.prepare()
        do {
            try freshEngine.start()
        } catch {
            input.removeTap(onBus: 0)
            freshEngine.stop()
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw error
        }

        engine = freshEngine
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
        if let activeEngine = engine {
            activeEngine.inputNode.removeTap(onBus: 0)
            activeEngine.stop()
            activeEngine.reset()
            engine = nil
        }
        isRecording = false
        lock.lock()
        converter = nil
        converterInputFormat = nil
        lock.unlock()
        if !keepSessionActiveOnStop {
            DispatchQueue.global(qos: .userInitiated).async {
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
            }
        }
    }

    private func process(buffer: AVAudioPCMBuffer) {
        guard buffer.frameLength > 0 else { return }

        let slice: [Float]
        if buffer.format.sampleRate == targetFormat.sampleRate,
           buffer.format.channelCount == 1,
           buffer.format.commonFormat == .pcmFormatFloat32,
           let channel = buffer.floatChannelData?[0] {
            slice = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        } else {
            guard let converted = convertToTarget(buffer) else { return }
            slice = converted
        }

        guard !slice.isEmpty else { return }

        var sumSq: Float = 0
        for s in slice { sumSq += s * s }
        let rms = sqrt(sumSq / Float(slice.count))

        var shouldAutoStop = false
        let now = Date()

        lock.lock()
        samples.append(contentsOf: slice)
        if rms >= 0.022 {
            heardSpeech = true
            lastVoiceTime = now
        }
        if !didTriggerAutoStop {
            let elapsed = now.timeIntervalSince(startTime)
            if elapsed >= 60.0 {
                didTriggerAutoStop = true
                shouldAutoStop = true
            } else if autoSilenceStop && heardSpeech && now.timeIntervalSince(lastVoiceTime) >= 3.0 {
                didTriggerAutoStop = true
                shouldAutoStop = true
            } else if autoSilenceStop && !heardSpeech && elapsed >= 5.0 {
                didTriggerAutoStop = true
                shouldAutoStop = true
            }
        }
        lock.unlock()

        let levelCb = onLevel
        DispatchQueue.main.async { levelCb?(rms) }

        if shouldAutoStop {
            let stopCb = onAutoSilence
            DispatchQueue.main.async { stopCb?() }
        }
    }

    private func convertToTarget(_ buffer: AVAudioPCMBuffer) -> [Float]? {
        let srcFormat = buffer.format
        if converter == nil || converterInputFormat != srcFormat {
            converter = AVAudioConverter(from: srcFormat, to: targetFormat)
            converterInputFormat = srcFormat
        }
        guard let converter else { return nil }

        let ratio = targetFormat.sampleRate / max(srcFormat.sampleRate, 1)
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
        guard let out = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else {
            return nil
        }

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
        if err != nil { return nil }

        let n = Int(out.frameLength)
        guard n > 0, let channel = out.floatChannelData?[0] else { return nil }
        return Array(UnsafeBufferPointer(start: channel, count: n))
    }
}
