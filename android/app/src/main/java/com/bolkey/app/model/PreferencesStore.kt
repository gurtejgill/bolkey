package com.bolkey.app.model

import android.content.Context
import android.content.SharedPreferences

enum class KeyboardLayout(val id: String, val label: String) {
    VOICE_FIRST("voice_first", "Voice-First"),
    FULL_QWERTY("full_qwerty", "Full QWERTY");

    companion object {
        fun fromId(id: String?): KeyboardLayout =
            entries.firstOrNull { it.id == id } ?: VOICE_FIRST
    }
}

class PreferencesStore(context: Context) {
    private val prefs: SharedPreferences =
        context.applicationContext.getSharedPreferences("bolkey_prefs", Context.MODE_PRIVATE)

    var activeMode: DictationMode
        get() = DictationMode.fromId(prefs.getString(KEY_ACTIVE_MODE, DictationMode.PINGLISH.id))
        set(value) {
            prefs.edit().putString(KEY_ACTIVE_MODE, value.id).apply()
        }

    var keyboardLayout: KeyboardLayout
        get() = KeyboardLayout.fromId(prefs.getString(KEY_KEYBOARD_LAYOUT, KeyboardLayout.VOICE_FIRST.id))
        set(value) {
            prefs.edit().putString(KEY_KEYBOARD_LAYOUT, value.id).apply()
        }

    var voiceCommandsEnabled: Boolean
        get() = prefs.getBoolean(KEY_VOICE_COMMANDS, true)
        set(value) {
            prefs.edit().putBoolean(KEY_VOICE_COMMANDS, value).apply()
        }

    var autoSilenceStop: Boolean
        get() = prefs.getBoolean(KEY_AUTO_SILENCE, true)
        set(value) {
            prefs.edit().putBoolean(KEY_AUTO_SILENCE, value).apply()
        }

    var hapticsEnabled: Boolean
        get() = prefs.getBoolean(KEY_HAPTICS, true)
        set(value) {
            prefs.edit().putBoolean(KEY_HAPTICS, value).apply()
        }

    fun selectedModelIdFor(mode: DictationMode): String =
        prefs.getString("$KEY_MODEL_PREFIX${mode.id}", null) ?: mode.defaultModelId

    fun setSelectedModelIdFor(mode: DictationMode, modelId: String) {
        prefs.edit().putString("$KEY_MODEL_PREFIX${mode.id}", modelId).apply()
    }

    companion object {
        private const val KEY_ACTIVE_MODE = "active_mode"
        private const val KEY_KEYBOARD_LAYOUT = "keyboard_layout"
        private const val KEY_VOICE_COMMANDS = "voice_commands"
        private const val KEY_AUTO_SILENCE = "auto_silence_stop"
        private const val KEY_HAPTICS = "haptics_enabled"
        private const val KEY_MODEL_PREFIX = "model_for_"
    }
}
