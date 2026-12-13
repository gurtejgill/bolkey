package com.bolkey.app.text

import com.bolkey.app.model.DictationMode

/**
 * On-device transcript post-processor learned from Bolkit's polish/whisperText pipeline:
 * 1. Strips Whisper non-speech bracketed annotations ([BLANK_AUDIO], [MUSIC], etc.)
 * 2. Applies optional spoken punctuation & editing commands ("new line", "comma", "scratch that")
 * 3. Converts Gurmukhi -> casual Pinglish when in PINGLISH mode
 * 4. Cleans spacing and capitalizes Latin sentence starts.
 */
object TranscriptCleaner {

    private val WHISPER_ANNOTATIONS = Regex("""\[[A-Za-z0-9 _'/-]+\]""")
    private val FILLERS = Regex("""\b(?:um+|uh+|erm+|uhh+|hmm+)\b""", RegexOption.IGNORE_CASE)

    private val VOICE_COMMANDS: List<Pair<Regex, String>> = listOf(
        Regex("""\b(?:new paragraph|next paragraph)\b""", RegexOption.IGNORE_CASE) to "\n\n",
        Regex("""\b(?:new line|next line)\b""", RegexOption.IGNORE_CASE) to "\n",
        Regex("""\b(?:exclamation mark|exclamation point)\b""", RegexOption.IGNORE_CASE) to "!",
        Regex("""\bquestion mark\b""", RegexOption.IGNORE_CASE) to "?",
        Regex("""\b(?:full stop|period)\b""", RegexOption.IGNORE_CASE) to ".",
        Regex("""\bcomma\b""", RegexOption.IGNORE_CASE) to ",",
        Regex("""\bcolon\b""", RegexOption.IGNORE_CASE) to ":",
    )

    private val SCRATCH_THAT = Regex(
        """[^.!?\n]*\b(?:scratch|delete|clear)\s+that\b[.,!?]*""",
        RegexOption.IGNORE_CASE,
    )

    fun process(
        rawText: String,
        mode: DictationMode,
        enableVoiceCommands: Boolean = true,
    ): String {
        var text = WHISPER_ANNOTATIONS.replace(rawText, " ").trim()
        if (text.isEmpty()) return ""

        if (mode == DictationMode.PINGLISH) {
            text = GurmukhiToPinglish.convert(text)
        }

        if (enableVoiceCommands && mode != DictationMode.PUNJABI_GURMUKHI) {
            for ((regex, symbol) in VOICE_COMMANDS) {
                text = regex.replace(text, symbol)
            }
            text = SCRATCH_THAT.replace(text, "")
            text = FILLERS.replace(text, " ")
        }

        text = tidySpacing(text)

        if (mode != DictationMode.PUNJABI_GURMUKHI) {
            text = capitalizeLatinSentences(text)
        }
        return text
    }

    private fun tidySpacing(input: String): String =
        input
            .replace(Regex("""[ \t]+([,.!?;:])"""), "$1")
            .replace(Regex("""([,.!?;:])(?=[^\s\n])"""), "$1 ")
            .replace(Regex("""[ \t]{2,}"""), " ")
            .replace(Regex("""[ \t]*\n[ \t]*"""), "\n")
            .replace(Regex("""\n{3,}"""), "\n\n")
            .trim()

    private fun capitalizeLatinSentences(input: String): String {
        if (input.isEmpty()) return input
        val sb = StringBuilder(input.length)
        var capitalizeNext = true
        for (ch in input) {
            if (capitalizeNext && ch in 'a'..'z') {
                sb.append(ch.uppercaseChar())
                capitalizeNext = false
            } else {
                sb.append(ch)
                if (ch == '.' || ch == '!' || ch == '?' || ch == '\n') {
                    capitalizeNext = true
                } else if (!ch.isWhitespace()) {
                    capitalizeNext = false
                }
            }
        }
        return sb.toString().replace(Regex("""\bi\b"""), "I")
    }
}
