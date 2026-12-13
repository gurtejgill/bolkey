package com.bolkey.app.ui

import android.Manifest
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.graphics.PorterDuff
import android.os.Bundle
import android.provider.Settings
import android.view.Gravity
import android.view.View
import android.view.ViewGroup
import android.view.inputmethod.InputMethodManager
import android.widget.Button
import android.widget.EditText
import android.widget.FrameLayout
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.ScrollView
import android.widget.Switch
import android.widget.TextView
import android.widget.Toast
import androidx.activity.result.contract.ActivityResultContracts
import androidx.appcompat.app.AppCompatActivity
import androidx.core.content.ContextCompat
import com.bolkey.app.R
import com.bolkey.app.asr.AudioCapture
import com.bolkey.app.asr.LocalAsrEngine
import com.bolkey.app.model.DictationMode
import com.bolkey.app.model.KeyboardLayout
import com.bolkey.app.model.ModelCatalog
import com.bolkey.app.model.ModelManager
import com.bolkey.app.model.ModelSpec
import com.bolkey.app.model.PreferencesStore
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.launch

/**
 * Claude-inspired warm editorial BolKey companion app (Android):
 * - Adapts automatically between Warm Parchment Light (#FAF9F5) and Warm Charcoal Dark (#191917)
 * - Editorial serif headings & prose paired with crisp humanist sans controls
 * - Terracotta clay accent (#C15F3C / #D97757) and subtle 1dp warm hairline borders
 * - 3 calm tabs: Dictate | Models | Settings
 */
class MainActivity : AppCompatActivity() {

    private enum class Tab(val label: String) {
        DICTATE("Dictate"),
        MODELS("Models"),
        SETTINGS("Settings"),
    }

    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    private lateinit var prefs: PreferencesStore
    private lateinit var modelManager: ModelManager
    private lateinit var palette: BolKeyPalette

    private val activeDownloads = mutableMapOf<String, Job>()
    private val downloadProgress = mutableMapOf<String, Pair<Float, String>>()

    private var activeTab = Tab.DICTATE
    private var showMoreModels = false
    private var transcriptText = ""

    private var audioCapture: AudioCapture? = null
    private var isRecording = false
    private var isTranscribing = false
    private var statusMessage = ""

    private lateinit var contentHost: FrameLayout
    private lateinit var tabBar: LinearLayout
    private var orbView: FrameLayout? = null
    private var statusLabel: TextView? = null
    private var transcriptBox: EditText? = null
    private val waveBars = mutableListOf<View>()

    private val micPermissionLauncher = registerForActivityResult(
        ActivityResultContracts.RequestPermission(),
    ) {
        renderCurrentTab()
    }

    private fun dp(v: Int): Int = (v * resources.displayMetrics.density).toInt()
    private fun hairline(): Int = maxOf(1, dp(1))

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        prefs = PreferencesStore(this)
        modelManager = ModelManager(this)
        palette = BolKeyPalette.of(this)

        val root = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setBackgroundColor(palette.bgPrimary)
            layoutParams = ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT,
            )
        }

        contentHost = FrameLayout(this).apply {
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                0,
                1f,
            )
        }
        root.addView(contentHost)

        // Subtle warm hairline divider above bottom bar
        root.addView(View(this).apply {
            setBackgroundColor(palette.border)
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, hairline())
        })

        tabBar = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setBackgroundColor(palette.bgSurface)
            setPadding(dp(14), dp(8), dp(14), dp(14))
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            )
        }
        root.addView(tabBar)

        setContentView(root)
        renderTabBar()
        renderCurrentTab()
    }

    override fun onResume() {
        super.onResume()
        palette = BolKeyPalette.of(this)
        renderTabBar()
        renderCurrentTab()
    }

    override fun onDestroy() {
        audioCapture?.cancel()
        scope.cancel()
        super.onDestroy()
    }

    private fun renderTabBar() {
        tabBar.removeAllViews()
        for (tab in Tab.entries) {
            val selected = tab == activeTab
            tabBar.addView(TextView(this).apply {
                text = tab.label
                textSize = 13.5f
                gravity = Gravity.CENTER
                typeface = if (selected) palette.sansMedium else palette.sansRegular
                setTextColor(if (selected) palette.accent else palette.textSecondary)
                background = palette.rounded(
                    fill = if (selected) palette.accentSoft else Color.TRANSPARENT,
                    radiusPx = dp(12).toFloat(),
                )
                setPadding(dp(8), dp(9), dp(8), dp(9))
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                    marginStart = dp(4)
                    marginEnd = dp(4)
                }
                setOnClickListener {
                    if (activeTab != tab) {
                        activeTab = tab
                        renderTabBar()
                        renderCurrentTab()
                    }
                }
            })
        }
    }

    private fun renderCurrentTab() {
        contentHost.removeAllViews()
        orbView = null
        statusLabel = null
        transcriptBox = null
        waveBars.clear()

        val scroll = ScrollView(this).apply {
            isFillViewport = true
            setBackgroundColor(palette.bgPrimary)
        }
        val page = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(dp(20), dp(24), dp(20), dp(28))
        }

        when (activeTab) {
            Tab.DICTATE -> buildDictateTab(page)
            Tab.MODELS -> buildModelsTab(page)
            Tab.SETTINGS -> buildSettingsTab(page)
        }

        scroll.addView(page)
        contentHost.addView(scroll)
    }

    // MARK: Tab 1 — Dictate (Claude-inspired calm editorial composer + Mic orb)

    private fun buildDictateTab(root: LinearLayout) {
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        header.addView(TextView(this).apply {
            text = "BolKey"
            textSize = 27f
            setTextColor(palette.textPrimary)
            typeface = palette.serifRegular
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        })
        header.addView(TextView(this).apply {
            text = "Offline · Private"
            textSize = 11.5f
            typeface = palette.sansMedium
            setTextColor(palette.accent)
            background = palette.rounded(palette.accentSoft, dp(14).toFloat())
            setPadding(dp(10), dp(4), dp(10), dp(4))
        })
        root.addView(header)

        root.addView(TextView(this).apply {
            text = "Speak naturally in Pinglish, Punjabi, Hinglish, or English."
            textSize = 14f
            typeface = palette.sansRegular
            setTextColor(palette.textSecondary)
            setPadding(0, dp(4), 0, dp(18))
        })

        // Auto-hiding setup checklist until Mic + Keyboard + 1 model are ready
        val micOk = hasMicPermission()
        val imeEnabled = isBolKeyEnabled()
        val imeActive = isBolKeyDefault()
        val anyModel = ModelCatalog.all.any { modelManager.isInstalled(it) }

        if (!micOk || !imeEnabled || !imeActive || !anyModel) {
            val setupCard = borderedCard()
            setupCard.addView(TextView(this).apply {
                text = "Get started"
                textSize = 16f
                typeface = palette.serifRegular
                setTextColor(palette.textPrimary)
                setPadding(0, 0, 0, dp(4))
            })
            setupCard.addView(setupRow("Download a voice model", anyModel, "Models") {
                activeTab = Tab.MODELS
                renderTabBar()
                renderCurrentTab()
            })
            setupCard.addView(setupRow("Allow Microphone", micOk, "Allow") {
                micPermissionLauncher.launch(Manifest.permission.RECORD_AUDIO)
            })
            setupCard.addView(setupRow("Enable BolKey Keyboard", imeEnabled, "Enable") {
                startActivity(Intent(Settings.ACTION_INPUT_METHOD_SETTINGS))
            })
            setupCard.addView(setupRow("Switch to BolKey", imeActive, "Switch") {
                (getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager)
                    ?.showInputMethodPicker()
            })
            root.addView(setupCard)
            root.addView(spacer(16))
        }

        // Warm segmented mode selector
        val modeRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            background = palette.rounded(palette.bgSubtle, dp(14).toFloat(), palette.border, hairline())
            setPadding(dp(4), dp(4), dp(4), dp(4))
        }
        val activeMode = prefs.activeMode
        for (mode in DictationMode.entries) {
            val selected = mode == activeMode
            modeRow.addView(TextView(this).apply {
                text = mode.shortLabel
                textSize = 12.5f
                gravity = Gravity.CENTER
                typeface = if (selected) palette.sansMedium else palette.sansRegular
                setTextColor(if (selected) palette.textPrimary else palette.textSecondary)
                background = if (selected) {
                    palette.rounded(palette.bgSurface, dp(10).toFloat(), palette.border, hairline())
                } else {
                    palette.rounded(Color.TRANSPARENT, dp(10).toFloat())
                }
                setPadding(dp(6), dp(8), dp(6), dp(8))
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
                setOnClickListener {
                    prefs.activeMode = mode
                    statusMessage = ""
                    renderCurrentTab()
                }
            })
        }
        root.addView(modeRow)
        root.addView(spacer(16))

        // Calm centered Terracotta Mic Stage
        val stage = borderedCard().apply {
            gravity = Gravity.CENTER_HORIZONTAL
            setPadding(dp(20), dp(26), dp(20), dp(22))
        }

        val waveRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                dp(28),
            ).apply { bottomMargin = dp(16) }
        }
        for (i in 0 until 5) {
            val bar = View(this).apply {
                background = palette.rounded(palette.accent, dp(3).toFloat())
                alpha = 0.28f
                layoutParams = LinearLayout.LayoutParams(dp(5), dp(8)).apply {
                    marginStart = dp(4)
                    marginEnd = dp(4)
                }
            }
            waveBars.add(bar)
            waveRow.addView(bar)
        }
        stage.addView(waveRow)

        val orbColor = when {
            isRecording -> palette.recording
            isTranscribing -> palette.processing
            else -> palette.accent
        }
        val orb = FrameLayout(this).apply {
            background = palette.rounded(orbColor, dp(46).toFloat())
            isClickable = true
            isFocusable = true
            layoutParams = LinearLayout.LayoutParams(dp(92), dp(92))
            setOnClickListener { toggleDictation() }
        }
        orb.addView(ImageView(this).apply {
            setImageResource(R.drawable.ic_mic)
            setColorFilter(palette.onAccent, PorterDuff.Mode.SRC_IN)
            scaleType = ImageView.ScaleType.CENTER_INSIDE
            layoutParams = FrameLayout.LayoutParams(dp(38), dp(38), Gravity.CENTER)
        })
        orbView = orb
        stage.addView(orb)

        val installed = modelManager.resolveInstalledModel(activeMode, prefs)
        val defaultStatus = when {
            isRecording -> "Listening in ${activeMode.shortLabel}… tap to finish"
            isTranscribing -> "Transcribing on-device…"
            statusMessage.isNotEmpty() -> statusMessage
            installed != null -> "Ready offline · ${installed.name}"
            else -> "Download a ${activeMode.shortLabel} model in Models"
        }
        val statusTv = TextView(this).apply {
            text = defaultStatus
            textSize = 13f
            typeface = palette.sansRegular
            gravity = Gravity.CENTER
            setTextColor(
                when {
                    isRecording -> palette.recording
                    isTranscribing -> palette.processing
                    installed == null -> palette.processing
                    else -> palette.textSecondary
                },
            )
            setPadding(0, dp(14), 0, 0)
        }
        statusLabel = statusTv
        stage.addView(statusTv)
        root.addView(stage)
        root.addView(spacer(16))

        // Claude-style rounded composer card with editorial serif prose
        val composerCard = borderedCard(radiusDp = 20).apply {
            setPadding(dp(16), dp(14), dp(16), dp(12))
        }
        val edit = EditText(this).apply {
            setText(transcriptText)
            hint = "Your words appear here — or tap here to try the BolKey keyboard…"
            setHintTextColor(palette.textMuted)
            setTextColor(palette.textPrimary)
            typeface = palette.serifRegular
            textSize = 16.5f
            setLineSpacing(dp(4).toFloat(), 1f)
            minLines = 3
            gravity = Gravity.TOP or Gravity.START
            background = null
            setPadding(dp(2), dp(2), dp(2), dp(10))
        }
        transcriptBox = edit
        composerCard.addView(edit)

        composerCard.addView(View(this).apply {
            setBackgroundColor(palette.border)
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, hairline())
        })

        val actions = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(10), 0, 0)
        }
        actions.addView(TextView(this).apply {
            text = activeMode.displayName
            textSize = 12f
            typeface = palette.sansRegular
            setTextColor(palette.textMuted)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        })
        actions.addView(subtleButton("Copy") {
            val txt = edit.text.toString()
            if (txt.isNotEmpty()) {
                val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
                cm.setPrimaryClip(ClipData.newPlainText("BolKey", txt))
                Toast.makeText(this, "Copied", Toast.LENGTH_SHORT).show()
            }
        })
        actions.addView(subtleButton("Clear") {
            transcriptText = ""
            edit.setText("")
        }.apply {
            (layoutParams as LinearLayout.LayoutParams).marginStart = dp(8)
        })
        composerCard.addView(actions)
        root.addView(composerCard)
    }

    // MARK: Tab 2 — Models

    private fun buildModelsTab(root: LinearLayout) {
        val header = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        header.addView(TextView(this).apply {
            text = "Local Models"
            textSize = 26f
            typeface = palette.serifRegular
            setTextColor(palette.textPrimary)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        })
        val totalMb = modelManager.totalInstalledBytes() / 1_000_000L
        header.addView(TextView(this).apply {
            text = "$totalMb MB used"
            textSize = 12f
            typeface = palette.sansRegular
            setTextColor(palette.textMuted)
        })
        root.addView(header)

        root.addView(TextView(this).apply {
            text = "Download once, dictate completely offline. Zero servers or accounts."
            textSize = 13.5f
            typeface = palette.sansRegular
            setTextColor(palette.textSecondary)
            setPadding(0, dp(4), 0, dp(18))
        })

        val recommended = ModelCatalog.all.filter { it.badge == "Recommended" }
        val extra = ModelCatalog.all.filter { it.badge != "Recommended" }

        root.addView(sectionLabel("RECOMMENDED"))
        for (spec in recommended) {
            root.addView(buildModelCard(spec))
            root.addView(spacer(10))
        }

        root.addView(spacer(6))
        root.addView(TextView(this).apply {
            text = if (showMoreModels) "▾  Hide Pro & Multilingual models" else "▸  More models (Turbo & Code-Switching)"
            textSize = 13.5f
            typeface = palette.sansMedium
            setTextColor(palette.accent)
            setPadding(dp(2), dp(8), dp(2), dp(8))
            setOnClickListener {
                showMoreModels = !showMoreModels
                renderCurrentTab()
            }
        })

        if (showMoreModels) {
            for (spec in extra) {
                root.addView(buildModelCard(spec))
                root.addView(spacer(10))
            }
        }
    }

    private fun buildModelCard(spec: ModelSpec): View {
        val card = borderedCard()
        val installed = modelManager.isInstalled(spec)
        val downloading = activeDownloads.containsKey(spec.id)
        val isActive = prefs.activeMode in spec.modes && prefs.selectedModelIdFor(prefs.activeMode) == spec.id

        val topRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
        }
        topRow.addView(TextView(this).apply {
            text = spec.name
            textSize = 16f
            typeface = palette.serifRegular
            setTextColor(palette.textPrimary)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        })
        topRow.addView(TextView(this).apply {
            text = spec.sizeLabel()
            textSize = 12f
            typeface = palette.sansRegular
            setTextColor(palette.textMuted)
        })
        card.addView(topRow)

        card.addView(TextView(this).apply {
            text = spec.subtitle
            textSize = 13f
            typeface = palette.sansRegular
            setTextColor(palette.textSecondary)
            setPadding(0, dp(4), 0, dp(4))
        })

        card.addView(TextView(this).apply {
            text = spec.license
            textSize = 11.5f
            typeface = palette.sansRegular
            setTextColor(palette.textMuted)
        })

        if (downloading) {
            val (ratio, text) = downloadProgress[spec.id] ?: (0f to "Starting…")
            card.addView(ProgressBar(this, null, android.R.attr.progressBarStyleHorizontal).apply {
                max = 100
                progress = (ratio * 100).toInt().coerceIn(0, 100)
                setPadding(0, dp(8), 0, dp(4))
            })
            card.addView(TextView(this).apply {
                this.text = text
                textSize = 12f
                typeface = palette.sansRegular
                setTextColor(palette.accent)
            })
        }

        val actions = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, dp(12), 0, 0)
        }
        when {
            downloading -> {
                actions.addView(subtleButton("Cancel", palette.recording) {
                    activeDownloads[spec.id]?.cancel()
                    activeDownloads.remove(spec.id)
                    downloadProgress.remove(spec.id)
                    renderCurrentTab()
                })
            }
            installed -> {
                if (isActive) {
                    actions.addView(
                        pillButton("✓ Active", palette.accentSoft, palette.accent) {
                            renderCurrentTab()
                        },
                    )
                } else {
                    actions.addView(
                        pillButton("Use Model", palette.accent, palette.onAccent) {
                            for (m in spec.modes) prefs.setSelectedModelIdFor(m, spec.id)
                            if (prefs.activeMode !in spec.modes) prefs.activeMode = spec.modes.first()
                            renderCurrentTab()
                        },
                    )
                }
                actions.addView(subtleButton("Delete", palette.recording) {
                    LocalAsrEngine.unloadIfLoaded(spec.id)
                    modelManager.deleteModel(spec)
                    renderCurrentTab()
                }.apply {
                    (layoutParams as LinearLayout.LayoutParams).marginStart = dp(8)
                })
            }
            else -> {
                actions.addView(pillButton("Download", palette.accent, palette.onAccent) {
                    startDownload(spec)
                })
            }
        }
        card.addView(actions)
        return card
    }

    // MARK: Tab 3 — Settings

    private fun buildSettingsTab(root: LinearLayout) {
        root.addView(TextView(this).apply {
            text = "Settings"
            textSize = 26f
            typeface = palette.serifRegular
            setTextColor(palette.textPrimary)
        })
        root.addView(spacer(16))

        val layoutCard = borderedCard()
        layoutCard.addView(sectionLabel("KEYBOARD STYLE"))
        val layoutRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            background = palette.rounded(palette.bgSubtle, dp(12).toFloat(), palette.border, hairline())
            setPadding(dp(4), dp(4), dp(4), dp(4))
        }
        val currentLayout = prefs.keyboardLayout
        for (layout in KeyboardLayout.entries) {
            val selected = layout == currentLayout
            layoutRow.addView(TextView(this).apply {
                text = layout.label
                textSize = 13f
                gravity = Gravity.CENTER
                typeface = if (selected) palette.sansMedium else palette.sansRegular
                setTextColor(if (selected) palette.textPrimary else palette.textSecondary)
                background = if (selected) {
                    palette.rounded(palette.bgSurface, dp(9).toFloat(), palette.border, hairline())
                } else {
                    palette.rounded(Color.TRANSPARENT, dp(9).toFloat())
                }
                setPadding(dp(10), dp(9), dp(10), dp(9))
                layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
                setOnClickListener {
                    prefs.keyboardLayout = layout
                    renderCurrentTab()
                }
            })
        }
        layoutCard.addView(layoutRow)
        layoutCard.addView(TextView(this).apply {
            text = "Flip anytime between Voice-First and Full QWERTY directly on the keyboard."
            textSize = 12f
            typeface = palette.sansRegular
            setTextColor(palette.textMuted)
            setPadding(0, dp(8), 0, 0)
        })
        root.addView(layoutCard)
        root.addView(spacer(12))

        val prefCard = borderedCard()
        prefCard.addView(sectionLabel("DICTATION"))
        prefCard.addView(toggleRow(
            "Auto-stop after pause",
            "Stops and transcribes automatically after 3s of silence",
            prefs.autoSilenceStop,
        ) { prefs.autoSilenceStop = it })
        prefCard.addView(toggleRow(
            "Spoken punctuation",
            "\"comma\", \"full stop\", \"question mark\", \"new line\", \"scratch that\"",
            prefs.voiceCommandsEnabled,
        ) { prefs.voiceCommandsEnabled = it })
        prefCard.addView(toggleRow(
            "Haptic feedback",
            "Subtle tactile feedback on keyboard keys and mic button",
            prefs.hapticsEnabled,
        ) { prefs.hapticsEnabled = it })
        root.addView(prefCard)
        root.addView(spacer(12))

        val kbCard = borderedCard()
        kbCard.addView(sectionLabel("SYSTEM KEYBOARD"))
        val btnRow = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            setPadding(0, dp(6), 0, 0)
        }
        btnRow.addView(subtleButton("Keyboard Settings") {
            startActivity(Intent(Settings.ACTION_INPUT_METHOD_SETTINGS))
        })
        btnRow.addView(subtleButton("Switch Keyboard") {
            (getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager)
                ?.showInputMethodPicker()
        }.apply {
            (layoutParams as LinearLayout.LayoutParams).marginStart = dp(8)
        })
        kbCard.addView(btnRow)
        root.addView(kbCard)
        root.addView(spacer(12))

        val feedbackCard = borderedCard()
        feedbackCard.addView(sectionLabel("FEEDBACK"))
        feedbackCard.addView(TextView(this).apply {
            text = "Spotted a Pinglish word that should stay in English, or have a feature idea? Send quick feedback directly—no account or tracking."
            textSize = 12.5f
            typeface = palette.sansRegular
            setTextColor(palette.textSecondary)
            setPadding(0, dp(4), 0, dp(8))
        })
        feedbackCard.addView(subtleButton("Send Feedback / Report a Word") {
            val intent = Intent(Intent.ACTION_SENDTO).apply {
                data = android.net.Uri.parse("mailto:")
                putExtra(Intent.EXTRA_SUBJECT, "BolKey Android Feedback")
                putExtra(
                    Intent.EXTRA_TEXT,
                    "Mode: ${prefs.activeMode.displayName}\n\nFeedback or word to improve:\n",
                )
            }
            try {
                startActivity(intent)
            } catch (_: Throwable) {
                Toast.makeText(this, "No email app found", Toast.LENGTH_SHORT).show()
            }
        })
        root.addView(feedbackCard)
        root.addView(spacer(12))

        val aboutCard = borderedCard()
        aboutCard.addView(sectionLabel("PRIVACY & OPEN SOURCE"))
        aboutCard.addView(TextView(this).apply {
            text = "BolKey is free & open source under the MIT License. Zero accounts, zero analytics, zero servers.\n\n" +
                "Open-weight models & runtime credits:\n" +
                "• AI4Bharat IndicConformer (MIT)\n" +
                "• Oriserve Whisper-Hindi2Hinglish (Apache-2.0)\n" +
                "• NVIDIA NeMo Fast-Conformer (CC-BY-4.0)\n" +
                "• OpenAI Whisper (MIT / Apache-2.0)\n" +
                "• k2-fsa sherpa-onnx (Apache-2.0)"
            textSize = 12.5f
            typeface = palette.sansRegular
            setLineSpacing(dp(3).toFloat(), 1f)
            setTextColor(palette.textSecondary)
            setPadding(0, dp(4), 0, 0)
        })
        root.addView(aboutCard)
    }

    // MARK: Dictation & Download logic

    private fun toggleDictation() {
        if (isTranscribing) return
        if (isRecording) {
            stopDictation()
            return
        }
        if (!hasMicPermission()) {
            micPermissionLauncher.launch(Manifest.permission.RECORD_AUDIO)
            return
        }
        val mode = prefs.activeMode
        if (modelManager.resolveInstalledModel(mode, prefs) == null) {
            activeTab = Tab.MODELS
            renderTabBar()
            renderCurrentTab()
            Toast.makeText(this, "Download a ${mode.shortLabel} model first", Toast.LENGTH_SHORT).show()
            return
        }

        val capture = AudioCapture(autoSilenceStop = prefs.autoSilenceStop)
        val ok = capture.start(
            onLevel = { rms ->
                runOnUiThread {
                    if (isRecording) updateWaveBars(rms)
                }
            },
            onAutoSilence = {
                runOnUiThread { if (isRecording) stopDictation() }
            },
        )
        if (!ok) {
            statusMessage = "Could not open microphone"
            renderCurrentTab()
            return
        }

        audioCapture = capture
        isRecording = true
        orbView?.background = palette.rounded(palette.recording, dp(46).toFloat())
        statusLabel?.setTextColor(palette.recording)
        statusLabel?.text = "Listening in ${mode.shortLabel}… tap to finish"
    }

    private fun stopDictation() {
        if (!isRecording) return
        isRecording = false
        val samples = audioCapture?.stopAndCollect() ?: FloatArray(0)
        audioCapture = null
        updateWaveBars(0f)

        val mode = prefs.activeMode
        val spec = modelManager.resolveInstalledModel(mode, prefs)
        if (samples.size < 4_000 || spec == null) {
            renderCurrentTab()
            return
        }

        isTranscribing = true
        orbView?.background = palette.rounded(palette.processing, dp(46).toFloat())
        statusLabel?.setTextColor(palette.processing)
        statusLabel?.text = "Transcribing on-device…"

        scope.launch {
            try {
                val res = LocalAsrEngine.transcribe(
                    context = this@MainActivity,
                    spec = spec,
                    mode = mode,
                    samples = samples,
                    enableVoiceCommands = prefs.voiceCommandsEnabled,
                )
                if (res.text.isNotEmpty()) {
                    val cur = transcriptBox?.text?.toString() ?: transcriptText
                    val sep = if (cur.isEmpty() || cur.last().isWhitespace()) "" else " "
                    transcriptText = cur + sep + res.text
                    transcriptBox?.setText(transcriptText)
                    statusMessage = "Transcribed offline in ${res.inferenceMs} ms"
                } else {
                    statusMessage = "No speech detected"
                }
            } catch (e: Throwable) {
                statusMessage = e.message ?: "Transcription failed"
            } finally {
                isTranscribing = false
                renderCurrentTab()
            }
        }
    }

    private fun updateWaveBars(rms: Float) {
        if (waveBars.isEmpty()) return
        val base = (rms * 150f).coerceIn(0f, 20f)
        val mult = floatArrayOf(0.55f, 0.9f, 1.2f, 0.85f, 0.5f)
        for (i in waveBars.indices) {
            val b = waveBars[i]
            val lp = b.layoutParams
            lp.height = dp(6) + dp((base * mult[i]).toInt())
            b.layoutParams = lp
            b.background = palette.rounded(if (isRecording) palette.recording else palette.accent, dp(3).toFloat())
            b.alpha = if (isRecording) 0.95f else 0.28f
        }
    }

    private fun startDownload(spec: ModelSpec) {
        if (activeDownloads.containsKey(spec.id)) return
        downloadProgress[spec.id] = 0f to "Connecting…"
        renderCurrentTab()

        activeDownloads[spec.id] = scope.launch {
            try {
                modelManager.download(spec) { ratio, status ->
                    runOnUiThread {
                        downloadProgress[spec.id] = ratio to status
                        if (activeTab == Tab.MODELS) renderCurrentTab()
                    }
                }
                for (m in spec.modes) {
                    if (modelManager.resolveInstalledModel(m, prefs) == null) {
                        prefs.setSelectedModelIdFor(m, spec.id)
                    }
                }
                Toast.makeText(this@MainActivity, "${spec.name} ready offline!", Toast.LENGTH_SHORT).show()
            } catch (_: CancellationException) {
                Toast.makeText(this@MainActivity, "Download canceled", Toast.LENGTH_SHORT).show()
            } catch (e: Throwable) {
                Toast.makeText(this@MainActivity, e.message ?: "Download failed", Toast.LENGTH_LONG).show()
            } finally {
                activeDownloads.remove(spec.id)
                downloadProgress.remove(spec.id)
                renderCurrentTab()
            }
        }
    }

    // MARK: Calm Editorial UI Helpers

    private fun setupRow(label: String, done: Boolean, cta: String, onClick: () -> Unit): View {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(7), 0, dp(2))
        }
        row.addView(TextView(this).apply {
            text = if (done) "✓  $label" else "○  $label"
            textSize = 13.5f
            typeface = palette.sansRegular
            setTextColor(if (done) palette.accent else palette.textPrimary)
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f)
        })
        if (!done) {
            row.addView(pillButton(cta, palette.accent, palette.onAccent, onClick))
        }
        return row
    }

    private fun toggleRow(title: String, subtitle: String, checked: Boolean, onChange: (Boolean) -> Unit): View {
        val row = LinearLayout(this).apply {
            orientation = LinearLayout.HORIZONTAL
            gravity = Gravity.CENTER_VERTICAL
            setPadding(0, dp(10), 0, dp(4))
        }
        val col = LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            layoutParams = LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f).apply {
                marginEnd = dp(10)
            }
        }
        col.addView(TextView(this).apply {
            text = title
            textSize = 14f
            typeface = palette.sansMedium
            setTextColor(palette.textPrimary)
        })
        col.addView(TextView(this).apply {
            text = subtitle
            textSize = 12f
            typeface = palette.sansRegular
            setTextColor(palette.textSecondary)
        })
        row.addView(col)
        row.addView(Switch(this).apply {
            isChecked = checked
            setOnCheckedChangeListener { _, isChecked -> onChange(isChecked) }
        })
        return row
    }

    private fun sectionLabel(text: String): TextView =
        TextView(this).apply {
            this.text = text
            textSize = 11f
            letterSpacing = 0.09f
            typeface = palette.sansMedium
            setTextColor(palette.textMuted)
            setPadding(dp(2), dp(2), 0, dp(8))
        }

    private fun borderedCard(radiusDp: Int = 16): LinearLayout =
        LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            background = palette.rounded(palette.bgSurface, dp(radiusDp).toFloat(), palette.border, hairline())
            setPadding(dp(16), dp(14), dp(16), dp(14))
        }

    private fun pillButton(text: String, bg: Int, fg: Int, onClick: () -> Unit): Button =
        Button(this).apply {
            this.text = text
            isAllCaps = false
            textSize = 12.5f
            setTextColor(fg)
            typeface = palette.sansMedium
            background = palette.rounded(bg, dp(10).toFloat())
            stateListAnimator = null
            minHeight = 0
            minimumHeight = 0
            minWidth = 0
            minimumWidth = 0
            setPadding(dp(14), dp(8), dp(14), dp(8))
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            )
            setOnClickListener { onClick() }
        }

    private fun subtleButton(text: String, fg: Int = palette.textPrimary, onClick: () -> Unit): Button =
        Button(this).apply {
            this.text = text
            isAllCaps = false
            textSize = 12.5f
            setTextColor(fg)
            typeface = palette.sansMedium
            background = palette.rounded(palette.bgSubtle, dp(10).toFloat(), palette.border, hairline())
            stateListAnimator = null
            minHeight = 0
            minimumHeight = 0
            minWidth = 0
            minimumWidth = 0
            setPadding(dp(13), dp(7), dp(13), dp(7))
            layoutParams = LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
            )
            setOnClickListener { onClick() }
        }

    private fun spacer(heightDp: Int): View =
        View(this).apply {
            layoutParams = LinearLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, dp(heightDp))
        }

    private fun hasMicPermission(): Boolean =
        ContextCompat.checkSelfPermission(this, Manifest.permission.RECORD_AUDIO) ==
            PackageManager.PERMISSION_GRANTED

    private fun isBolKeyEnabled(): Boolean {
        val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as? InputMethodManager ?: return false
        return imm.enabledInputMethodList.any { it.packageName == packageName }
    }

    private fun isBolKeyDefault(): Boolean {
        val current = Settings.Secure.getString(contentResolver, Settings.Secure.DEFAULT_INPUT_METHOD)
        return current?.startsWith("$packageName/") == true
    }
}
