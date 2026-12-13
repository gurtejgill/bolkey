package com.bolkey.app.model

enum class ModelEngine {
    NEMO_CTC,
    WHISPER,
}

data class ModelFileSpec(
    val name: String,
    val url: String,
    val sizeBytes: Long,
)

data class ModelSpec(
    val id: String,
    val name: String,
    val subtitle: String,
    val badge: String,
    val group: String,
    val engine: ModelEngine,
    val modes: Set<DictationMode>,
    val whisperLanguage: String,
    val license: String,
    val files: List<ModelFileSpec>,
) {
    val totalBytes: Long get() = files.sumOf { it.sizeBytes }

    fun sizeLabel(): String {
        val mb = totalBytes / 1_000_000.0
        return if (mb >= 1000.0) {
            String.format("%.1f GB", mb / 1000.0)
        } else {
            "${mb.toInt()} MB"
        }
    }
}

object ModelCatalog {
    private const val BASE =
        "https://huggingface.co/parismitaglobalsolutions/indicconformer-sherpa-onnx/resolve/main"

    val all: List<ModelSpec> = listOf(
        ModelSpec(
            id = "punjabi-indicconformer",
            name = "Punjabi · IndicConformer",
            subtitle = "AI4Bharat 120M · Best accuracy for Eastern Punjabi (Pinglish & Gurmukhi)",
            badge = "Recommended",
            group = "Punjabi / Pinglish",
            engine = ModelEngine.NEMO_CTC,
            modes = setOf(DictationMode.PINGLISH, DictationMode.PUNJABI_GURMUKHI),
            whisperLanguage = "",
            license = "MIT (AI4Bharat)",
            files = listOf(
                ModelFileSpec("model.int8.onnx", "$BASE/pa/model.int8.onnx", 197_595_548L),
                ModelFileSpec("tokens.txt", "$BASE/tokens.txt", 67_605L),
            ),
        ),
        ModelSpec(
            id = "hinglish-swift",
            name = "Hinglish · Swift",
            subtitle = "Oriserve Whisper Base · Fast romanized Hinglish + Indian English",
            badge = "Recommended",
            group = "Hinglish",
            engine = ModelEngine.WHISPER,
            modes = setOf(DictationMode.HINGLISH),
            whisperLanguage = "hi",
            license = "Apache-2.0 (Oriserve)",
            files = listOf(
                ModelFileSpec("encoder.int8.onnx", "$BASE/hi-hinglish-swift/encoder.int8.onnx", 29_122_029L),
                ModelFileSpec("decoder.int8.onnx", "$BASE/hi-hinglish-swift/decoder.int8.onnx", 130_781_044L),
                ModelFileSpec("tokens.txt", "$BASE/hi-hinglish-swift/tokens.txt", 816_730L),
            ),
        ),
        ModelSpec(
            id = "hinglish-apex",
            name = "Hinglish · Apex (Turbo)",
            subtitle = "Oriserve Whisper Large-v3 Turbo · Highest accuracy Hinglish",
            badge = "Best Quality",
            group = "Hinglish",
            engine = ModelEngine.WHISPER,
            modes = setOf(DictationMode.HINGLISH),
            whisperLanguage = "hi",
            license = "Apache-2.0 (Oriserve)",
            files = listOf(
                ModelFileSpec("encoder.int8.onnx", "$BASE/hi-hinglish-apex/encoder.int8.onnx", 674_716_505L),
                ModelFileSpec("decoder.int8.onnx", "$BASE/hi-hinglish-apex/decoder.int8.onnx", 361_153_351L),
                ModelFileSpec("tokens.txt", "$BASE/hi-hinglish-apex/tokens.txt", 816_730L),
            ),
        ),
        ModelSpec(
            id = "english-nemo",
            name = "English · Fast-Conformer",
            subtitle = "NVIDIA NeMo CTC int8 · Ultra-fast offline English",
            badge = "Recommended",
            group = "English",
            engine = ModelEngine.NEMO_CTC,
            modes = setOf(DictationMode.ENGLISH),
            whisperLanguage = "",
            license = "CC-BY-4.0 (NVIDIA)",
            files = listOf(
                ModelFileSpec("model.int8.onnx", "$BASE/en/model.int8.onnx", 174_610_057L),
                ModelFileSpec("tokens.txt", "$BASE/en/tokens.txt", 11_433L),
            ),
        ),
        ModelSpec(
            id = "whisper-multi-swift",
            name = "Multilingual · Whisper Small",
            subtitle = "OpenAI Whisper Small int8 · Code-switched Punjabi + English",
            badge = "All-in-One",
            group = "Multilingual (Code-Switching)",
            engine = ModelEngine.WHISPER,
            modes = setOf(
                DictationMode.PINGLISH,
                DictationMode.PUNJABI_GURMUKHI,
                DictationMode.ENGLISH,
            ),
            whisperLanguage = "auto",
            license = "Apache-2.0 (OpenAI)",
            files = listOf(
                ModelFileSpec("encoder.int8.onnx", "$BASE/whisper-multilingual-swift/encoder.int8.onnx", 112_445_386L),
                ModelFileSpec("decoder.int8.onnx", "$BASE/whisper-multilingual-swift/decoder.int8.onnx", 262_434_151L),
                ModelFileSpec("tokens.txt", "$BASE/whisper-multilingual-swift/tokens.txt", 816_730L),
            ),
        ),
        ModelSpec(
            id = "whisper-multi-apex",
            name = "Multilingual · Whisper Turbo",
            subtitle = "OpenAI Whisper Large-v3 Turbo · Best code-switched Punjabi + English",
            badge = "Pro",
            group = "Multilingual (Code-Switching)",
            engine = ModelEngine.WHISPER,
            modes = setOf(
                DictationMode.PINGLISH,
                DictationMode.PUNJABI_GURMUKHI,
                DictationMode.ENGLISH,
            ),
            whisperLanguage = "auto",
            license = "MIT (OpenAI)",
            files = listOf(
                ModelFileSpec("encoder.int8.onnx", "$BASE/whisper-multilingual-apex/encoder.int8.onnx", 674_716_477L),
                ModelFileSpec("decoder.int8.onnx", "$BASE/whisper-multilingual-apex/decoder.int8.onnx", 361_152_887L),
                ModelFileSpec("tokens.txt", "$BASE/whisper-multilingual-apex/tokens.txt", 816_730L),
            ),
        ),
    )

    fun byId(id: String): ModelSpec? = all.firstOrNull { it.id == id }

    fun compatibleWith(mode: DictationMode): List<ModelSpec> =
        all.filter { mode in it.modes }
}
