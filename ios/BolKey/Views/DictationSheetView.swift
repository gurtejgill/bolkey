import AVFoundation
import SwiftUI

/// Claude-inspired calm handoff dictation overlay launched via `bolkey://dictate`.
struct DictationSheetView: View {
    @EnvironmentObject private var modelManager: ModelManager
    @Environment(\.dismiss) private var dismiss
    @Binding var mode: DictationMode

    @State private var isRecording = false
    @State private var isTranscribing = false
    @State private var transcript = ""
    @State private var status = "Starting mic…"
    @State private var rmsLevel: Float = 0

    @StateObject private var recorder = AudioRecorder()

    var body: some View {
        VStack(spacing: 22) {
            Capsule()
                .fill(BolKeyTheme.border)
                .frame(width: 40, height: 5)
                .padding(.top, 12)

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
                        startListening()
                    }
                }

            Text(status)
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

                Text("Ready — swipe back to your app. Next taps on 🎤 will dictate directly on the keyboard without leaving your app.")
                    .font(.caption)
                    .foregroundColor(BolKeyTheme.accent)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }

            Spacer()

            Button("Done") {
                recorder.cancel()
                dismiss()
            }
            .font(.subheadline.weight(.medium))
            .foregroundColor(BolKeyTheme.textSecondary)
            .padding(.bottom, 18)
        }
        .background(BolKeyTheme.bgPrimary.ignoresSafeArea())
        .onAppear { startListening() }
        .onDisappear { recorder.cancel() }
    }

    private func startListening() {
        guard modelManager.resolveInstalledModel(for: mode) != nil else {
            status = "Download a \(mode.shortLabel) model in BolKey first."
            return
        }
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
            DispatchQueue.main.async {
                guard granted else {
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
            status = "Tap mic to speak"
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
                    status = "Done offline (\(res.inferenceMs) ms)"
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
