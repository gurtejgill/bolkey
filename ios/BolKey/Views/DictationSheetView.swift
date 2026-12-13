import AVFoundation
import SwiftUI

/// Clear handoff sheet launched via `bolkey://dictate?mode=...&arm=1`.
/// Immediately arms the background microphone session (~150ms) and shows an unmistakable
/// green "Mic Ready" banner so the user never swipes back before the mic is active.
struct DictationSheetView: View {
    @EnvironmentObject private var modelManager: ModelManager
    @ObservedObject private var bgSession = BackgroundDictationSession.shared
    @Environment(\.dismiss) private var dismiss
    @Binding var mode: DictationMode

    @State private var isRecording = false
    @State private var isTranscribing = false
    @State private var transcript = ""
    @State private var status = ""
    @State private var micDenied = false
    @State private var rmsLevel: Float = 0

    @StateObject private var recorder = AudioRecorder()

    var body: some View {
        VStack(spacing: 20) {
            Capsule()
                .fill(BolKeyTheme.border)
                .frame(width: 40, height: 5)
                .padding(.top, 12)

            // Top guidance banner when background mic is armed
            if bgSession.isArmed && !isRecording && !isTranscribing {
                HStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title2)
                        .foregroundColor(.green)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Mic Ready")
                            .font(.subheadline.weight(.semibold))
                            .foregroundColor(BolKeyTheme.textPrimary)
                        Text("Go back to your app to dictate.")
                            .font(.caption)
                            .foregroundColor(BolKeyTheme.textSecondary)
                    }
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(BolKeyTheme.bgSurface)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(Color.green.opacity(0.45), lineWidth: 1.2))
                .cornerRadius(14)
                .padding(.horizontal)
            } else if let err = bgSession.armError, !isRecording && !isTranscribing {
                HStack(spacing: 10) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundColor(BolKeyTheme.recording)
                    Text(err)
                        .font(.caption)
                        .foregroundColor(BolKeyTheme.textSecondary)
                    Spacer()
                    Button("Retry") {
                        armForKeyboard()
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundColor(BolKeyTheme.accent)
                }
                .padding(14)
                .background(BolKeyTheme.bgSurface)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(BolKeyTheme.border, lineWidth: 1))
                .cornerRadius(14)
                .padding(.horizontal)
            } else if !isRecording && !isTranscribing && !micDenied {
                HStack(spacing: 12) {
                    ProgressView()
                        .tint(BolKeyTheme.accent)
                    Text("Starting mic…")
                        .font(.subheadline.weight(.medium))
                        .foregroundColor(BolKeyTheme.textPrimary)
                    Spacer(minLength: 0)
                }
                .padding(14)
                .background(BolKeyTheme.bgSurface)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(BolKeyTheme.border, lineWidth: 1))
                .cornerRadius(14)
                .padding(.horizontal)
            }

            HStack(spacing: 4) {
                ForEach(DictationMode.allCases) { m in
                    let selected = mode == m
                    Button {
                        mode = m
                        SharedStore.activeMode = m
                    } label: {
                        Text(m.shortLabel)
                            .font(.caption.weight(selected ? .semibold : .regular))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(selected ? BolKeyTheme.bgSurface : Color.clear)
                            .foregroundColor(selected ? BolKeyTheme.accent : BolKeyTheme.textSecondary)
                            .overlay(
                                Capsule().stroke(selected ? BolKeyTheme.border : Color.clear, lineWidth: 1)
                            )
                            .clipShape(Capsule())
                    }
                }
            }
            .padding(4)
            .background(BolKeyTheme.bgSubtle)
            .overlay(Capsule().stroke(BolKeyTheme.border, lineWidth: 1))
            .clipShape(Capsule())

            Spacer()

            Circle()
                .fill(isRecording ? BolKeyTheme.recording : (isTranscribing ? BolKeyTheme.processing : BolKeyTheme.accent))
                .frame(width: 92 + CGFloat(min(rmsLevel * 110, 24)), height: 92 + CGFloat(min(rmsLevel * 110, 24)))
                .overlay(
                    Image(systemName: isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundColor(.white)
                )
                .animation(.easeOut(duration: 0.08), value: rmsLevel)
                .onTapGesture {
                    if isRecording {
                        stopAndTranscribe()
                    } else if !isTranscribing {
                        startInAppListening()
                    }
                }

            Text(status.isEmpty ? (bgSession.isArmed ? "Or tap mic to dictate right here" : "Preparing microphone…") : status)
                .font(BolKeyTheme.serif(16))
                .foregroundColor(BolKeyTheme.textSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal)

            if !transcript.isEmpty {
                Text(transcript)
                    .font(BolKeyTheme.serif(17))
                    .foregroundColor(BolKeyTheme.textPrimary)
                    .padding(16)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(BolKeyTheme.bgSurface)
                    .overlay(RoundedRectangle(cornerRadius: 16).stroke(BolKeyTheme.border, lineWidth: 1))
                    .cornerRadius(16)
                    .padding(.horizontal)
            }

            Spacer()

            Button("Close") {
                if isRecording { recorder.cancel() }
                dismiss()
            }
            .font(.subheadline.weight(.medium))
            .foregroundColor(BolKeyTheme.textSecondary)
            .padding(.bottom, 18)
        }
        .background(BolKeyTheme.bgPrimary.ignoresSafeArea())
        .onAppear { armForKeyboard() }
        .onDisappear {
            if isRecording {
                recorder.cancel()
                BackgroundDictationSession.shared.arm()
            }
        }
    }

    private func armForKeyboard() {
        guard modelManager.resolveInstalledModel(for: mode) != nil else {
            status = "Download a \(mode.shortLabel) model in BolKey first."
            return
        }
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
            DispatchQueue.main.async {
                guard granted else {
                    micDenied = true
                    status = "Allow microphone access in iPhone Settings."
                    return
                }
                micDenied = false
                BackgroundDictationSession.shared.arm()
            }
        }
    }

    private func startInAppListening() {
        guard modelManager.resolveInstalledModel(for: mode) != nil else {
            status = "Download a \(mode.shortLabel) model in BolKey first."
            return
        }
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
            DispatchQueue.main.async {
                guard granted else {
                    micDenied = true
                    status = "Allow microphone access in iPhone Settings."
                    return
                }
                do {
                    BackgroundDictationSession.shared.pauseForForegroundRecorder()
                    try recorder.start(
                        autoSilenceStop: SharedStore.autoSilenceStop,
                        keepSessionActiveOnStop: false,
                        onLevel: { self.rmsLevel = $0 },
                        onAutoSilence: {
                            if self.isRecording { self.stopAndTranscribe() }
                        }
                    )
                    isRecording = true
                    transcript = ""
                    status = "Listening in \(mode.shortLabel)… tap to finish"
                } catch {
                    status = error.localizedDescription
                }
            }
        }
    }

    private func stopAndTranscribe() {
        guard isRecording else { return }
        isRecording = false
        rmsLevel = 0
        let samples = recorder.stopAndCollect()
        BackgroundDictationSession.shared.arm()
        guard let spec = modelManager.resolveInstalledModel(for: mode), samples.count >= 4_000 else {
            status = ""
            return
        }
        isTranscribing = true
        status = "Transcribing offline…"
        let dir = modelManager.modelDir(for: spec)
        let currentMode = mode

        Task {
            do {
                let res = try await SherpaRecognizer.shared.transcribe(
                    spec: spec,
                    modelDir: dir,
                    mode: currentMode,
                    samples: samples,
                    enableVoiceCommands: SharedStore.voiceCommandsEnabled
                )
                if !res.text.isEmpty {
                    transcript = res.text
                    SharedStore.publishDictation(res.text)
                    status = "Done offline (\(res.inferenceMs) ms) — swipe back to insert"
                } else {
                    status = "No speech detected — tap mic to retry"
                }
            } catch {
                status = error.localizedDescription
            }
            isTranscribing = false
        }
    }
}
