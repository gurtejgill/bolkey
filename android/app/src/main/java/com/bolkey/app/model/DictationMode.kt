package com.bolkey.app.model

enum class DictationMode(
    val id: String,
    val shortLabel: String,
    val displayName: String,
    val defaultModelId: String,
    val whisperLanguage: String,
) {
    PINGLISH(
        id = "pinglish",
        shortLabel = "Pinglish",
        displayName = "Punjabi · Pinglish (Roman)",
        defaultModelId = "punjabi-indicconformer",
        whisperLanguage = "pa",
    ),
    PUNJABI_GURMUKHI(
        id = "punjabi_gurmukhi",
        shortLabel = "ਪੰਜਾਬੀ",
        displayName = "Punjabi · Gurmukhi",
        defaultModelId = "punjabi-indicconformer",
        whisperLanguage = "pa",
    ),
    HINGLISH(
        id = "hinglish",
        shortLabel = "Hinglish",
        displayName = "Hinglish (Roman Hindi)",
        defaultModelId = "hinglish-swift",
        whisperLanguage = "hi",
    ),
    ENGLISH(
        id = "english",
        shortLabel = "EN",
        displayName = "English",
        defaultModelId = "english-nemo",
        whisperLanguage = "en",
    );

    companion object {
        fun fromId(id: String?): DictationMode =
            entries.firstOrNull { it.id == id } ?: PINGLISH
    }
}
