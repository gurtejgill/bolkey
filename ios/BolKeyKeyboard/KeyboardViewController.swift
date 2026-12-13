import UIKit

/// Claude-inspired warm editorial iOS Custom Keyboard Extension (adaptive Light parchment / Dark charcoal):
/// - Voice-First (default): Calm centered terracotta Mic orb + New York serif prompt + big spacebar row
/// - Full QWERTY: Crisp bordered warm keys + swipe/glide typing + fixed continuous delete + spacebar trackpad cursor
/// - 4 mode pills (Pinglish | ਪੰਜਾਬੀ | Hinglish | EN) + inline background dictation & 1-tap Undo
final class KeyboardViewController: UIInputViewController, UIGestureRecognizerDelegate {

    private enum BgDictationState {
        case idle
        case connecting
        case listening
        case transcribing
    }

    private var modeButtons: [DictationMode: UIButton] = [:]
    private var layoutToggleButton: UIButton!
    private var topMicButton: UIButton!
    private var bannerStack: UIStackView!
    private var statusPill: UILabel!
    private var insertBanner: UIButton!
    private var undoButton: UIButton!
    private var bodyContainer: UIView!
    private var voiceOrbButton: UIButton?
    private var voicePromptLabel: UILabel?

    private var bgState: BgDictationState = .idle
    private var awaitingStart = false
    private var pongTimeoutWork: DispatchWorkItem?
    private var sleepMicWork: DispatchWorkItem?
    private var darwinTokens: [(UUID, DarwinBridge.Signal)] = []

    private var currentLayout: KeyboardLayout = SharedStore.keyboardLayout
    private var shiftState = 0
    private var symbolsMode = false
    private var lastInsertedLength = 0

    // Continuous delete state (touchDown + repeat timer so it never leaves 1 char behind)
    private var deleteDelayTimer: Timer?
    private var deleteRepeatTimer: Timer?
    private var deleteCount = 0
    private var lastTrackpadX: CGFloat = 0

    // Swipe/glide typing state for Full QWERTY
    private var qwertyCharButtons: [(Character, UIButton)] = []
    private var swipePathChars: [Character] = []
    private var swipePoints: [CGPoint] = []
    private var swipeTrailLayer: CAShapeLayer?
    private weak var qwertyPaneView: UIView?

    private let letterRows = [
        ["q", "w", "e", "r", "t", "y", "u", "i", "o", "p"],
        ["a", "s", "d", "f", "g", "h", "j", "k", "l"],
        ["z", "x", "c", "v", "b", "n", "m"],
    ]
    private let symbolRows = [
        ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"],
        ["@", "#", "$", "_", "&", "-", "+", "(", ")", "/"],
        ["*", "\"", "'", ":", ";", "!", "?"],
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        buildUI()
        installDarwinObservers()
    }

    deinit {
        stopDeleteTimers()
        pongTimeoutWork?.cancel()
        for (id, signal) in darwinTokens {
            DarwinBridge.removeObserver(id: id, for: signal)
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // Cancel any pending mic auto-sleep when user returns to typing
        sleepMicWork?.cancel()
        sleepMicWork = nil
        // Always reset transient dictation states when returning/switching apps so mic never gets stuck.
        pongTimeoutWork?.cancel()
        pongTimeoutWork = nil
        awaitingStart = false
        bgState = .idle

        currentLayout = SharedStore.keyboardLayout
        refreshModePills()
        renderBody()
        syncDictationVisuals()
        autoInsertFreshDictationIfAvailable()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        stopDeleteTimers()
        pongTimeoutWork?.cancel()
        pongTimeoutWork = nil
        awaitingStart = false
        // Turn off background mic 3s after keyboard closes so iPhone orange mic dot disappears promptly.
        sleepMicWork?.cancel()
        let sleepWork = DispatchWorkItem {
            DarwinBridge.post(.disarm)
        }
        sleepMicWork = sleepWork
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0, execute: sleepWork)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.userInterfaceStyle != traitCollection.userInterfaceStyle {
            refreshModePills()
            renderBody()
        }
    }

    private func buildUI() {
        view.backgroundColor = BolKeyTheme.uiKeyboardBg

        let toolbar = buildToolbar()

        statusPill = UILabel()
        statusPill.font = .systemFont(ofSize: 12, weight: .medium)
        statusPill.textColor = BolKeyTheme.uiAccent
        statusPill.textAlignment = .center
        statusPill.isHidden = true

        var insertCfg = UIButton.Configuration.filled()
        insertCfg.baseBackgroundColor = BolKeyTheme.uiAccentSoft
        insertCfg.baseForegroundColor = BolKeyTheme.uiAccent
        insertCfg.contentInsets = NSDirectionalEdgeInsets(top: 5, leading: 10, bottom: 5, trailing: 10)
        insertCfg.cornerStyle = .medium
        insertBanner = UIButton(configuration: insertCfg)
        insertBanner.titleLabel?.font = .systemFont(ofSize: 12.5, weight: .medium)
        insertBanner.titleLabel?.lineBreakMode = .byTruncatingTail
        insertBanner.addTarget(self, action: #selector(insertPendingDictation), for: .touchUpInside)
        insertBanner.isHidden = true

        var undoCfg = UIButton.Configuration.filled()
        undoCfg.title = "↺ Undo"
        undoCfg.baseBackgroundColor = BolKeyTheme.uiAccentSoft
        undoCfg.baseForegroundColor = BolKeyTheme.uiAccent
        undoCfg.contentInsets = NSDirectionalEdgeInsets(top: 5, leading: 10, bottom: 5, trailing: 10)
        undoCfg.cornerStyle = .medium
        undoButton = UIButton(configuration: undoCfg)
        undoButton.titleLabel?.font = .systemFont(ofSize: 12, weight: .semibold)
        undoButton.addTarget(self, action: #selector(undoLastInsertion), for: .touchUpInside)
        undoButton.isHidden = true

        bannerStack = UIStackView(arrangedSubviews: [statusPill, insertBanner, undoButton])
        bannerStack.axis = .horizontal
        bannerStack.spacing = 6

        bodyContainer = UIView()

        let root = UIStackView(arrangedSubviews: [toolbar, bannerStack, bodyContainer])
        root.axis = .vertical
        root.spacing = 6
        root.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(root)

        NSLayoutConstraint.activate([
            root.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 6),
            root.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -6),
            root.topAnchor.constraint(equalTo: view.topAnchor, constant: 6),
            root.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -8),
        ])

        renderBody()
        refreshModePills()
    }

    private func buildToolbar() -> UIStackView {
        let dismissButton = UIButton(type: .system)
        dismissButton.setImage(UIImage(systemName: "keyboard.chevron.compact.down"), for: .normal)
        dismissButton.tintColor = BolKeyTheme.uiTextPrimary
        dismissButton.backgroundColor = BolKeyTheme.uiKeyFunc
        dismissButton.layer.cornerRadius = 10
        dismissButton.widthAnchor.constraint(equalToConstant: 34).isActive = true
        dismissButton.heightAnchor.constraint(equalToConstant: 32).isActive = true
        dismissButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        dismissButton.accessibilityLabel = "Hide keyboard"
        dismissButton.addTarget(self, action: #selector(dismissKeyboardTapped), for: .touchUpInside)

        let pillsContainer = UIView()
        pillsContainer.backgroundColor = BolKeyTheme.uiKeyFunc
        pillsContainer.layer.cornerRadius = 12
        pillsContainer.layer.borderWidth = 1
        pillsContainer.layer.borderColor = BolKeyTheme.uiBorder.cgColor
        pillsContainer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        let pills = UIStackView()
        pills.axis = .horizontal
        pills.distribution = .fillEqually
        pills.spacing = 2
        pills.translatesAutoresizingMaskIntoConstraints = false
        pillsContainer.addSubview(pills)
        NSLayoutConstraint.activate([
            pills.leadingAnchor.constraint(equalTo: pillsContainer.leadingAnchor, constant: 3),
            pills.trailingAnchor.constraint(equalTo: pillsContainer.trailingAnchor, constant: -3),
            pills.topAnchor.constraint(equalTo: pillsContainer.topAnchor, constant: 3),
            pills.bottomAnchor.constraint(equalTo: pillsContainer.bottomAnchor, constant: -3),
        ])

        for mode in DictationMode.allCases {
            let btn = UIButton(type: .system)
            btn.setTitle(mode.shortLabel, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 11.5, weight: .medium)
            btn.titleLabel?.adjustsFontSizeToFitWidth = true
            btn.titleLabel?.minimumScaleFactor = 0.75
            btn.layer.cornerRadius = 9
            btn.heightAnchor.constraint(equalToConstant: 26).isActive = true
            btn.addAction(UIAction { [weak self] _ in
                self?.haptic(.light)
                SharedStore.activeMode = mode
                self?.refreshModePills()
                if self?.currentLayout == .voiceFirst { self?.renderBody() }
            }, for: .touchUpInside)
            modeButtons[mode] = btn
            pills.addArrangedSubview(btn)
        }

        // Single clean layout switcher: shows `keyboard` in Voice-First, and `waveform` (NOT a second mic) in QWERTY
        layoutToggleButton = UIButton(type: .system)
        layoutToggleButton.tintColor = BolKeyTheme.uiTextPrimary
        layoutToggleButton.backgroundColor = BolKeyTheme.uiKeyFunc
        layoutToggleButton.layer.cornerRadius = 10
        layoutToggleButton.widthAnchor.constraint(equalToConstant: 34).isActive = true
        layoutToggleButton.heightAnchor.constraint(equalToConstant: 32).isActive = true
        layoutToggleButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        layoutToggleButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.haptic(.light)
            self.currentLayout = (self.currentLayout == .voiceFirst) ? .fullQwerty : .voiceFirst
            SharedStore.keyboardLayout = self.currentLayout
            self.renderBody()
        }, for: .touchUpInside)

        // Single terracotta mic button shown ONLY in Full QWERTY mode
        topMicButton = UIButton(type: .system)
        topMicButton.setImage(UIImage(systemName: "mic.fill"), for: .normal)
        topMicButton.tintColor = .white
        topMicButton.backgroundColor = BolKeyTheme.uiAccent
        topMicButton.layer.cornerRadius = 15
        topMicButton.widthAnchor.constraint(equalToConstant: 36).isActive = true
        topMicButton.heightAnchor.constraint(equalToConstant: 32).isActive = true
        topMicButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        topMicButton.accessibilityLabel = "Start voice dictation"
        topMicButton.addTarget(self, action: #selector(startDictationTapped), for: .touchUpInside)

        let bar = UIStackView(arrangedSubviews: [dismissButton, pillsContainer, layoutToggleButton, topMicButton])
        bar.axis = .horizontal
        bar.alignment = .center
        bar.spacing = 4
        return bar
    }

    private func renderBody() {
        bodyContainer.subviews.forEach { $0.removeFromSuperview() }
        qwertyCharButtons.removeAll()
        swipeTrailLayer?.removeFromSuperlayer()
        swipeTrailLayer = nil
        qwertyPaneView = nil
        voiceOrbButton = nil
        voicePromptLabel = nil

        let isVoice = currentLayout == .voiceFirst
        let toggleIcon = isVoice ? "keyboard" : "waveform"
        layoutToggleButton.setImage(UIImage(systemName: toggleIcon), for: .normal)
        layoutToggleButton.accessibilityLabel = isVoice ? "Switch to QWERTY keyboard" : "Switch to Voice Pad"
        layoutToggleButton.layer.borderColor = BolKeyTheme.uiBorder.cgColor
        topMicButton.isHidden = isVoice

        let content = isVoice ? buildVoiceFirstPane() : buildQwertyPane()
        content.translatesAutoresizingMaskIntoConstraints = false
        bodyContainer.addSubview(content)
        NSLayoutConstraint.activate([
            content.leadingAnchor.constraint(equalTo: bodyContainer.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: bodyContainer.trailingAnchor),
            content.topAnchor.constraint(equalTo: bodyContainer.topAnchor),
            content.bottomAnchor.constraint(equalTo: bodyContainer.bottomAnchor),
        ])
        syncDictationVisuals()
    }

    private func buildVoiceFirstPane() -> UIView {
        let stage = UIView()
        stage.backgroundColor = BolKeyTheme.uiBgSurface
        stage.layer.cornerRadius = 16
        stage.layer.borderWidth = 1
        stage.layer.borderColor = BolKeyTheme.uiBorder.cgColor
        stage.heightAnchor.constraint(equalToConstant: 148).isActive = true

        let orb = UIButton(type: .system)
        orb.setImage(UIImage(systemName: "mic.fill"), for: .normal)
        orb.tintColor = .white
        orb.backgroundColor = BolKeyTheme.uiAccent
        orb.layer.cornerRadius = 35
        orb.translatesAutoresizingMaskIntoConstraints = false
        orb.addTarget(self, action: #selector(startDictationTapped), for: .touchUpInside)
        stage.addSubview(orb)
        voiceOrbButton = orb

        let prompt = UILabel()
        prompt.text = "Tap to speak · \(SharedStore.activeMode.shortLabel)"
        prompt.font = BolKeyTheme.uiSerif(14.5, weight: .regular)
        prompt.textColor = BolKeyTheme.uiTextSecondary
        prompt.translatesAutoresizingMaskIntoConstraints = false
        stage.addSubview(prompt)
        voicePromptLabel = prompt

        NSLayoutConstraint.activate([
            orb.centerXAnchor.constraint(equalTo: stage.centerXAnchor),
            orb.centerYAnchor.constraint(equalTo: stage.centerYAnchor, constant: -12),
            orb.widthAnchor.constraint(equalToConstant: 70),
            orb.heightAnchor.constraint(equalToConstant: 70),
            prompt.topAnchor.constraint(equalTo: orb.bottomAnchor, constant: 10),
            prompt.centerXAnchor.constraint(equalTo: stage.centerXAnchor),
        ])

        // Bigger spacebar, compact side buttons
        let bottom = UIStackView(arrangedSubviews: [
            compactCharButton(",", width: 32),
            spaceButton(),
            compactCharButton(".", width: 32),
            deleteButton(width: 42),
            funcButton("⏎", width: 44) { [weak self] in self?.textDocumentProxy.insertText("\n") },
        ])
        bottom.axis = .horizontal
        bottom.spacing = 4

        let stack = UIStackView(arrangedSubviews: [stage, bottom])
        stack.axis = .vertical
        stack.spacing = 8
        return stack
    }

    private func buildQwertyPane() -> UIView {
        let keysStack = UIStackView()
        keysStack.axis = .vertical
        keysStack.spacing = 6
        let rows = symbolsMode ? symbolRows : letterRows

        keysStack.addArrangedSubview(rowStack(rows[0].map { charButton($0, registerForSwipe: !symbolsMode) }))
        keysStack.addArrangedSubview(rowStack(rows[1].map { charButton($0, registerForSwipe: !symbolsMode) }))

        var row3: [UIView] = []
        if !symbolsMode {
            let shiftGlyph = shiftState == 2 ? "⇪" : "⇧"
            row3.append(funcButton(shiftGlyph, width: 38) { [weak self] in
                guard let self else { return }
                self.shiftState = (self.shiftState + 1) % 3
                self.renderBody()
            })
        }
        row3.append(contentsOf: rows[2].map { charButton($0, registerForSwipe: !symbolsMode) })
        row3.append(deleteButton(width: 40))
        keysStack.addArrangedSubview(rowStack(row3, fillEqually: false))

        // Bigger spacebar, compact side buttons
        let bottom = UIStackView(arrangedSubviews: [
            funcButton(symbolsMode ? "ABC" : "123", width: 44) { [weak self] in
                guard let self else { return }
                self.symbolsMode.toggle()
                self.renderBody()
            },
            compactCharButton(",", width: 30),
            spaceButton(),
            compactCharButton(".", width: 30),
            funcButton("⏎", width: 46) { [weak self] in
                self?.textDocumentProxy.insertText("\n")
            },
        ])
        bottom.axis = .horizontal
        bottom.spacing = 4
        keysStack.addArrangedSubview(bottom)

        if !symbolsMode {
            let pan = UIPanGestureRecognizer(target: self, action: #selector(handleSwipeTyping(_:)))
            pan.cancelsTouchesInView = true
            pan.delaysTouchesBegan = false
            pan.delegate = self
            keysStack.addGestureRecognizer(pan)
            qwertyPaneView = keysStack

            let trail = CAShapeLayer()
            trail.strokeColor = BolKeyTheme.uiAccent.withAlphaComponent(0.65).cgColor
            trail.fillColor = UIColor.clear.cgColor
            trail.lineWidth = 4.5
            trail.lineCap = .round
            trail.lineJoin = .round
            keysStack.layer.addSublayer(trail)
            swipeTrailLayer = trail
        }

        return keysStack
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    @objc private func handleSwipeTyping(_ gesture: UIPanGestureRecognizer) {
        guard let pane = qwertyPaneView else { return }
        let loc = gesture.location(in: pane)

        switch gesture.state {
        case .began:
            swipePathChars.removeAll()
            let t = gesture.translation(in: pane)
            let startPt = CGPoint(x: loc.x - t.x, y: loc.y - t.y)
            swipePoints = [startPt, loc]
            recordSwipedKey(at: startPt, in: pane)
            recordSwipedKey(at: loc, in: pane)
            updateSwipeTrail()
        case .changed:
            swipePoints.append(loc)
            if swipePoints.count > 48 { swipePoints.removeFirst() }
            recordSwipedKey(at: loc, in: pane)
            updateSwipeTrail()
        case .ended:
            swipeTrailLayer?.path = nil
            swipePoints.removeAll()
            let chars = swipePathChars
            swipePathChars.removeAll()
            if chars.count >= 2, let word = SwipeMatcher.match(path: chars) {
                let finalWord: String
                if shiftState == 2 {
                    finalWord = word.uppercased()
                } else if shiftState == 1 {
                    finalWord = word.prefix(1).uppercased() + word.dropFirst()
                    shiftState = 0
                    renderBody()
                } else {
                    finalWord = word
                }
                haptic(.light)
                insertWithSmartSpace(finalWord)
                undoButton.isHidden = false
            }
        case .cancelled, .failed:
            swipeTrailLayer?.path = nil
            swipePoints.removeAll()
            swipePathChars.removeAll()
        default:
            break
        }
    }

    private func recordSwipedKey(at point: CGPoint, in pane: UIView) {
        for (ch, btn) in qwertyCharButtons {
            let frame = btn.convert(btn.bounds, to: pane).insetBy(dx: -4, dy: -4)
            if frame.contains(point) {
                if swipePathChars.last != ch {
                    swipePathChars.append(ch)
                }
                return
            }
        }
    }

    private func updateSwipeTrail() {
        guard swipePoints.count >= 2 else {
            swipeTrailLayer?.path = nil
            return
        }
        let path = UIBezierPath()
        path.move(to: swipePoints[0])
        for pt in swipePoints.dropFirst() {
            path.addLine(to: pt)
        }
        swipeTrailLayer?.path = path.cgPath
    }

    private func refreshModePills() {
        let current = SharedStore.activeMode
        for (mode, btn) in modeButtons {
            let selected = mode == current
            btn.backgroundColor = selected ? BolKeyTheme.uiBgSurface : .clear
            btn.setTitleColor(selected ? BolKeyTheme.uiAccent : BolKeyTheme.uiTextSecondary, for: .normal)
            btn.layer.borderWidth = selected ? 1 : 0
            btn.layer.borderColor = selected ? BolKeyTheme.uiBorder.cgColor : nil
        }
    }

    private func autoInsertFreshDictationIfAvailable() {
        if let fresh = SharedStore.consumeFreshAppGroupDictation(), !fresh.isEmpty {
            insertWithSmartSpace(fresh)
            insertBanner.isHidden = true
            undoButton.isHidden = false
            return
        }
        refreshInsertBanner()
    }

    private func refreshInsertBanner() {
        if let pending = SharedStore.peekPendingDictation(), !pending.isEmpty {
            let preview = pending.count > 40 ? String(pending.prefix(40)) + "…" : pending
            insertBanner.setTitle("Insert: \"\(preview)\"", for: .normal)
            insertBanner.isHidden = false
        } else {
            insertBanner.isHidden = true
        }
        undoButton.isHidden = (lastInsertedLength == 0)
    }

    private func insertWithSmartSpace(_ text: String) {
        let before = textDocumentProxy.documentContextBeforeInput
        let needsSpace = before != nil && !before!.isEmpty && !(before!.last?.isWhitespace ?? true)
        let final = needsSpace ? " \(text)" : text
        textDocumentProxy.insertText(final)
        lastInsertedLength = final.count
    }

    private func rowStack(_ views: [UIView], fillEqually: Bool = true) -> UIStackView {
        let row = UIStackView(arrangedSubviews: views)
        row.axis = .horizontal
        row.distribution = fillEqually ? .fillEqually : .fillProportionally
        row.spacing = 4
        return row
    }

    private func charButton(_ ch: String, registerForSwipe: Bool = false) -> UIButton {
        let display = (!symbolsMode && shiftState > 0) ? ch.uppercased() : ch
        let btn = UIButton(type: .system)
        btn.setTitle(display, for: .normal)
        btn.setTitleColor(BolKeyTheme.uiTextPrimary, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 19, weight: .regular)
        btn.backgroundColor = BolKeyTheme.uiKeyChar
        btn.layer.cornerRadius = 5.5
        applyNativeKeyShadow(btn)
        btn.heightAnchor.constraint(equalToConstant: 42).isActive = true
        btn.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            self.haptic(.light)
            self.lastInsertedLength = 0
            self.undoButton.isHidden = true
            self.textDocumentProxy.insertText(display)
            if !self.symbolsMode && self.shiftState == 1 {
                self.shiftState = 0
                self.renderBody()
            }
        }, for: .touchUpInside)
        if registerForSwipe, let first = ch.lowercased().first {
            qwertyCharButtons.append((first, btn))
        }
        return btn
    }

    private func compactCharButton(_ ch: String, width: CGFloat) -> UIButton {
        let btn = charButton(ch, registerForSwipe: false)
        btn.widthAnchor.constraint(equalToConstant: width).isActive = true
        btn.setContentHuggingPriority(.required, for: .horizontal)
        btn.setContentCompressionResistancePriority(.required, for: .horizontal)
        return btn
    }

    private func funcButton(_ title: String, width: CGFloat, action: @escaping () -> Void) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.setTitleColor(BolKeyTheme.uiTextPrimary, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        btn.backgroundColor = BolKeyTheme.uiKeyFunc
        btn.layer.cornerRadius = 5.5
        applyNativeKeyShadow(btn)
        btn.heightAnchor.constraint(equalToConstant: 42).isActive = true
        btn.widthAnchor.constraint(equalToConstant: width).isActive = true
        btn.setContentHuggingPriority(.required, for: .horizontal)
        btn.setContentCompressionResistancePriority(.required, for: .horizontal)
        btn.addAction(UIAction { [weak self] _ in
            self?.haptic(.light)
            action()
        }, for: .touchUpInside)
        return btn
    }

    /// Uses touchDown + repeat timer so both single taps and continuous hold reliably delete all characters down to empty.
    private func deleteButton(width: CGFloat) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle("⌫", for: .normal)
        btn.setTitleColor(BolKeyTheme.uiTextPrimary, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 16, weight: .medium)
        btn.backgroundColor = BolKeyTheme.uiKeyFunc
        btn.layer.cornerRadius = 5.5
        applyNativeKeyShadow(btn)
        btn.heightAnchor.constraint(equalToConstant: 42).isActive = true
        btn.widthAnchor.constraint(equalToConstant: width).isActive = true
        btn.setContentHuggingPriority(.required, for: .horizontal)
        btn.setContentCompressionResistancePriority(.required, for: .horizontal)
        btn.addTarget(self, action: #selector(deleteTouchDown), for: .touchDown)
        btn.addTarget(self, action: #selector(deleteTouchEnded), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        return btn
    }

    @objc private func deleteTouchDown() {
        haptic(.light)
        performSingleBackspace()
        deleteCount = 0
        stopDeleteTimers()
        deleteDelayTimer = Timer.scheduledTimer(withTimeInterval: 0.32, repeats: false) { [weak self] _ in
            guard let self else { return }
            self.deleteRepeatTimer = Timer.scheduledTimer(withTimeInterval: 0.065, repeats: true) { [weak self] _ in
                guard let self else { return }
                self.performSingleBackspace()
                self.deleteCount += 1
                if self.deleteCount > 10 {
                    self.performSingleBackspace()
                }
            }
        }
    }

    @objc private func deleteTouchEnded() {
        stopDeleteTimers()
    }

    private func stopDeleteTimers() {
        deleteDelayTimer?.invalidate()
        deleteDelayTimer = nil
        deleteRepeatTimer?.invalidate()
        deleteRepeatTimer = nil
    }

    private func performSingleBackspace() {
        lastInsertedLength = 0
        undoButton.isHidden = true
        textDocumentProxy.deleteBackward()
    }

    private func spaceButton() -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle("space", for: .normal)
        btn.setTitleColor(BolKeyTheme.uiTextMuted, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 12.5)
        btn.backgroundColor = BolKeyTheme.uiKeyChar
        btn.layer.cornerRadius = 5.5
        applyNativeKeyShadow(btn)
        btn.heightAnchor.constraint(equalToConstant: 42).isActive = true
        btn.setContentHuggingPriority(.fittingSizeLevel, for: .horizontal)
        btn.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        btn.addAction(UIAction { [weak self] _ in
            self?.haptic(.light)
            self?.textDocumentProxy.insertText(" ")
        }, for: .touchUpInside)

        let trackpad = UILongPressGestureRecognizer(target: self, action: #selector(handleTrackpad(_:)))
        trackpad.minimumPressDuration = 0.35
        btn.addGestureRecognizer(trackpad)
        return btn
    }

    @objc private func handleTrackpad(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began:
            lastTrackpadX = gesture.location(in: view).x
            haptic(.medium)
        case .changed:
            let x = gesture.location(in: view).x
            let offset = Int((x - lastTrackpadX) / 8)
            if offset != 0 {
                textDocumentProxy.adjustTextPosition(byCharacterOffset: offset)
                lastTrackpadX = x
                haptic(.light)
            }
        default:
            break
        }
    }

    @objc private func startDictationTapped() {
        haptic(.medium)
        switch bgState {
        case .listening:
            awaitingStart = false
            bgState = .transcribing
            syncDictationVisuals()
            DarwinBridge.post(.stop)
            return
        case .connecting, .transcribing:
            return
        case .idle:
            break
        }

        // First ping the backgrounded BolKey host app. If it responds within 250ms,
        // we dictate completely inline without ever leaving the user's current app.
        bgState = .connecting
        awaitingStart = false
        syncDictationVisuals()

        pongTimeoutWork?.cancel()
        let timeout = DispatchWorkItem { [weak self] in
            guard let self, self.bgState == .connecting else { return }
            self.bgState = .idle
            self.syncDictationVisuals()
            self.wakeHostAppToArm()
        }
        pongTimeoutWork = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: timeout)
        DarwinBridge.post(.ping)
    }

    private func wakeHostAppToArm() {
        let mode = SharedStore.activeMode.rawValue
        if let url = URL(string: "bolkey://dictate?mode=\(mode)&arm=1") {
            openContainingApp(url)
        }
    }

    private func installDarwinObservers() {
        darwinTokens.append((DarwinBridge.observe(.pong) { [weak self] in
            guard let self, self.bgState == .connecting else { return }
            self.pongTimeoutWork?.cancel()
            self.pongTimeoutWork = nil
            self.awaitingStart = true
            self.bgState = .listening
            self.syncDictationVisuals()
            DarwinBridge.post(.start(for: SharedStore.activeMode))
        }, .pong))

        darwinTokens.append((DarwinBridge.observe(.stateListening) { [weak self] in
            guard let self else { return }
            self.awaitingStart = false
            self.bgState = .listening
            self.syncDictationVisuals()
        }, .stateListening))

        darwinTokens.append((DarwinBridge.observe(.stateTranscribing) { [weak self] in
            guard let self else { return }
            self.awaitingStart = false
            self.bgState = .transcribing
            self.syncDictationVisuals()
        }, .stateTranscribing))

        darwinTokens.append((DarwinBridge.observe(.stateReady) { [weak self] in
            guard let self else { return }
            self.awaitingStart = false
            self.bgState = .idle
            self.syncDictationVisuals()
            if let text = SharedStore.consumeFreshAppGroupDictation(), !text.isEmpty {
                self.haptic(.light)
                self.insertWithSmartSpace(text)
                self.insertBanner.isHidden = true
                self.undoButton.isHidden = false
                return
            }
            LocalTranscriptClient.fetchLatest { [weak self] text in
                guard let self else { return }
                if let text, !text.isEmpty {
                    self.haptic(.light)
                    self.insertWithSmartSpace(text)
                    self.insertBanner.isHidden = true
                    self.undoButton.isHidden = false
                } else {
                    self.refreshInsertBanner()
                }
            }
        }, .stateReady))

        darwinTokens.append((DarwinBridge.observe(.stateIdle) { [weak self] in
            guard let self else { return }
            self.pongTimeoutWork?.cancel()
            let failedToStart = self.awaitingStart
            self.awaitingStart = false
            self.bgState = .idle
            self.syncDictationVisuals()
            // If another app stole the mic right before we started, wake BolKey to re-arm automatically.
            if failedToStart {
                self.wakeHostAppToArm()
            }
        }, .stateIdle))
    }

    private func syncDictationVisuals() {
        let color: UIColor
        let iconName: String
        let promptText: String

        switch bgState {
        case .idle:
            color = BolKeyTheme.uiAccent
            iconName = "mic.fill"
            promptText = "Tap to speak · \(SharedStore.activeMode.shortLabel)"
        case .connecting:
            color = BolKeyTheme.uiProcessing
            iconName = "mic.fill"
            promptText = "Connecting…"
        case .listening:
            color = BolKeyTheme.uiRecording
            iconName = "stop.fill"
            promptText = "Listening in \(SharedStore.activeMode.shortLabel)… tap to finish"
        case .transcribing:
            color = BolKeyTheme.uiProcessing
            iconName = "waveform"
            promptText = "Transcribing offline…"
        }

        topMicButton?.backgroundColor = color
        topMicButton?.setImage(UIImage(systemName: iconName), for: .normal)
        voiceOrbButton?.backgroundColor = color
        voiceOrbButton?.setImage(UIImage(systemName: iconName), for: .normal)
        voicePromptLabel?.text = promptText

        // Show live dictation status pill in QWERTY mode too so the top mic button always gives clear feedback
        if currentLayout == .fullQwerty && bgState != .idle {
            statusPill?.text = promptText
            statusPill?.textColor = (bgState == .listening) ? BolKeyTheme.uiRecording : BolKeyTheme.uiProcessing
            statusPill?.isHidden = false
        } else {
            statusPill?.isHidden = true
        }
    }

    @objc private func insertPendingDictation() {
        guard let text = SharedStore.consumePendingDictation(), !text.isEmpty else { return }
        haptic(.light)
        insertWithSmartSpace(text)
        refreshInsertBanner()
    }

    @objc private func undoLastInsertion() {
        guard lastInsertedLength > 0 else { return }
        haptic(.light)
        for _ in 0..<lastInsertedLength {
            textDocumentProxy.deleteBackward()
        }
        lastInsertedLength = 0
        undoButton.isHidden = true
    }

    @objc private func dismissKeyboardTapped() {
        haptic(.light)
        if bgState == .idle {
            DarwinBridge.post(.disarm)
        }
        dismissKeyboard()
    }

    private func haptic(_ style: UIImpactFeedbackGenerator.FeedbackStyle) {
        guard SharedStore.hapticsEnabled else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }

    private func applyNativeKeyShadow(_ button: UIButton) {
        button.layer.shadowColor = UIColor.black.cgColor
        button.layer.shadowOffset = CGSize(width: 0, height: 1)
        button.layer.shadowRadius = 0
        button.layer.shadowOpacity = 0.22
    }

    private func openContainingApp(_ url: URL) {
        var responder: UIResponder? = self
        while let r = responder {
            if let application = r as? UIApplication {
                application.open(url, options: [:], completionHandler: nil)
                return
            }
            responder = r.next
        }
        let selector = sel_registerName("openURL:")
        responder = self
        while let r = responder {
            if r.responds(to: selector) {
                r.perform(selector, with: url)
                return
            }
            responder = r.next
        }
    }
}
