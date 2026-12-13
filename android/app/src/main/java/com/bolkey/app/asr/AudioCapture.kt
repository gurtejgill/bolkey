package com.bolkey.app.asr

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.sqrt

/**
 * Lightweight 16 kHz mono Float32 PCM recorder using Android AudioRecord.
 * Feeds live RMS levels to the UI and optionally triggers an auto-stop callback
 * after a sustained pause following speech (hands-free keyboard dictation).
 */
class AudioCapture(
    private val sampleRate: Int = 16_000,
    private val autoSilenceStop: Boolean = true,
    private val silenceDurationMs: Long = 3_000L,
    private val noSpeechTimeoutMs: Long = 5_000L,
    private val maxDurationMs: Long = 60_000L,
) {
    private var audioRecord: AudioRecord? = null
    private var captureThread: Thread? = null
    private val active = AtomicBoolean(false)

    private val lock = Any()
    private val chunks = ArrayList<FloatArray>()
    private var totalSamples = 0

    @SuppressLint("MissingPermission")
    fun start(
        onLevel: (rms: Float) -> Unit,
        onAutoSilence: () -> Unit,
    ): Boolean {
        if (active.get()) return true

        val minBuf = AudioRecord.getMinBufferSize(
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
        )
        if (minBuf <= 0) return false

        val bufferBytes = maxOf(minBuf * 2, sampleRate / 5 * 2) // >= 200ms
        val recorder = AudioRecord(
            MediaRecorder.AudioSource.VOICE_RECOGNITION,
            sampleRate,
            AudioFormat.CHANNEL_IN_MONO,
            AudioFormat.ENCODING_PCM_16BIT,
            bufferBytes,
        )
        if (recorder.state != AudioRecord.STATE_INITIALIZED) {
            recorder.release()
            return false
        }

        synchronized(lock) {
            chunks.clear()
            totalSamples = 0
        }

        audioRecord = recorder
        active.set(true)
        recorder.startRecording()

        captureThread = Thread({
            val shortBuf = ShortArray(1600) // 100ms @ 16kHz
            val startMs = System.currentTimeMillis()
            var heardSpeech = false
            var lastVoiceMs = startMs
            val speechThreshold = 0.022f

            while (active.get()) {
                val read = recorder.read(shortBuf, 0, shortBuf.size)
                if (read <= 0) continue

                val floats = FloatArray(read)
                var sumSq = 0.0
                for (i in 0 until read) {
                    val f = shortBuf[i] / 32768.0f
                    floats[i] = f
                    sumSq += f * f
                }
                val rms = sqrt(sumSq / read).toFloat()

                synchronized(lock) {
                    chunks.add(floats)
                    totalSamples += read
                }

                onLevel(rms)

                val now = System.currentTimeMillis()
                if (rms >= speechThreshold) {
                    heardSpeech = true
                    lastVoiceMs = now
                }

                val elapsed = now - startMs
                if (elapsed >= maxDurationMs) {
                    if (active.compareAndSet(true, false)) onAutoSilence()
                    break
                }
                if (autoSilenceStop && heardSpeech && (now - lastVoiceMs) >= silenceDurationMs) {
                    if (active.compareAndSet(true, false)) onAutoSilence()
                    break
                }
                if (autoSilenceStop && !heardSpeech && elapsed >= noSpeechTimeoutMs) {
                    if (active.compareAndSet(true, false)) onAutoSilence()
                    break
                }
            }
        }, "BolKey-AudioCapture").apply { start() }

        return true
    }

    fun stopAndCollect(): FloatArray {
        active.set(false)
        try {
            audioRecord?.stop()
        } catch (_: Throwable) {
        }
        try {
            captureThread?.join(500)
        } catch (_: Throwable) {
        }
        try {
            audioRecord?.release()
        } catch (_: Throwable) {
        }
        audioRecord = null
        captureThread = null

        synchronized(lock) {
            val merged = FloatArray(totalSamples)
            var offset = 0
            for (c in chunks) {
                System.arraycopy(c, 0, merged, offset, c.size)
                offset += c.size
            }
            chunks.clear()
            totalSamples = 0
            return merged
        }
    }

    fun cancel() {
        stopAndCollect()
    }
}
