import Foundation

/// On-device transcript post-processor (parity with Android TranscriptCleaner.kt).
enum TranscriptCleaner {

    private static let voiceCommands: [(pattern: String, replacement: String)] = [
        (#"\b(?:new paragraph|next paragraph)\b"#, "\n\n"),
        (#"\b(?:new line|next line)\b"#, "\n"),
        (#"\b(?:exclamation mark|exclamation point)\b"#, "!"),
        (#"\bquestion mark\b"#, "?"),
        (#"\b(?:full stop|period)\b"#, "."),
        (#"\bcomma\b"#, ","),
        (#"\bcolon\b"#, ":"),
    ]

    static func process(
        rawText: String,
        mode: DictationMode,
        enableVoiceCommands: Bool = true
    ) -> String {
        var text = replacing(rawText, pattern: #"\[[A-Za-z0-9 _'/-]+\]"#, with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return "" }

        if mode == .pinglish {
            text = GurmukhiToPinglish.convert(text)
        }

        if enableVoiceCommands && mode != .punjabiGurmukhi {
            for cmd in voiceCommands {
                text = replacing(text, pattern: cmd.pattern, with: cmd.replacement)
            }
            text = replacing(text, pattern: #"[^.!?\n]*\b(?:scratch|delete|clear)\s+that\b[.,!?]*"#, with: "")
            text = replacing(text, pattern: #"\b(?:um+|uh+|erm+|uhh+|hmm+)\b"#, with: " ")
        }

        text = tidySpacing(text)
        if mode != .punjabiGurmukhi {
            text = capitalizeLatinSentences(text)
        }
        return text
    }

    private static func tidySpacing(_ input: String) -> String {
        var t = input
        t = replacing(t, pattern: #"[ \t]+([,.!?;:])"#, with: "$1")
        t = replacing(t, pattern: #"([,.!?;:])(?=[^\s\n])"#, with: "$1 ")
        t = replacing(t, pattern: #"[ \t]{2,}"#, with: " ")
        t = replacing(t, pattern: #"[ \t]*\n[ \t]*"#, with: "\n")
        t = replacing(t, pattern: #"\n{3,}"#, with: "\n\n")
        return t.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func capitalizeLatinSentences(_ input: String) -> String {
        var out = ""
        var capNext = true
        for ch in input {
            if capNext, ch >= "a" && ch <= "z" {
                out.append(ch.uppercased())
                capNext = false
            } else {
                out.append(ch)
                if ch == "." || ch == "!" || ch == "?" || ch == "\n" {
                    capNext = true
                } else if !ch.isWhitespace {
                    capNext = false
                }
            }
        }
        return replacing(out, pattern: #"\bi\b"#, with: "I", caseInsensitive: false)
    }

    private static func replacing(
        _ input: String,
        pattern: String,
        with template: String,
        caseInsensitive: Bool = true
    ) -> String {
        let opts: NSRegularExpression.Options = caseInsensitive ? [.caseInsensitive] : []
        guard let re = try? NSRegularExpression(pattern: pattern, options: opts) else { return input }
        let range = NSRange(input.startIndex..., in: input)
        return re.stringByReplacingMatches(in: input, range: range, withTemplate: template)
    }
}
