import AVFoundation
import SwiftUI

/// Claude-inspired warm editorial BolKey iOS app:
/// - Adaptive Warm Parchment Light (#FAF9F5) & Warm Charcoal Dark (#191917)
/// - New York editorial serif display & prose paired with SF Pro controls
/// - Terracotta clay accent (#C15F3C / #D97757) and 1pt warm hairline borders
struct ContentView: View {
    @EnvironmentObject private var modelManager: ModelManager
    @ObservedObject private var bgSession = BackgroundDictationSession.shared
    @Binding var activeMode: DictationMode
    @Binding var showKeyboardHandoff: Bool

    @State private var selectedTab = 0
    @State private var showMoreModels = false
    @State private var text = ""
    @State private var isRecording = false
    @State private var isTranscribing = false
    @State private var rmsLevel: Float = 0
    @State private var statusText = ""
    @FocusState private var isEditorFocused: Bool

    @State private var keyboardLayout = SharedStore.keyboardLayout
    @State private var voiceCommands = SharedStore.voiceCommandsEnabled
    @State private var autoSilence = SharedStore.autoSilenceStop
    @State private var hapticsEnabled = SharedStore.hapticsEnabled

    @StateObject private var recorder = AudioRecorder()

    var body: some View {
        TabView(selection: $selectedTab) {
            dictateTab
                .tabItem {
                    Label("Dictate", systemImage: "mic.fill")
                }
                .tag(0)

            modelsTab
                .tabItem {
                    Label("Models", systemImage: "arrow.down.circle")
                }
                .tag(1)

            settingsTab
                .tabItem {
                    Label("Settings", systemImage: "slider.horizontal.3")
                }
                .tag(2)
        }
        .tint(BolKeyTheme.accent)
        .sheet(isPresented: $showKeyboardHandoff) {
            DictationSheetView(mode: $activeMode)
                .environmentObject(modelManager)
        }
        .onAppear {
            modelManager.refreshInstalled()
            updateIdleStatus()
        }
    }

    // MARK: Tab 1 — Dictate

    private var dictateTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text("BolKey")
                            .font(BolKeyTheme.serif(30, weight: .regular))
                            .foregroundColor(BolKeyTheme.textPrimary)
                        Spacer()
                        if bgSession.isArmed {
                            Button {
                                bgSession.disarm()
                            } label: {
                                HStack(spacing: 4) {
                                    Circle().fill(Color.green).frame(width: 6, height: 6)
                                    Text("Mic On · Turn Off")
                                        .font(.caption.weight(.medium))
                                }
                                .foregroundColor(BolKeyTheme.accent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(BolKeyTheme.accentSoft)
                                .clipShape(Capsule())
                            }
                        } else {
                            Text("Offline · Private")
                                .font(.caption.weight(.medium))
                                .foregroundColor(BolKeyTheme.accent)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(BolKeyTheme.accentSoft)
                                .clipShape(Capsule())
                        }
                    }
                    Text("Speak naturally in Pinglish, Punjabi, Hinglish, or English.")
                        .font(.subheadline)
                        .foregroundColor(BolKeyTheme.textSecondary)
                }

                if modelManager.installedIds.isEmpty {
                    Button {
                        selectedTab = 1
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "arrow.down.circle.fill")
                                .foregroundColor(BolKeyTheme.accent)
                            Text("Download a local voice model to start offline dictation")
                                .font(.caption.weight(.medium))
                                .foregroundColor(BolKeyTheme.textPrimary)
                                .multilineTextAlignment(.leading)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundColor(BolKeyTheme.textMuted)
                        }
                        .padding(14)
                        .background(BolKeyTheme.bgSurface)
                        .overlay(
                            RoundedRectangle(cornerRadius: 14)
                                .stroke(BolKeyTheme.border, lineWidth: 1)
                        )
                        .cornerRadius(14)
                    }
                }

                // Warm segmented mode selector
                HStack(spacing: 4) {
                    ForEach(DictationMode.allCases) { mode in
                        let selected = activeMode == mode
                        Button {
                            activeMode = mode
                            SharedStore.activeMode = mode
                            updateIdleStatus()
                        } label: {
                            Text(mode.shortLabel)
                                .font(.caption.weight(selected ? .semibold : .regular))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 8)
                                .background(selected ? BolKeyTheme.bgSurface : Color.clear)
                                .foregroundColor(selected ? BolKeyTheme.textPrimary : BolKeyTheme.textSecondary)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 10)
                                        .stroke(selected ? BolKeyTheme.border : Color.clear, lineWidth: 1)
                                )
                                .cornerRadius(10)
                        }
                    }
                }
                .padding(4)
                .background(BolKeyTheme.bgSubtle)
                .overlay(
                    RoundedRectangle(cornerRadius: 14)
                        .stroke(BolKeyTheme.border, lineWidth: 1)
                )
                .cornerRadius(14)

                // Calm Terracotta Mic Stage
                VStack(spacing: 16) {
                    waveformBars

                    Button {
                        toggleRecording()
                    } label: {
                        Circle()
                            .fill(isRecording ? BolKeyTheme.recording : (isTranscribing ? BolKeyTheme.processing : BolKeyTheme.accent))
                            .frame(width: 90, height: 90)
                            .overlay(
                                Image(systemName: isRecording ? "stop.fill" : "mic.fill")
                                    .font(.system(size: 34, weight: .semibold))
                                    .foregroundColor(.white)
                            )
                    }
                    .disabled(isTranscribing)

                    Text(statusText)
                        .font(.caption)
                        .foregroundColor(
                            isRecording ? BolKeyTheme.recording :
                                (isTranscribing ? BolKeyTheme.processing : BolKeyTheme.textSecondary)
                        )
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 26)
                .padding(.horizontal, 16)
                .background(BolKeyTheme.bgSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 18)
                        .stroke(BolKeyTheme.border, lineWidth: 1)
                )
                .cornerRadius(18)

                // Claude-style rounded composer card with editorial serif prose
                VStack(alignment: .leading, spacing: 10) {
                    ZStack(alignment: .topLeading) {
                        if text.isEmpty {
                            Text("Your words appear here — or tap to try the BolKey keyboard…")
                                .font(BolKeyTheme.serif(16))
                                .foregroundColor(BolKeyTheme.textMuted)
                                .padding(.top, 8)
                                .padding(.leading, 5)
                        }
                        TextEditor(text: $text)
                            .font(BolKeyTheme.serif(16.5))
                            .foregroundColor(BolKeyTheme.textPrimary)
                            .frame(minHeight: 92)
                            .scrollContentBackground(.hidden)
                            .focused($isEditorFocused)
                    }

                    Divider().overlay(BolKeyTheme.border)

                    HStack {
                        Text(activeMode.displayName)
                            .font(.caption)
                            .foregroundColor(BolKeyTheme.textMuted)
                        Spacer()
                        if isEditorFocused {
                            Button {
                                isEditorFocused = false
                            } label: {
                                Image(systemName: "keyboard.chevron.compact.down")
                                    .font(.caption.weight(.medium))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(BolKeyTheme.bgSubtle)
                                    .foregroundColor(BolKeyTheme.accent)
                                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(BolKeyTheme.border, lineWidth: 1))
                                    .cornerRadius(8)
                            }
                        }

                        Button("Copy") {
                            UIPasteboard.general.string = text
                        }
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(BolKeyTheme.bgSubtle)
                        .foregroundColor(BolKeyTheme.textPrimary)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(BolKeyTheme.border, lineWidth: 1))
                        .cornerRadius(8)

                        Button("Clear") {
                            text = ""
                        }
                        .font(.caption.weight(.medium))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(BolKeyTheme.bgSubtle)
                        .foregroundColor(BolKeyTheme.textSecondary)
                        .overlay(RoundedRectangle(cornerRadius: 8).stroke(BolKeyTheme.border, lineWidth: 1))
                        .cornerRadius(8)
                    }
                }
                .padding(16)
                .background(BolKeyTheme.bgSurface)
                .overlay(
                    RoundedRectangle(cornerRadius: 20)
                        .stroke(BolKeyTheme.border, lineWidth: 1)
                )
                .cornerRadius(20)
            }
            .padding(20)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(BolKeyTheme.bgPrimary.ignoresSafeArea())
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    isEditorFocused = false
                }
                .foregroundColor(BolKeyTheme.accent)
            }
        }
    }

    private var waveformBars: some View {
        let multipliers: [CGFloat] = [0.55, 0.9, 1.2, 0.85, 0.5]
        let base = CGFloat(min(rmsLevel * 150, 20))
        return HStack(spacing: 6) {
            ForEach(0..<5, id: \.self) { idx in
                Capsule()
                    .fill(isRecording ? BolKeyTheme.recording : BolKeyTheme.accent)
                    .opacity(isRecording ? 0.95 : 0.28)
                    .frame(width: 5, height: 8 + (isRecording ? base * multipliers[idx] : 0))
                    .animation(.easeOut(duration: 0.08), value: rmsLevel)
            }
        }
        .frame(height: 28)
    }

    // MARK: Tab 2 — Models

    private var modelsTab: some View {
        let recommended = ModelCatalog.all.filter { $0.badge == "Recommended" }
        let extra = ModelCatalog.all.filter { $0.badge != "Recommended" }

        return ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Local Models")
                        .font(BolKeyTheme.serif(28, weight: .regular))
                        .foregroundColor(BolKeyTheme.textPrimary)
                    Spacer()
                    Text("\(modelManager.totalInstalledMB()) MB used")
                        .font(.caption)
                        .foregroundColor(BolKeyTheme.textMuted)
                }

                Text("Download once, dictate completely offline. Zero servers or accounts.")
                    .font(.subheadline)
                    .foregroundColor(BolKeyTheme.textSecondary)
                    .padding(.bottom, 6)

                if let err = modelManager.lastError {
                    Text(err)
                        .font(.caption)
                        .foregroundColor(BolKeyTheme.recording)
                }

                Text("RECOMMENDED")
                    .font(.caption2.weight(.semibold))
                    .tracking(0.8)
                    .foregroundColor(BolKeyTheme.textMuted)

                ForEach(recommended) { spec in
                    modelCard(spec)
                }

                Button {
                    withAnimation { showMoreModels.toggle() }
                } label: {
                    HStack {
                        Text(showMoreModels ? "Hide Pro & Multilingual models" : "More models (Turbo & Code-Switching)")
                            .font(.subheadline.weight(.medium))
                            .foregroundColor(BolKeyTheme.accent)
                        Spacer()
                        Image(systemName: showMoreModels ? "chevron.up" : "chevron.down")
                            .font(.caption)
                            .foregroundColor(BolKeyTheme.accent)
                    }
                    .padding(.vertical, 8)
                }

                if showMoreModels {
                    ForEach(extra) { spec in
                        modelCard(spec)
                    }
                }
            }
            .padding(20)
        }
        .background(BolKeyTheme.bgPrimary.ignoresSafeArea())
    }

    private func modelCard(_ spec: ModelSpec) -> some View {
        let installed = modelManager.installedIds.contains(spec.id)
        let dl = modelManager.downloads[spec.id]
        let isSelected = spec.modes.contains(activeMode) &&
            SharedStore.selectedModelId(for: activeMode) == spec.id

        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(spec.name)
                    .font(BolKeyTheme.serif(17, weight: .regular))
                    .foregroundColor(BolKeyTheme.textPrimary)
                Spacer()
                Text(spec.sizeLabel)
                    .font(.caption)
                    .foregroundColor(BolKeyTheme.textMuted)
            }
            Text(spec.subtitle)
                .font(.caption)
                .foregroundColor(BolKeyTheme.textSecondary)
            Text(spec.license)
                .font(.caption2)
                .foregroundColor(BolKeyTheme.textMuted)

            if let dl {
                ProgressView(value: dl.progress)
                    .tint(BolKeyTheme.accent)
                Text(dl.status)
                    .font(.caption2)
                    .foregroundColor(BolKeyTheme.accent)
            }

            HStack(spacing: 8) {
                if dl != nil {
                    Button("Cancel") {
                        modelManager.cancelDownload(spec)
                    }
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(BolKeyTheme.bgSubtle)
                    .foregroundColor(BolKeyTheme.recording)
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(BolKeyTheme.border, lineWidth: 1))
                    .cornerRadius(9)
                } else if installed {
                    Button(isSelected ? "✓ Active" : "Use Model") {
                        for m in spec.modes {
                            SharedStore.setSelectedModelId(spec.id, for: m)
                        }
                        if !spec.modes.contains(activeMode), let first = spec.modes.first {
                            activeMode = first
                            SharedStore.activeMode = first
                        }
                        updateIdleStatus()
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(isSelected ? BolKeyTheme.accentSoft : BolKeyTheme.accent)
                    .foregroundColor(isSelected ? BolKeyTheme.accent : .white)
                    .cornerRadius(9)

                    Button("Delete") {
                        modelManager.deleteModel(spec)
                        updateIdleStatus()
                    }
                    .font(.caption.weight(.medium))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(BolKeyTheme.bgSubtle)
                    .foregroundColor(BolKeyTheme.recording)
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(BolKeyTheme.border, lineWidth: 1))
                    .cornerRadius(9)
                } else {
                    Button("Download") {
                        modelManager.startDownload(spec)
                    }
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 7)
                    .background(BolKeyTheme.accent)
                    .foregroundColor(.white)
                    .cornerRadius(9)
                }
            }
            .padding(.top, 6)
        }
        .padding(16)
        .background(BolKeyTheme.bgSurface)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(BolKeyTheme.border, lineWidth: 1)
        )
        .cornerRadius(16)
    }

    // MARK: Tab 3 — Settings

    private var settingsTab: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Settings")
                    .font(BolKeyTheme.serif(28, weight: .regular))
                    .foregroundColor(BolKeyTheme.textPrimary)

                VStack(alignment: .leading, spacing: 10) {
                    Text("KEYBOARD STYLE")
                        .font(.caption2.weight(.semibold))
                        .tracking(0.8)
                        .foregroundColor(BolKeyTheme.textMuted)
                    HStack(spacing: 4) {
                        ForEach(KeyboardLayout.allCases) { layout in
                            let selected = keyboardLayout == layout
                            Button {
                                keyboardLayout = layout
                                SharedStore.keyboardLayout = layout
                            } label: {
                                Text(layout.label)
                                    .font(.subheadline.weight(selected ? .semibold : .regular))
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 9)
                                    .background(selected ? BolKeyTheme.bgSurface : Color.clear)
                                    .foregroundColor(selected ? BolKeyTheme.textPrimary : BolKeyTheme.textSecondary)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 9)
                                            .stroke(selected ? BolKeyTheme.border : Color.clear, lineWidth: 1)
                                    )
                                    .cornerRadius(9)
                            }
                        }
                    }
                    .padding(4)
                    .background(BolKeyTheme.bgSubtle)
                    .overlay(RoundedRectangle(cornerRadius: 12).stroke(BolKeyTheme.border, lineWidth: 1))
                    .cornerRadius(12)

                    Text("Flip anytime between Voice-First and Full QWERTY directly on the keyboard.")
                        .font(.caption)
                        .foregroundColor(BolKeyTheme.textMuted)
                }
                .padding(16)
                .background(BolKeyTheme.bgSurface)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(BolKeyTheme.border, lineWidth: 1))
                .cornerRadius(16)

                VStack(alignment: .leading, spacing: 10) {
                    Text("DICTATION")
                        .font(.caption2.weight(.semibold))
                        .tracking(0.8)
                        .foregroundColor(BolKeyTheme.textMuted)
                    Toggle("Auto-stop after 3s pause", isOn: $autoSilence)
                        .tint(BolKeyTheme.accent)
                        .foregroundColor(BolKeyTheme.textPrimary)
                        .onChange(of: autoSilence) { SharedStore.autoSilenceStop = $0 }
                    Toggle("Spoken punctuation & commands", isOn: $voiceCommands)
                        .tint(BolKeyTheme.accent)
                        .foregroundColor(BolKeyTheme.textPrimary)
                        .onChange(of: voiceCommands) { SharedStore.voiceCommandsEnabled = $0 }
                    Toggle("Haptic feedback", isOn: $hapticsEnabled)
                        .tint(BolKeyTheme.accent)
                        .foregroundColor(BolKeyTheme.textPrimary)
                        .onChange(of: hapticsEnabled) { SharedStore.hapticsEnabled = $0 }
                }
                .padding(16)
                .background(BolKeyTheme.bgSurface)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(BolKeyTheme.border, lineWidth: 1))
                .cornerRadius(16)

                VStack(alignment: .leading, spacing: 10) {
                    Text("IPHONE KEYBOARD SETUP")
                        .font(.caption2.weight(.semibold))
                        .tracking(0.8)
                        .foregroundColor(BolKeyTheme.textMuted)
                    Text("1. Open Settings → General → Keyboard → Keyboards → Add New Keyboard → BolKey.\n2. Enable Allow Full Access (used solely for local on-device handoff).\n3. Hold 🌐 in any app and pick BolKey.")
                        .font(.caption)
                        .foregroundColor(BolKeyTheme.textSecondary)
                    Button("Open iPhone Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) {
                            UIApplication.shared.open(url)
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(BolKeyTheme.bgSubtle)
                    .foregroundColor(BolKeyTheme.textPrimary)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(BolKeyTheme.border, lineWidth: 1))
                    .cornerRadius(10)
                }
                .padding(16)
                .background(BolKeyTheme.bgSurface)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(BolKeyTheme.border, lineWidth: 1))
                .cornerRadius(16)

                VStack(alignment: .leading, spacing: 10) {
                    Text("FEEDBACK")
                        .font(.caption2.weight(.semibold))
                        .tracking(0.8)
                        .foregroundColor(BolKeyTheme.textMuted)
                    Text("Spotted a Pinglish word that should stay in English, or have a feature idea? Send quick feedback directly—no account or tracking.")
                        .font(.caption)
                        .foregroundColor(BolKeyTheme.textSecondary)
                    Button("Send Feedback / Report a Word") {
                        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
                        let subject = "BolKey iOS v\(version) Feedback"
                            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? "BolKey%20Feedback"
                        let body = "Mode: \(activeMode.displayName)\n\nFeedback or word to improve:\n"
                            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
                        if let url = URL(string: "mailto:?subject=\(subject)&body=\(body)") {
                            UIApplication.shared.open(url)
                        }
                    }
                    .font(.subheadline.weight(.medium))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(BolKeyTheme.bgSubtle)
                    .foregroundColor(BolKeyTheme.accent)
                    .overlay(RoundedRectangle(cornerRadius: 10).stroke(BolKeyTheme.border, lineWidth: 1))
                    .cornerRadius(10)
                }
                .padding(16)
                .background(BolKeyTheme.bgSurface)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(BolKeyTheme.border, lineWidth: 1))
                .cornerRadius(16)

                VStack(alignment: .leading, spacing: 6) {
                    Text("PRIVACY & OPEN SOURCE")
                        .font(.caption2.weight(.semibold))
                        .tracking(0.8)
                        .foregroundColor(BolKeyTheme.textMuted)
                    Text("BolKey is free & open source under the MIT License. No accounts, no analytics, no servers.\n\nModel & runtime credits:\n• AI4Bharat IndicConformer (MIT)\n• Oriserve Whisper-Hindi2Hinglish (Apache-2.0)\n• NVIDIA NeMo Fast-Conformer (CC-BY-4.0)\n• OpenAI Whisper (MIT / Apache-2.0)\n• k2-fsa sherpa-onnx (Apache-2.0)")
                        .font(.caption)
                        .foregroundColor(BolKeyTheme.textSecondary)
                }
                .padding(16)
                .background(BolKeyTheme.bgSurface)
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(BolKeyTheme.border, lineWidth: 1))
                .cornerRadius(16)
            }
            .padding(20)
        }
        .background(BolKeyTheme.bgPrimary.ignoresSafeArea())
    }

    // MARK: Recording helpers

    private func updateIdleStatus() {
        guard !isRecording && !isTranscribing else { return }
        if let spec = modelManager.resolveInstalledModel(for: activeMode) {
            statusText = "Ready offline · \(spec.name)"
        } else {
            statusText = "Download a \(activeMode.shortLabel) model in Models"
        }
    }

    private func toggleRecording() {
        if isRecording {
            finishRecording()
            return
        }
        guard modelManager.resolveInstalledModel(for: activeMode) != nil else {
            selectedTab = 1
            return
        }
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
            DispatchQueue.main.async {
                guard granted else {
                    statusText = "Microphone access denied. Enable in Settings."
                    return
                }
                do {
                    BackgroundDictationSession.shared.pauseForForegroundRecorder()
                    try recorder.start(
                        autoSilenceStop: autoSilence,
                        keepSessionActiveOnStop: false,
                        onLevel: { rms in
                            self.rmsLevel = rms
                        },
                        onAutoSilence: {
                            if self.isRecording { self.finishRecording() }
                        }
                    )
                    isRecording = true
                    statusText = "Listening in \(activeMode.shortLabel)… tap to finish"
                } catch {
                    statusText = error.localizedDescription
                }
            }
        }
    }

    private func finishRecording() {
        guard isRecording else { return }
        isRecording = false
        rmsLevel = 0
        let samples = recorder.stopAndCollect()
        BackgroundDictationSession.shared.arm()
        guard let spec = modelManager.resolveInstalledModel(for: activeMode), samples.count >= 4_000 else {
            updateIdleStatus()
            return
        }
        isTranscribing = true
        statusText = "Transcribing on-device…"
        let mode = activeMode
        let dir = modelManager.modelDir(for: spec)

        Task {
            do {
                let res = try await SherpaRecognizer.shared.transcribe(
                    spec: spec,
                    modelDir: dir,
                    mode: mode,
                    samples: samples,
                    enableVoiceCommands: voiceCommands
                )
                if !res.text.isEmpty {
                    let sep = (text.isEmpty || text.last?.isWhitespace == true) ? "" : " "
                    text += sep + res.text
                    SharedStore.publishDictation(res.text)
                    statusText = "Transcribed offline in \(res.inferenceMs) ms"
                } else {
                    statusText = "No speech detected"
                }
            } catch {
                statusText = error.localizedDescription
            }
            isTranscribing = false
        }
    }
}
