@preconcurrency import AVFoundation
import Foundation

/// Thread-safe audio buffer & resampler owned by BackgroundDictationSession
/// so the realtime audio tap callback never touches MainActor-isolated state.
private final class BackgroundAudioCaptureBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var isCapturing = false
    private var samples: [Float] = []
    private var heardSpeech = false
    private var didTriggerAutoStop = false
    private var captureStartTime: Date = .distantPast
    private var lastVoiceTime: Date = .distantPast
    private var autoSilenceStop = true

    private var converter: AVAudioConverter?
    private var converterInputFormat: AVAudioFormat?
    private let targetFormat = AVAudioFormat(
        commonFormat: .pcmFormatFloat32,
        sampleRate: 16_000,
        channels: 1,
        interleaved: false
    )!

    func beginCapture(autoSilenceStop: Bool) {
        let now = Date()
        lock.lock()
        samples.removeAll(keepingCapacity: true)
        heardSpeech = false
        didTriggerAutoStop = false
        captureStartTime = now
        lastVoiceTime = now
        self.autoSilenceStop = autoSilenceStop
        isCapturing = true
        lock.unlock()
    }

    func endCaptureAndCollect() -> [Float] {
        lock.lock()
        isCapturing = false
        let collected = samples
        samples.removeAll(keepingCapacity: false)
        lock.unlock()
        return collected
    }

    func reset() {
        lock.lock()
        isCapturing = false
        samples.removeAll(keepingCapacity: false)
        converter = nil
        converterInputFormat = nil
        lock.unlock()
    }

    /// Processes a hardware buffer on the realtime audio thread.
    /// Returns `true` once when auto-silence or max-duration triggers.
    func process(_ buffer: AVAudioPCMBuffer) -> Bool {
        lock.lock()
        let active = isCapturing
        lock.unlock()
        guard active, buffer.frameLength > 0 else { return false }

        guard let slice = convertToTarget(buffer), !slice.isEmpty else { return false }

        var sumSq: Float = 0
        for s in slice { sumSq += s * s }
        let rms = sqrt(sumSq / Float(slice.count))

        var shouldAutoStop = false
        let now = Date()

        lock.lock()
        if isCapturing {
            samples.append(contentsOf: slice)
            if rms >= 0.022 {
                heardSpeech = true
                lastVoiceTime = now
            }
            if !didTriggerAutoStop {
                let elapsed = now.timeIntervalSince(captureStartTime)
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
        }
        lock.unlock()
        return shouldAutoStop
    }

    private func convertToTarget(_ buffer: AVAudioPCMBuffer) -> [Float]? {
        if buffer.format.sampleRate == targetFormat.sampleRate,
           buffer.format.channelCount == 1,
           buffer.format.commonFormat == .pcmFormatFloat32,
           let channel = buffer.floatChannelData?[0] {
            return Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        }

        let srcFormat = buffer.format
        lock.lock()
        if converter == nil || converterInputFormat != srcFormat {
            converter = AVAudioConverter(from: srcFormat, to: targetFormat)
            converterInputFormat = srcFormat
        }
        let activeConverter = converter
        lock.unlock()

        guard let activeConverter else { return nil }

        let ratio = targetFormat.sampleRate / max(srcFormat.sampleRate, 1)
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * ratio) + 1024
        guard let out = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: capacity) else {
            return nil
        }

        var consumed = false
        var err: NSError?
        activeConverter.convert(to: out, error: &err) { _, status in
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

/// Spokenly / Wispr Flow-style background dictation session for iOS:
/// Starts a single AVAudioEngine ONCE while in the foreground (iOS blocks kAUStartIO from background).
/// - While idle: the input tap immediately returns without storing or processing any audio.
/// - When BolKeyKeyboard sends a Darwin `start.<mode>` signal: flips capturing on with 0ms latency.
/// - On `stop` or 3s trailing silence (5s if no speech): stops capturing, transcribes locally with sherpa-onnx,
///   publishes the transcript via LocalTranscriptServer & SharedStore, and notifies BolKeyKeyboard (`state.ready`).
/// - Auto-sleeps after 15 seconds of inactivity to stop the engine and turn off the iOS mic indicator.
@MainActor
final class BackgroundDictationSession: ObservableObject {
    static let shared = BackgroundDictationSession()

    @Published private(set) var isArmed = false
    @Published private(set) var isListening = false
    @Published private(set) var isTranscribing = false
    @Published private(set) var armError: String?

    private let audioQueue = DispatchQueue(label: "com.bolkey.bg.audio", qos: .userInitiated)
    private let captureBuffer = BackgroundAudioCaptureBuffer()

    private var isArming = false
    private var engine: AVAudioEngine?
    private var idleSleepTimer: Timer?
    private var currentMode: DictationMode = .pinglish
    private var observersInstalled = false

    private let idleTimeoutSeconds: TimeInterval = 15 // 15 seconds idle auto-sleep

    private init() {
        installDarwinObservers()
        installAudioSessionObservers()
    }

    private func installAudioSessionObservers() {
        NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: AVAudioSession.sharedInstance(),
            queue: .main
        ) { [weak self] notification in
            guard let info = notification.userInfo,
                  let typeValue = info[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: typeValue) else { return }
            if type == .began {
                // Another app (e.g. another voice keyboard, call, or Siri) took the mic.
                // Mark disarmed so keyboard pings won't falsely think the engine is still running.
                Task { @MainActor [weak self] in
                    self?.disarm()
                }
            }
        }

        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isArmed, self.engine?.isRunning != true else { return }
                self.disarm()
            }
        }
    }

    func arm() {
        guard AVAudioSession.sharedInstance().recordPermission == .granted else { return }
        if isArmed, engine?.isRunning == true {
            armError = nil
            resetIdleTimer()
            DarwinBridge.post(.pong)
            return
        }
        guard !isArming else { return }
        isArming = true
        armError = nil

        let buffer = captureBuffer
        audioQueue.async { [weak self] in
            do {
                let session = AVAudioSession.sharedInstance()
                do {
                    try session.setCategory(
                        .playAndRecord,
                        mode: .default,
                        options: [.mixWithOthers, .defaultToSpeaker, .allowBluetooth]
                    )
                } catch {
                    try session.setCategory(.record, mode: .default, options: [.mixWithOthers])
                }
                try session.setActive(true)

                let freshEngine = AVAudioEngine()
                let input = freshEngine.inputNode
                let hwFormat = input.outputFormat(forBus: 0)
                guard hwFormat.sampleRate > 0, hwFormat.channelCount > 0 else {
                    throw NSError(domain: "BolKey", code: 10, userInfo: [
                        NSLocalizedDescriptionKey: "No microphone input available."
                    ])
                }

                input.removeTap(onBus: 0)
                input.installTap(onBus: 0, bufferSize: 4096, format: nil) { pcm, _ in
                    if buffer.process(pcm) {
                        Task { @MainActor [weak self] in
                            self?.handleStopAndTranscribe()
                        }
                    }
                }

                freshEngine.prepare()
                try freshEngine.start()

                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isArming = false
                    self.armError = nil
                    self.stopEngineOnly()
                    self.engine = freshEngine
                    self.isArmed = true
                    LocalTranscriptServer.shared.start()
                    self.resetIdleTimer()
                    DarwinBridge.post(.pong)
                }
            } catch {
                let message = error.localizedDescription
                Task { @MainActor [weak self] in
                    self?.isArming = false
                    self?.isArmed = false
                    self?.armError = message
                }
            }
        }
    }

    func disarm() {
        idleSleepTimer?.invalidate()
        idleSleepTimer = nil
        captureBuffer.reset()
        isListening = false
        isArmed = false
        stopEngineOnly()
        LocalTranscriptServer.shared.stop()
        DarwinBridge.post(.stateIdle)

        audioQueue.async {
            try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        }
    }

    /// Temporarily releases the warm engine while the foreground app uses its own AudioRecorder.
    func pauseForForegroundRecorder() {
        captureBuffer.reset()
        isListening = false
        isArmed = false
        stopEngineOnly()
    }

    private func stopEngineOnly() {
        if let active = engine {
            active.inputNode.removeTap(onBus: 0)
            active.stop()
            active.reset()
            engine = nil
        }
    }

    private func resetIdleTimer() {
        idleSleepTimer?.invalidate()
        idleSleepTimer = Timer.scheduledTimer(withTimeInterval: idleTimeoutSeconds, repeats: false) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, !self.isListening, !self.isTranscribing else { return }
                self.disarm()
            }
        }
    }

    private func installDarwinObservers() {
        guard !observersInstalled else { return }
        observersInstalled = true

        DarwinBridge.observe(.ping) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.isArmed, self.engine?.isRunning == true else { return }
                self.resetIdleTimer()
                DarwinBridge.post(.pong)
            }
        }

        for signal in [
            DarwinBridge.Signal.startPinglish,
            .startPunjabi,
            .startHinglish,
            .startEnglish,
        ] {
            DarwinBridge.observe(signal) { [weak self] in
                guard let mode = signal.dictationMode else { return }
                Task { @MainActor [weak self] in
                    self?.handleStart(mode: mode)
                }
            }
        }

        DarwinBridge.observe(.stop) { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleStopAndTranscribe()
            }
        }

        DarwinBridge.observe(.cancel) { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleCancel()
            }
        }

        DarwinBridge.observe(.disarm) { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, !self.isListening, !self.isTranscribing else { return }
                self.disarm()
            }
        }
    }

    private func handleStart(mode: DictationMode) {
        guard !isListening, !isTranscribing else { return }
        guard isArmed, engine?.isRunning == true else {
            DarwinBridge.post(.stateIdle)
            return
        }
        resetIdleTimer()

        guard ModelManager.shared.resolveInstalledModel(for: mode) != nil else {
            DarwinBridge.post(.stateIdle)
            return
        }

        currentMode = mode
        SharedStore.activeMode = mode
        captureBuffer.beginCapture(autoSilenceStop: SharedStore.autoSilenceStop)
        isListening = true
        DarwinBridge.post(.stateListening)
    }

    private func handleStopAndTranscribe() {
        guard isListening else { return }
        isListening = false
        resetIdleTimer()

        let collected = captureBuffer.endCaptureAndCollect()
        guard let spec = ModelManager.shared.resolveInstalledModel(for: currentMode),
              collected.count >= 4_000 else {
            DarwinBridge.post(.stateIdle)
            return
        }

        isTranscribing = true
        DarwinBridge.post(.stateTranscribing)
        let dir = ModelManager.shared.modelDir(for: spec)
        let mode = currentMode

        Task { [weak self] in
            defer {
                Task { @MainActor [weak self] in
                    self?.isTranscribing = false
                }
            }
            do {
                let res = try await SherpaRecognizer.shared.transcribe(
                    spec: spec,
                    modelDir: dir,
                    mode: mode,
                    samples: collected,
                    enableVoiceCommands: SharedStore.voiceCommandsEnabled
                )
                await MainActor.run {
                    self?.resetIdleTimer()
                    if !res.text.isEmpty {
                        LocalTranscriptServer.shared.setPending(res.text)
                        SharedStore.publishDictation(res.text)
                        DarwinBridge.post(.stateReady)
                    } else {
                        DarwinBridge.post(.stateIdle)
                    }
                }
            } catch {
                await MainActor.run {
                    DarwinBridge.post(.stateIdle)
                }
            }
        }
    }

    private func handleCancel() {
        _ = captureBuffer.endCaptureAndCollect()
        isListening = false
        DarwinBridge.post(.stateIdle)
    }
}
