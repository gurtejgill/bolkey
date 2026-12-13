import Foundation

/// Native Swift wrapper over the sherpa-onnx C API (v1.12.34).
/// Runs AI4Bharat IndicConformer (Punjabi), NVIDIA NeMo Fast-Conformer (English),
/// Oriserve Whisper Hinglish (Swift/Apex), and OpenAI Whisper Multilingual locally on-device.
final class SherpaRecognizer {
    static let shared = SherpaRecognizer()

    struct Result {
        let text: String
        let rawText: String
        let inferenceMs: Int
    }

    private let queue = DispatchQueue(label: "com.bolkey.sherpa", qos: .userInitiated)
    private var recognizer: OpaquePointer?
    private var loadedKey: String?
    private var unloadWorkItem: DispatchWorkItem?

    private init() {
        // Allow ONNX models exported with newer opset headers (e.g. ai.onnx.ml opset 5)
        // to load cleanly in the bundled sherpa-onnx / ONNX Runtime binary.
        setenv("ALLOW_RELEASED_ONNX_OPSET_ONLY", "0", 1)
    }

    func transcribe(
        spec: ModelSpec,
        modelDir: URL,
        mode: DictationMode,
        samples: [Float],
        enableVoiceCommands: Bool
    ) async throws -> Result {
        if samples.count < 4_000 {
            return Result(text: "", rawText: "", inferenceMs: 0)
        }

        let effectiveWhisperLang: String = {
            guard spec.engine == .whisper else { return "" }
            return spec.whisperLanguage == "auto" ? mode.whisperLanguage : spec.whisperLanguage
        }()
        let key = "\(spec.id):\(effectiveWhisperLang)"

        return try await withCheckedThrowingContinuation { continuation in
            queue.async { [weak self] in
                guard let self else { return }
                self.unloadWorkItem?.cancel()
                let started = Date()

                if self.loadedKey != key || self.recognizer == nil {
                    self.releaseLocked()
                    guard let rec = self.createRecognizer(
                        spec: spec,
                        modelDir: modelDir,
                        whisperLang: effectiveWhisperLang
                    ) else {
                        continuation.resume(throwing: NSError(domain: "BolKey", code: 20, userInfo: [
                            NSLocalizedDescriptionKey: "Failed to load local model \(spec.name)."
                        ]))
                        return
                    }
                    self.recognizer = rec
                    self.loadedKey = key
                }

                guard let rec = self.recognizer,
                      let stream = SherpaOnnxCreateOfflineStream(rec) else {
                    continuation.resume(throwing: NSError(domain: "BolKey", code: 21, userInfo: [
                        NSLocalizedDescriptionKey: "Failed to initialize sherpa-onnx stream."
                    ]))
                    return
                }
                defer { SherpaOnnxDestroyOfflineStream(stream) }

                samples.withUnsafeBufferPointer { buf in
                    SherpaOnnxAcceptWaveformOffline(stream, 16_000, buf.baseAddress, Int32(buf.count))
                }
                SherpaOnnxDecodeOfflineStream(rec, stream)

                var raw = ""
                if let jsonPtr = SherpaOnnxGetOfflineStreamResultAsJson(stream) {
                    let jsonStr = String(cString: jsonPtr)
                    SherpaOnnxDestroyOfflineStreamResultJson(jsonPtr)
                    if let data = jsonStr.data(using: .utf8),
                       let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                       let t = obj["text"] as? String {
                        raw = t.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }

                let cleaned = TranscriptCleaner.process(
                    rawText: raw,
                    mode: mode,
                    enableVoiceCommands: enableVoiceCommands
                )

                // Schedule idle unload after 5 minutes to keep memory footprint low.
                let work = DispatchWorkItem { [weak self] in self?.releaseLocked() }
                self.unloadWorkItem = work
                self.queue.asyncAfter(deadline: .now() + 300, execute: work)

                let elapsedMs = Int(Date().timeIntervalSince(started) * 1000)
                continuation.resume(returning: Result(text: cleaned, rawText: raw, inferenceMs: elapsedMs))
            }
        }
    }

    func unloadIfLoaded(modelId: String) {
        queue.async { [weak self] in
            guard let self else { return }
            if self.loadedKey?.hasPrefix("\(modelId):") == true {
                self.releaseLocked()
            }
        }
    }

    private func releaseLocked() {
        unloadWorkItem?.cancel()
        unloadWorkItem = nil
        if let rec = recognizer {
            SherpaOnnxDestroyOfflineRecognizer(rec)
            recognizer = nil
        }
        loadedKey = nil
    }

    private func createRecognizer(
        spec: ModelSpec,
        modelDir: URL,
        whisperLang: String
    ) -> OpaquePointer? {
        setenv("ALLOW_RELEASED_ONNX_OPSET_ONLY", "0", 1)
        let tokensPath = modelDir.appendingPathComponent("tokens.txt").path
        let threads = Int32(min(max(ProcessInfo.processInfo.processorCount / 2, 2), 4))

        return withCString(tokensPath) { tokensC in
            withCString("cpu") { providerC in
                withCString("greedy_search") { decodingC in
                    var config = SherpaOnnxOfflineRecognizerConfig()
                    config.feat_config.sample_rate = 16_000
                    config.feat_config.feature_dim = 80
                    config.model_config.tokens = tokensC
                    config.model_config.num_threads = threads
                    #if DEBUG
                    config.model_config.debug = 1
                    #else
                    config.model_config.debug = 0
                    #endif
                    config.model_config.provider = providerC
                    config.decoding_method = decodingC

                    switch spec.engine {
                    case .nemoCTC:
                        let onnxPath = modelDir.appendingPathComponent("model.int8.onnx").path
                        return withCString(onnxPath) { modelC in
                            config.model_config.nemo_ctc.model = modelC
                            return SherpaOnnxCreateOfflineRecognizer(&config)
                        }
                    case .whisper:
                        let encPath = modelDir.appendingPathComponent("encoder.int8.onnx").path
                        let decPath = modelDir.appendingPathComponent("decoder.int8.onnx").path
                        return withCString(encPath) { encC in
                            withCString(decPath) { decC in
                                withCString(whisperLang) { langC in
                                    withCString("transcribe") { taskC in
                                        config.model_config.whisper.encoder = encC
                                        config.model_config.whisper.decoder = decC
                                        config.model_config.whisper.language = langC
                                        config.model_config.whisper.task = taskC
                                        return SherpaOnnxCreateOfflineRecognizer(&config)
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private func withCString<T>(_ str: String, _ body: (UnsafePointer<CChar>) -> T) -> T {
        str.withCString(body)
    }
}
