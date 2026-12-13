package com.bolkey.app

import com.bolkey.app.model.DictationMode
import com.bolkey.app.text.TranscriptCleaner
import org.junit.Assert.assertEquals
import org.junit.Test

class TranscriptCleanerTest {

    @Test
    fun stripsWhisperAnnotationsAndConvertsPinglish() {
        val raw = "[MUSIC] ਸਤਿ ਸ੍ਰੀ ਅਕਾਲ ਵੀਰੇ, ਕੀ ਹਾਲ ਹੈ? [BLANK_AUDIO]"
        val cleaned = TranscriptCleaner.process(raw, DictationMode.PINGLISH)
        assertEquals("Sat sri akal veere, ki haal hai?", cleaned)
    }

    @Test
    fun preservesGurmukhiWhenInGurmukhiMode() {
        val raw = "ਸਤਿ ਸ੍ਰੀ ਅਕਾਲ ਵੀਰੇ"
        val cleaned = TranscriptCleaner.process(raw, DictationMode.PUNJABI_GURMUKHI)
        assertEquals("ਸਤਿ ਸ੍ਰੀ ਅਕਾਲ ਵੀਰੇ", cleaned)
    }

    @Test
    fun appliesSpokenPunctuationAndScratchThat() {
        val raw = "hello comma um i am on my way full stop wrong sentence scratch that see you soon question mark"
        val cleaned = TranscriptCleaner.process(raw, DictationMode.ENGLISH, enableVoiceCommands = true)
        assertEquals("Hello, I am on my way. See you soon?", cleaned)
    }

    @Test
    fun keepsHinglishNaturalAndCapitalized() {
        val raw = "ab isko badalne ke liye new line kal milte hain"
        val cleaned = TranscriptCleaner.process(raw, DictationMode.HINGLISH, enableVoiceCommands = true)
        assertEquals("Ab isko badalne ke liye\nKal milte hain", cleaned)
    }
}
