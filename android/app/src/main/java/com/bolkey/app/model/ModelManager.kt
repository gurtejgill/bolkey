package com.bolkey.app.model

import android.content.Context
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL

class ModelManager(context: Context) {
    private val rootDir: File = File(context.applicationContext.filesDir, "models").apply {
        if (!exists()) mkdirs()
    }

    fun modelDir(spec: ModelSpec): File = File(rootDir, spec.id)

    fun fileFor(spec: ModelSpec, fileName: String): File = File(modelDir(spec), fileName)

    fun isInstalled(spec: ModelSpec): Boolean {
        val dir = modelDir(spec)
        if (!dir.isDirectory) return false
        return spec.files.all { fileSpec ->
            val f = File(dir, fileSpec.name)
            f.exists() && f.length() >= (fileSpec.sizeBytes * 0.99).toLong()
        }
    }

    /**
     * Resolves the best installed model for a dictation mode:
     * 1. User's explicitly selected model for this mode (if installed)
     * 2. Default model for this mode (if installed)
     * 3. Any installed model compatible with this mode
     */
    fun resolveInstalledModel(mode: DictationMode, prefs: PreferencesStore): ModelSpec? {
        val preferred = ModelCatalog.byId(prefs.selectedModelIdFor(mode))
        if (preferred != null && mode in preferred.modes && isInstalled(preferred)) {
            return preferred
        }
        val defaultModel = ModelCatalog.byId(mode.defaultModelId)
        if (defaultModel != null && isInstalled(defaultModel)) {
            return defaultModel
        }
        return ModelCatalog.compatibleWith(mode).firstOrNull { isInstalled(it) }
    }

    fun totalInstalledBytes(): Long =
        ModelCatalog.all.sumOf { spec ->
            val dir = modelDir(spec)
            if (!dir.exists()) 0L
            else dir.listFiles()?.sumOf { it.length() } ?: 0L
        }

    fun deleteModel(spec: ModelSpec) {
        modelDir(spec).deleteRecursively()
    }

    suspend fun download(
        spec: ModelSpec,
        onProgress: (fraction: Float, statusText: String) -> Unit,
    ) = withContext(Dispatchers.IO) {
        val dir = modelDir(spec).apply { if (!exists()) mkdirs() }
        val totalExpected = spec.totalBytes.coerceAtLeast(1L)
        var completedPriorFiles = 0L

        for ((index, fileSpec) in spec.files.withIndex()) {
            currentCoroutineContext().ensureActive()
            val dest = File(dir, fileSpec.name)
            if (dest.exists() && dest.length() >= (fileSpec.sizeBytes * 0.99).toLong()) {
                completedPriorFiles += fileSpec.sizeBytes
                onProgress(
                    (completedPriorFiles.toFloat() / totalExpected).coerceIn(0f, 1f),
                    "Verified ${fileSpec.name}",
                )
                continue
            }

            val tmp = File(dir, "${fileSpec.name}.part")
            if (tmp.exists()) tmp.delete()

            val conn = (URL(fileSpec.url).openConnection() as HttpURLConnection).apply {
                connectTimeout = 20_000
                readTimeout = 60_000
                instanceFollowRedirects = true
                setRequestProperty("User-Agent", "BolKey-Android/1.0")
            }

            try {
                val code = conn.responseCode
                if (code !in 200..299) {
                    throw IllegalStateException("Download failed (HTTP $code) for ${fileSpec.name}")
                }

                var writtenThisFile = 0L
                val buf = ByteArray(256 * 1024)
                val fileStartMs = System.currentTimeMillis()
                var lastReportMs = 0L

                conn.inputStream.use { input ->
                    FileOutputStream(tmp).use { output ->
                        while (true) {
                            currentCoroutineContext().ensureActive()
                            val n = input.read(buf)
                            if (n < 0) break
                            output.write(buf, 0, n)
                            writtenThisFile += n

                            val now = System.currentTimeMillis()
                            if (now - lastReportMs >= 150) {
                                lastReportMs = now
                                val overall = (completedPriorFiles + writtenThisFile).toFloat() / totalExpected
                                val mbDone = (completedPriorFiles + writtenThisFile) / 1_000_000L
                                val mbTotal = totalExpected / 1_000_000L
                                val elapsedSec = ((now - fileStartMs).coerceAtLeast(100L)) / 1000.0
                                val speedMBps = (writtenThisFile / 1_000_000.0) / elapsedSec
                                val speedLabel = if (speedMBps >= 0.1) String.format(" · %.1f MB/s", speedMBps) else ""
                                onProgress(
                                    overall.coerceIn(0f, 0.99f),
                                    "Downloading (${index + 1}/${spec.files.size}) · $mbDone / $mbTotal MB$speedLabel",
                                )
                            }
                        }
                    }
                }

                if (writtenThisFile < (fileSpec.sizeBytes * 0.99).toLong()) {
                    tmp.delete()
                    throw IllegalStateException(
                        "Incomplete download for ${fileSpec.name} ($writtenThisFile / ${fileSpec.sizeBytes} bytes)"
                    )
                }

                if (dest.exists()) dest.delete()
                if (!tmp.renameTo(dest)) {
                    tmp.copyTo(dest, overwrite = true)
                    tmp.delete()
                }
                completedPriorFiles += fileSpec.sizeBytes
            } catch (e: Throwable) {
                tmp.delete()
                throw e
            } finally {
                conn.disconnect()
            }
        }

        onProgress(1f, "Ready offline")
    }
}
