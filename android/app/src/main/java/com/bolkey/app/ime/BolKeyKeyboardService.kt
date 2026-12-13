package com.bolkey.app.ime

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.PorterDuff
import android.inputmethodservice.InputMethodService
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.text.TextUtils
import android.view.Gravity
import android.view.HapticFeedbackConstants
import android.view.MotionEvent
import android.view.View
import android.view.ViewGroup
import android.view.WindowInsets
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.FrameLayout
import android.widget.ImageButton
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.content.ContextCompat
import com.bolkey.app.R
import com.bolkey.app.asr.AudioCapture
import com.bolkey.app.asr.LocalAsrEngine
import com.bolkey.app.model.DictationMode
import com.bolkey.app.model.KeyboardLayout
import com.bolkey.app.model.ModelManager
import com.bolkey.app.model.PreferencesStore
import com.bolkey.app.ui.BolKeyPalette
import com.bolkey.app.ui.MainActivity
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * Claude-inspired warm editorial Android system keyboard (adaptive Light parchment / Dark charcoal):
 * - Voice-First (default): Calm centered terracotta Mic orb, editorial serif prompt, 5-bar waveform,
 *   4 mode pills (Pinglish | ਪੰਜਾਬੀ | Hinglish | EN), and clean bottom editing row.
 * - Full QWERTY: Warm tactile keys with subtle 1dp borders, symbols, emoji, and continuous long-press delete.
 */
class BolKeyKeyboardService : InputMethodService() {

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val mainHandler = Handler(Looper.getMainLooper())

    private lateinit var prefs: PreferencesStore
    private lateinit var modelManager: ModelManager
    private lateinit var palette: BolKeyPalette

    private var audioCapture: AudioCapture? = null
    private var transcribeJob: Job? = null
    private var isListening = false
    private var isTranscribing = false
    private var lastCommittedLength = 0

    private lateinit var rootView: LinearLayout
    private lateinit var topMicButton: ImageButton
    private lateinit var layoutToggleBtn: TextView
    private lateinit var statusBar: TextView
    private lateinit var undoButton: TextView
    private lateinit var bodyContainer: FrameLayout
    private val modeButtons = mutableMapOf<DictationMode, TextView>()

    private var voiceOrbButton: FrameLayout? = null
    private var voicePromptText: TextView? = null
    private val waveBars = mutableListOf<View>()

    private var deleteRunnable: Runnable? = null
    private var deleteCount = 0

    private var currentLayout = KeyboardLayout.VOICE_FIRST
    private var shiftState = 0
    private var symbolsMode = false
    private var emojiMode = false

    private val letterRows = listOf(
        listOf("q", "w", "e", "r", "t", "y", "u", "i", "o", "p"),
        listOf("a", "s", "d", "f", "g", "h", "j", "k", "l"),
        listOf("z", "x", "c", "v", "b", "n", "m"),
    )
    private val symbolRows = listOf(
        listOf("1", "2", "3", "4", "5", "6", "7", "8", "9", "0"),
        listOf("@", "#", "$", "_", "&", "-", "+", "(", ")", "/"),
        listOf("*", "\"", "'", ":", ";", "!", "?"),
    )
    private val emojiSet = listOf(
        "😀", "😃", "😄", "😁", "😅", "😂", "🤣", "😊",
        "🙂", "😉", "😍", "🥰", "😘", "😎", "🤔", "😴",
        "😭", "😡", "🥺", "😱", "🙏", "👍", "👎", "👌",
        "👏", "💪", "🔥", "❤️", "✨", "🎉", "☕", "🤝",
    )

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()
    private fun hairline(): Int = maxOf(1, dp(1))

    override fun onCreate() {
        super.onCreate()
        prefs = PreferencesStore(this)
        modelManager = ModelManager(this)
        palette = BolKeyPalette.of(this)
        currentLayout = prefs.keyboardLayout
    }

    override fun onCreateInputView(): View {
        palette = BolKeyPalette.of(this)
        rootView = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            )
            setBackgroundColor(palette.keyboardBg)
            setPadding(dp(6), dp(8), dp(6), dp(10) + navBarHeight())
        }

        rootView.addView(buildToolbar())
        rootView.addView(buildStatusStrip())

        bodyContainer = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            )
        }
        rootView.addView(bodyContainer)

        renderBody()
        refreshModePills()
        updateIdleStatus()

        rootView.setOnApplyWindowInsetsListener { v, insets ->
            val nav = if (Build.VERSION.SDK_INT >= 30) {
                insets.getInsets(WindowInsets.Type.navigationBars()).bottom
            } else {
                @Suppress("DEPRECATION") insets.systemWindowInsetBottom
            }
            v.setPadding(dp(6), dp(8), dp(6), dp(10) + maxOf(nav, dp(8)))
            insets
        }
        return rootView
    }

    override fun onStartInputView(info: EditorInfo?, restarting: Boolean) {
        super.onStartInputView(info, restarting)
        val latest = BolKeyPalette.of(this)
        if (latest.isDark != palette.isDark) {
            palette = latest
            setInputView(onCreateInputView())
            return
        }
        currentLayout = prefs.keyboardLayout
        shiftState = 0
        symbolsMode = false
        emojiMode = false
        lastCommittedLength = 0
        if (::bodyContainer.isInitialized) {
            renderBody()
            refreshModePills()
            if (!isListening && !isTranscribing) {
                updateIdleStatus()
            }
        }
    }

    private fun buildToolbar(): View {
        val bar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(2), 0, dp(2), dp(2))
        }

        val globe = ImageButton(this).apply {
            setImageResource(R.drawable.ic_globe)
            setColorFilter(palette.textSecondary, PorterDuff.Mode.SRC_IN)
            setBackgroundColor(Color.TRANSPARENT)
            scaleType = ImageView.ScaleType.CENTER_INSIDE
            setPadding(dp(8), dp(8), dp(8), dp(8))
            contentDescription = "Switch keyboard"
            setOnClickListener {
                haptic(this)
                showKeyboardPicker()
            }
            layoutParams = LinearLayout.LayoutParams(dp(34), dp(34))
        }
        bar.addView(globe)

        val modeBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            background = palette.rounded(palette.keyFunc, dp(14).toFloat(), palette.border, hairline())
            setPadding(dp(3), dp(3), dp(3), dp(3))
            layoutParams = LinearLayout.LayoutParams(0, dp(34), 1f).apply {
                marginStart = dp(2)
                marginEnd = dp(5)
            }
        }
        modeButtons.clear()
        for (mode in DictationMode.entries) {
            val pill = TextView(this).apply {
                text = mode.shortLabel
                textSize = 11.5f
                typeface = palette.sansMedium
                gravity = Gravity.CENTER
                maxLines = 1
                ellipsize = TextUtils.TruncateAt.END
                setPadding(dp(4), dp(3), dp(4), dp(3))
                layoutParams = LinearLayout.LayoutParams(0, dp(28), 1f)
                setOnClickListener {
                    haptic(this)
                    prefs.activeMode = mode
                    refreshModePills()
                    if (!isListening && !isTranscribing) updateIdleStatus()
                }
            }
            modeButtons[mode] = pill
            modeBar.addView(pill)
        }
        bar.addView(modeBar)

        layoutToggleBtn = TextView(this).apply {
            text = if (currentLayout == KeyboardLayout.VOICE_FIRST) "⌨" else "〰"
            textSize = 15f
            gravity = Gravity.CENTER
            setTextColor(palette.textPrimary)
            background = palette.rounded(palette.keyFunc, dp(14).toFloat(), palette.border, hairline())
            layoutParams = LinearLayout.LayoutParams(dp(36), dp(34)).apply {
                marginEnd = dp(4)
            }
            setOnClickListener {
                haptic(this)
                currentLayout = if (currentLayout == KeyboardLayout.VOICE_FIRST) {
                    KeyboardLayout.FULL_QWERTY
                } else {
                    KeyboardLayout.VOICE_FIRST
                }
                prefs.keyboardLayout = currentLayout
                renderBody()
                syncRecordingVisuals()
            }
        }
        bar.addView(layoutToggleBtn)

        topMicButton = ImageButton(this).apply {
            setImageResource(R.drawable.ic_mic)
            setColorFilter(palette.onAccent, PorterDuff.Mode.SRC_IN)
            background = palette.rounded(palette.accent, dp(17).toFloat())
            scaleType = ImageView.ScaleType.CENTER_INSIDE
            setPadding(dp(8), dp(8), dp(8), dp(8))
            contentDescription = "Voice dictation"
            setOnClickListener {
                haptic(this)
                toggleDictation()
            }
            layoutParams = LinearLayout.LayoutParams(dp(36), dp(34)).apply {
                marginEnd = dp(4)
            }
        }
        bar.addView(topMicButton)

        val hideBtn = TextView(this).apply {
            text = "⌄"
            textSize = 18f
            gravity = Gravity.CENTER
            setTextColor(palette.textSecondary)
            background = palette.rounded(palette.keyFunc, dp(14).toFloat(), palette.border, hairline())
            contentDescription = "Hide keyboard"
            layoutParams = LinearLayout.LayoutParams(dp(32), dp(34))
            setOnClickListener {
                haptic(this)
                requestHideSelf(0)
            }
        }
        bar.addView(hideBtn)

        return bar
    }

    private fun buildStatusStrip(): View {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(dp(8), dp(2), dp(8), dp(4))
        }

        statusBar = TextView(this).apply {
            textSize = 11.5f
            typeface = palette.sansRegular
            setTextColor(palette.textSecondary)
            maxLines = 1
            ellipsize = TextUtils.TruncateAt.END
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
            setOnClickListener {
                if (!hasMicPermission() || modelManager.resolveInstalledModel(prefs.activeMode, prefs) == null) {
                    openBolKeyApp()
                }
            }
        }
        row.addView(statusBar)

        undoButton = TextView(this).apply {
            text = "↺ Undo"
            textSize = 11.5f
            setTextColor(palette.accent)
            typeface = palette.sansMedium
            background = palette.rounded(palette.accentSoft, dp(10).toFloat())
            setPadding(dp(9), dp(2), dp(9), dp(2))
            visibility = View.GONE
            setOnClickListener {
                haptic(this)
                undoLastDictation()
            }
        }
        row.addView(undoButton)

        return row
    }

    private fun renderBody() {
        bodyContainer.removeAllViews()
        waveBars.clear()
        voiceOrbButton = null
        voicePromptText = null

        val isVoiceFirst = currentLayout == KeyboardLayout.VOICE_FIRST
        layoutToggleBtn.text = if (isVoiceFirst) "⌨" else "〰"
        topMicButton.visibility = if (isVoiceFirst) View.GONE else View.VISIBLE

        if (isVoiceFirst) {
            bodyContainer.addView(buildVoiceFirstPane())
        } else {
            bodyContainer.addView(buildQwertyPane())
        }
        syncRecordingVisuals()
    }

    private fun buildVoiceFirstPane(): View {
        val container = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(4), dp(6), dp(4), dp(2))
        }

        val centerStage = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            gravity = Gravity.CENTER
            background = palette.rounded(palette.bgSurface, dp(18).toFloat(), palette.border, hairline())
            setPadding(dp(16), dp(20), dp(16), dp(18))
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                dp(172),
            ).apply { bottomMargin = dp(8) }
        }

        val waveRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                dp(24),
            ).apply { bottomMargin = dp(12) }
        }
        for (i in 0 until 5) {
            val bar = View(this).apply {
                background = palette.rounded(palette.accent, dp(3).toFloat())
                alpha = 0.28f
                layoutParams = LinearLayout.LayoutParams(dp(5), dp(7)).apply {
                    marginStart = dp(3)
                    marginEnd = dp(3)
                }
            }
            waveBars.add(bar)
            waveRow.addView(bar)
        }
        centerStage.addView(waveRow)

        val orb = FrameLayout(this).apply {
            background = palette.rounded(palette.accent, dp(37).toFloat())
            isClickable = true
            isFocusable = true
            layoutParams = LinearLayout.LayoutParams(dp(74), dp(74))
            setOnClickListener {
                haptic(this)
                toggleDictation()
            }
        }
        orb.addView(ImageView(this).apply {
            setImageResource(R.drawable.ic_mic)
            setColorFilter(palette.onAccent, PorterDuff.Mode.SRC_IN)
            scaleType = ImageView.ScaleType.CENTER_INSIDE
            layoutParams = FrameLayout.LayoutParams(dp(32), dp(32), Gravity.CENTER)
        })
        voiceOrbButton = orb
        centerStage.addView(orb)

        val prompt = TextView(this).apply {
            text = "Tap to speak · ${prefs.activeMode.shortLabel}"
            textSize = 14f
            typeface = palette.serifRegular
            setTextColor(palette.textSecondary)
            gravity = Gravity.CENTER
            setPadding(0, dp(12), 0, 0)
        }
        voicePromptText = prompt
        centerStage.addView(prompt)

        container.addView(centerStage)

        container.addView(
            rowOf(
                listOf(
                    punctKey(",", 0.7f),
                    spaceKey(4.8f),
                    punctKey(".", 0.7f),
                    deleteKey(1.1f),
                    funcKey("⏎", 1.1f) { onEnter() },
                ),
            ),
        )
        return container
    }

    private fun buildQwertyPane(): View {
        val keys = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        if (emojiMode) {
            emojiSet.chunked(8).forEach { row ->
                keys.addView(rowOf(row.map { emojiKey(it) }))
            }
            keys.addView(
                rowOf(
                    listOf(
                        funcKey("ABC", 1.5f) {
                            emojiMode = false
                            renderBody()
                        },
                        spaceKey(5f),
                        deleteKey(1.5f),
                    ),
                ),
            )
            return keys
        }

        val rows = if (symbolsMode) symbolRows else letterRows
        val hints = if (symbolsMode) listOf<List<String>?>(null, null, null) else symbolRows

        keys.addView(rowOf(rows[0].mapIndexed { i, c -> charKey(c, hints[0]?.getOrNull(i)) }))

        val mid = ArrayList<View>()
        mid.add(spacer(0.5f))
        rows[1].forEachIndexed { i, c -> mid.add(charKey(c, hints[1]?.getOrNull(i))) }
        mid.add(spacer(0.5f))
        keys.addView(rowOf(mid))

        val low = ArrayList<View>()
        if (symbolsMode) low.add(spacer(1.5f)) else low.add(shiftKey())
        rows[2].forEachIndexed { i, c -> low.add(charKey(c, hints[2]?.getOrNull(i))) }
        low.add(deleteKey(1.5f))
        keys.addView(rowOf(low))

        keys.addView(
            rowOf(
                listOf(
                    funcKey(if (symbolsMode) "ABC" else "?123", 1.2f) {
                        symbolsMode = !symbolsMode
                        renderBody()
                    },
                    punctKey(",", 0.7f),
                    funcKey("☺", 0.85f) {
                        emojiMode = true
                        renderBody()
                    },
                    spaceKey(4.6f),
                    punctKey(".", 0.7f),
                    funcKey("⏎", 1.2f) { onEnter() },
                ),
            ),
        )
        return keys
    }

    private fun refreshModePills() {
        val active = prefs.activeMode
        for ((mode, tv) in modeButtons) {
            val isSelected = mode == active
            tv.background = if (isSelected) {
                palette.rounded(palette.bgSurface, dp(10).toFloat(), palette.border, hairline())
            } else {
                palette.rounded(Color.TRANSPARENT, dp(10).toFloat())
            }
            tv.setTextColor(if (isSelected) palette.accent else palette.textSecondary)
        }
        if (!isListening && !isTranscribing) {
            voicePromptText?.text = "Tap to speak · ${active.shortLabel}"
        }
    }

    private fun updateIdleStatus() {
        if (!hasMicPermission()) {
            statusBar.text = "Tap here to allow Microphone in BolKey →"
            statusBar.setTextColor(palette.processing)
            undoButton.visibility = View.GONE
            return
        }
        val mode = prefs.activeMode
        val installed = modelManager.resolveInstalledModel(mode, prefs)
        if (installed == null) {
            statusBar.text = "Download ${mode.shortLabel} model in BolKey →"
            statusBar.setTextColor(palette.processing)
            voicePromptText?.text = "Download ${mode.shortLabel} model first"
        } else {
            statusBar.text = "Offline · ${installed.name}"
            statusBar.setTextColor(palette.textMuted)
            voicePromptText?.text = "Tap to speak · ${mode.shortLabel}"
        }
        undoButton.visibility = if (lastCommittedLength > 0) View.VISIBLE else View.GONE
    }

    private fun syncRecordingVisuals() {
        val color = when {
            isListening -> palette.recording
            isTranscribing -> palette.processing
            else -> palette.accent
        }
        topMicButton.background = palette.rounded(color, dp(17).toFloat())
        voiceOrbButton?.background = palette.rounded(color, dp(37).toFloat())
        if (!isListening) updateWaveBars(0f)
    }

    private fun updateWaveBars(rms: Float) {
        if (waveBars.isEmpty()) return
        val base = (rms * 140f).coerceIn(0f, 18f)
        val mult = floatArrayOf(0.55f, 0.9f, 1.2f, 0.85f, 0.5f)
        for (i in waveBars.indices) {
            val bar = waveBars[i]
            val lp = bar.layoutParams
            lp.height = dp(6) + dp((base * mult[i]).toInt())
            bar.layoutParams = lp
            bar.background = palette.rounded(if (isListening) palette.recording else palette.accent, dp(3).toFloat())
            bar.alpha = if (isListening) 0.95f else 0.28f
        }
    }

    private fun toggleDictation() {
        if (isTranscribing) return
        if (isListening) finishDictation() else startDictation()
    }

    private fun startDictation() {
        if (!hasMicPermission()) {
            statusBar.text = "Allow Microphone in BolKey first →"
            statusBar.setTextColor(palette.recording)
            openBolKeyApp()
            return
        }

        val mode = prefs.activeMode
        val spec = modelManager.resolveInstalledModel(mode, prefs)
        if (spec == null) {
            statusBar.text = "Download a ${mode.shortLabel} model in BolKey →"
            statusBar.setTextColor(palette.processing)
            openBolKeyApp()
            return
        }

        val capture = AudioCapture(autoSilenceStop = prefs.autoSilenceStop)
        val started = capture.start(
            onLevel = { rms ->
                mainHandler.post { if (isListening) updateWaveBars(rms) }
            },
            onAutoSilence = {
                mainHandler.post { if (isListening) finishDictation() }
            },
        )
        if (!started) {
            statusBar.text = "Could not access microphone"
            statusBar.setTextColor(palette.recording)
            return
        }

        audioCapture = capture
        isListening = true
        undoButton.visibility = View.GONE
        syncRecordingVisuals()
        statusBar.setTextColor(palette.recording)
        statusBar.text = "Listening · ${mode.shortLabel} (tap mic to finish)"
        voicePromptText?.text = "Listening… tap to finish"
    }

    private fun finishDictation() {
        if (!isListening) return
        isListening = false
        val samples = audioCapture?.stopAndCollect() ?: FloatArray(0)
        audioCapture = null

        if (samples.size < 4_000) {
            syncRecordingVisuals()
            updateIdleStatus()
            return
        }

        val mode = prefs.activeMode
        val spec = modelManager.resolveInstalledModel(mode, prefs)
        if (spec == null) {
            syncRecordingVisuals()
            updateIdleStatus()
            return
        }

        isTranscribing = true
        syncRecordingVisuals()
        statusBar.setTextColor(palette.processing)
        statusBar.text = "Transcribing locally…"
        voicePromptText?.text = "Transcribing on-device…"

        transcribeJob?.cancel()
        transcribeJob = scope.launch {
            try {
                val res = LocalAsrEngine.transcribe(
                    context = this@BolKeyKeyboardService,
                    spec = spec,
                    mode = mode,
                    samples = samples,
                    enableVoiceCommands = prefs.voiceCommandsEnabled,
                )
                if (res.text.isNotEmpty()) {
                    val toInsert = withLeadingSpaceIfNeeded(res.text)
                    commit(toInsert)
                    lastCommittedLength = toInsert.length
                    statusBar.setTextColor(palette.accent)
                    statusBar.text = "Inserted · ${res.inferenceMs} ms offline"
                    voicePromptText?.text = "Tap to speak · ${mode.shortLabel}"
                    undoButton.visibility = View.VISIBLE
                } else {
                    statusBar.setTextColor(palette.textMuted)
                    statusBar.text = "No speech detected"
                    voicePromptText?.text = "Didn't catch that — tap to retry"
                }
            } catch (e: Throwable) {
                statusBar.setTextColor(palette.recording)
                statusBar.text = e.message ?: "Transcription error"
                voicePromptText?.text = "Tap to retry"
            } finally {
                isTranscribing = false
                syncRecordingVisuals()
            }
        }
    }

    private fun undoLastDictation() {
        if (lastCommittedLength <= 0) return
        currentInputConnection?.deleteSurroundingText(lastCommittedLength, 0)
        lastCommittedLength = 0
        undoButton.visibility = View.GONE
        updateIdleStatus()
    }

    private fun deleteKey(weight: Float): View {
        val view = cell("⌫", weight, palette.keyFunc, palette.textPrimary, onTap = {})
        view.setOnTouchListener { v, event ->
            when (event.action) {
                MotionEvent.ACTION_DOWN -> {
                    v.isPressed = true
                    haptic(v)
                    backspace()
                    deleteCount = 0
                    val runner = object : Runnable {
                        override fun run() {
                            backspace()
                            deleteCount++
                            val delay = if (deleteCount > 8) 45L else 95L
                            mainHandler.postDelayed(this, delay)
                        }
                    }
                    deleteRunnable = runner
                    mainHandler.postDelayed(runner, 380L)
                    true
                }
                MotionEvent.ACTION_UP, MotionEvent.ACTION_CANCEL -> {
                    v.isPressed = false
                    deleteRunnable?.let { mainHandler.removeCallbacks(it) }
                    deleteRunnable = null
                    true
                }
                else -> false
            }
        }
        return view
    }

    private fun hasMicPermission(): Boolean =
        ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED

    private fun openBolKeyApp() {
        val intent = Intent(this, MainActivity::class.java).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        startActivity(intent)
    }

    private fun haptic(view: View) {
        if (prefs.hapticsEnabled) {
            view.performHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
        }
    }

    private fun rowOf(children: List<View>): LinearLayout =
        LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            children.forEach { addView(it) }
        }

    private fun cell(
        label: String,
        weight: Float,
        fill: Int,
        textColor: Int,
        hint: String? = null,
        textSizeSp: Float? = null,
        onTap: () -> Unit,
        onLong: (() -> Unit)? = null,
    ): View {
        val frame = FrameLayout(this).apply {
            background = palette.keyDrawable(fill, dp(8).toFloat(), hairline())
            isClickable = true
            isFocusable = true
            layoutParams = LinearLayout.LayoutParams(0, dp(48), weight).apply {
                marginStart = dp(2)
                marginEnd = dp(2)
                topMargin = dp(5)
            }
            setOnClickListener {
                haptic(this)
                onTap()
            }
            if (onLong != null) {
                setOnLongClickListener {
                    haptic(this)
                    onLong()
                    true
                }
            }
        }
        frame.addView(TextView(this).apply {
            text = label
            setTextColor(textColor)
            textSize = textSizeSp ?: if (label.length > 1) 13.5f else 20f
            typeface = palette.sansMedium
            gravity = Gravity.CENTER
            layoutParams = FrameLayout.LayoutParams(
                FrameLayout.LayoutParams.MATCH_PARENT,
                FrameLayout.LayoutParams.MATCH_PARENT,
            )
        })
        if (hint != null) {
            frame.addView(TextView(this).apply {
                text = hint
                setTextColor(palette.textMuted)
                textSize = 9.5f
                typeface = palette.sansRegular
                layoutParams = FrameLayout.LayoutParams(
                    FrameLayout.LayoutParams.WRAP_CONTENT,
                    FrameLayout.LayoutParams.WRAP_CONTENT,
                ).apply {
                    gravity = Gravity.TOP or Gravity.END
                    topMargin = dp(3)
                    marginEnd = dp(6)
                }
            })
        }
        return frame
    }

    private fun charKey(base: String, hint: String?): View {
        val display = if (!symbolsMode && shiftState > 0) base.uppercase() else base
        return cell(
            label = display,
            weight = 1f,
            fill = palette.keyChar,
            textColor = palette.textPrimary,
            hint = hint,
            onTap = {
                lastCommittedLength = 0
                commit(if (!symbolsMode && shiftState > 0) base.uppercase() else base)
                if (!symbolsMode && shiftState == 1) {
                    shiftState = 0
                    renderBody()
                }
            },
            onLong = if (hint != null) ({ commit(hint) }) else null,
        )
    }

    private fun punctKey(ch: String, weight: Float = 1f): View =
        cell(ch, weight, palette.keyChar, palette.textPrimary, onTap = { commit(ch) })

    private fun emojiKey(e: String): View =
        cell(e, 1f, palette.keyChar, palette.textPrimary, textSizeSp = 20f, onTap = { commit(e) })

    private fun spaceKey(weight: Float): View =
        cell(
            label = "space",
            weight = weight,
            fill = palette.keyChar,
            textColor = palette.textMuted,
            textSizeSp = 12f,
            onTap = { commit(" ") },
            onLong = { showKeyboardPicker() },
        )

    private fun funcKey(label: String, weight: Float, onTap: () -> Unit): View =
        cell(label, weight, palette.keyFunc, palette.textPrimary, onTap = onTap)

    private fun shiftKey(): View {
        val glyph = if (shiftState == 2) "⇪" else "⇧"
        val color = if (shiftState > 0) palette.accent else palette.textSecondary
        val fill = if (shiftState == 2) palette.accentSoft else palette.keyFunc
        return cell(glyph, 1.5f, fill, color, onTap = {
            shiftState = (shiftState + 1) % 3
            renderBody()
        })
    }

    private fun spacer(weight: Float): View =
        View(this).apply { layoutParams = LinearLayout.LayoutParams(0, dp(48), weight) }

    private fun onEnter() {
        val info = currentInputEditorInfo
        val action = (info?.imeOptions ?: 0) and EditorInfo.IME_MASK_ACTION
        val noAction = ((info?.imeOptions ?: 0) and EditorInfo.IME_FLAG_NO_ENTER_ACTION) != 0
        if (!noAction && action != EditorInfo.IME_ACTION_NONE && action != EditorInfo.IME_ACTION_UNSPECIFIED) {
            sendDefaultEditorAction(true)
        } else {
            commit("\n")
        }
    }

    private fun commit(text: String) {
        currentInputConnection?.commitText(text, 1)
    }

    private fun backspace() {
        lastCommittedLength = 0
        val selected = currentInputConnection?.getSelectedText(0)
        if (!selected.isNullOrEmpty()) {
            currentInputConnection?.commitText("", 1)
        } else {
            currentInputConnection?.deleteSurroundingText(1, 0)
        }
    }

    private fun withLeadingSpaceIfNeeded(text: String): String {
        val before = currentInputConnection?.getTextBeforeCursor(1, 0)
        val needsSpace = !before.isNullOrEmpty() && !before.last().isWhitespace()
        return if (needsSpace) " $text" else text
    }

    private fun showKeyboardPicker() {
        (getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager)?.showInputMethodPicker()
    }

    private fun navBarHeight(): Int {
        val id = resources.getIdentifier("navigation_bar_height", "dimen", "android")
        return if (id > 0) resources.getDimensionPixelSize(id) else dp(24)
    }

    override fun onFinishInput() {
        super.onFinishInput()
        deleteRunnable?.let { mainHandler.removeCallbacks(it) }
        if (isListening) {
            isListening = false
            audioCapture?.cancel()
            audioCapture = null
        }
    }

    override fun onDestroy() {
        deleteRunnable?.let { mainHandler.removeCallbacks(it) }
        audioCapture?.cancel()
        audioCapture = null
        scope.cancel()
        super.onDestroy()
    }
}
