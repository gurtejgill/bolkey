package com.bolkey.app.asr

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.system.Os
import com.bolkey.app.model.DictationMode
import com.bolkey.app.model.ModelEngine
import com.bolkey.app.model.ModelManager
import com.bolkey.app.model.ModelSpec
import com.bolkey.app.text.TranscriptCleaner
import com.k2fsa.sherpa.onnx.FeatureConfig
import com.k2fsa.sherpa.onnx.OfflineModelConfig
import com.k2fsa.sherpa.onnx.OfflineNemoEncDecCtcModelConfig
import com.k2fsa.sherpa.onnx.OfflineRecognizer
import com.k2fsa.sherpa.onnx.OfflineRecognizerConfig
import com.k2fsa.sherpa.onnx.OfflineWhisperModelConfig
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext

/**
 * Unified local on-device ASR engine backed by sherpa-onnx.
 *
 * Runs both:
 * - NeMo CTC models (AI4Bharat IndicConformer Punjabi, NVIDIA NeMo Fast-Conformer English)
 * - Whisper int8 ONNX models (Oriserve Hinglish Swift/Apex, OpenAI Whisper Small/Turbo)
 *
 * Keeps the most recently used model warm for instant follow-up dictations and
 * automatically frees memory after 5 minutes of inactivity.
 */
object LocalAsrEngine {

    private const val SAMPLE_RATE = 16_000
    private const val IDLE_UNLOAD_MS = 5 * 60 * 1000L

    init {
        allowNewerOnnxOpset()
    }

    private fun allowNewerOnnxOpset() {
        try {
            Os.setenv("ALLOW_RELEASED_ONNX_OPSET_ONLY", "0", true)
        } catch (_: Throwable) {
        }
    }

    private val mutex = Mutex()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var recognizer: OfflineRecognizer? = null
    private var loadedKey: String? = null

    private val idleUnloadRunnable = Runnable {
        releaseBlocking()
    }

    data class Result(
        val text: String,
        val rawText: String,
        val inferenceMs: Long,
        val modelName: String,
    )

    suspend fun transcribe(
        context: Context,
        spec: ModelSpec,
        mode: DictationMode,
        samples: FloatArray,
        enableVoiceCommands: Boolean = true,
    ): Result = withContext(Dispatchers.Default) {
        if (samples.size < SAMPLE_RATE / 4) {
            return@withContext Result("", "", 0L, spec.name)
        }

        val modelManager = ModelManager(context)
        require(modelManager.isInstalled(spec)) {
            "Model ${spec.name} is not downloaded yet."
        }

        val effectiveWhisperLang = when {
            spec.engine != ModelEngine.WHISPER -> ""
            spec.whisperLanguage == "auto" -> mode.whisperLanguage
            else -> spec.whisperLanguage
        }
        val key = "${spec.id}:$effectiveWhisperLang"

        mutex.withLock {
            mainHandler.removeCallbacks(idleUnloadRunnable)
            val started = System.currentTimeMillis()

            if (loadedKey != key || recognizer == null) {
                recognizer?.release()
                recognizer = null
                loadedKey = null
                recognizer = buildRecognizer(modelManager, spec, effectiveWhisperLang)
                loadedKey = key
            }

            val rec = recognizer!!
            val stream = rec.createStream()
            val raw = try {
                stream.acceptWaveform(samples, SAMPLE_RATE)
                rec.decode(stream)
                rec.getResult(stream).text.trim()
            } finally {
                stream.release()
            }

            val cleaned = TranscriptCleaner.process(
                rawText = raw,
                mode = mode,
                enableVoiceCommands = enableVoiceCommands,
            )

            mainHandler.postDelayed(idleUnloadRunnable, IDLE_UNLOAD_MS)

            Result(
                text = cleaned,
                rawText = raw,
                inferenceMs = System.currentTimeMillis() - started,
                modelName = spec.name,
            )
        }
    }

    fun unloadIfLoaded(modelId: String) {
        if (loadedKey?.startsWith("$modelId:") == true) {
            releaseBlocking()
        }
    }

    fun releaseBlocking() {
        mainHandler.removeCallbacks(idleUnloadRunnable)
        synchronized(this) {
            try {
                recognizer?.release()
            } catch (_: Throwable) {
            }
            recognizer = null
            loadedKey = null
        }
    }

    private fun buildRecognizer(
        modelManager: ModelManager,
        spec: ModelSpec,
        whisperLang: String,
    ): OfflineRecognizer {
        allowNewerOnnxOpset()
        val threads = Runtime.getRuntime().availableProcessors().coerceIn(2, 4)
        val tokensPath = modelManager.fileFor(spec, "tokens.txt").absolutePath

        val modelConfig = when (spec.engine) {
            ModelEngine.NEMO_CTC -> {
                val onnxPath = modelManager.fileFor(spec, "model.int8.onnx").absolutePath
                OfflineModelConfig(
                    nemo = OfflineNemoEncDecCtcModelConfig(model = onnxPath),
                    tokens = tokensPath,
                    numThreads = threads,
                    provider = "cpu",
                )
            }
            ModelEngine.WHISPER -> {
                val encoderPath = modelManager.fileFor(spec, "encoder.int8.onnx").absolutePath
                val decoderPath = modelManager.fileFor(spec, "decoder.int8.onnx").absolutePath
                OfflineModelConfig(
                    whisper = OfflineWhisperModelConfig(
                        encoder = encoderPath,
                        decoder = decoderPath,
                        language = whisperLang,
                        task = "transcribe",
                    ),
                    tokens = tokensPath,
                    numThreads = threads,
                    provider = "cpu",
                )
            }
        }

        val config = OfflineRecognizerConfig(
            featConfig = FeatureConfig(sampleRate = SAMPLE_RATE, featureDim = 80),
            modelConfig = modelConfig,
            decodingMethod = "greedy_search",
        )
        return OfflineRecognizer(assetManager = null, config = config)
    }
}
