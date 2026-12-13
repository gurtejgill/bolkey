import UIKit

/// Lightweight 100% offline swipe/glide word matcher for BolKey's QWERTY keyboard.
/// Matches a swiped key path against common English + Pinglish words and verifies with iOS UITextChecker.
enum SwipeMatcher {
    private static let vocab: [String] = [
        // Common English
        "the", "and", "for", "that", "this", "with", "you", "your", "are", "was", "were", "have", "has", "had",
        "not", "but", "what", "when", "where", "who", "why", "how", "can", "could", "will", "would", "should",
        "from", "about", "there", "their", "they", "them", "then", "than", "here", "just", "like", "time",
        "good", "great", "nice", "cool", "best", "fine", "okay", "sure", "right", "wrong", "true", "false",
        "hello", "hey", "hi", "bye", "thanks", "thank", "please", "sorry", "yes", "yeah", "nope", "bro",
        "today", "tomorrow", "tonight", "now", "soon", "later", "always", "never", "maybe", "already", "still",
        "really", "very", "much", "more", "most", "some", "many", "only", "also", "even", "back", "over",
        "come", "coming", "going", "go", "get", "getting", "make", "making", "take", "taking", "give", "want",
        "need", "know", "think", "feel", "love", "hope", "wish", "look", "see", "watch", "hear", "listen",
        "talk", "speak", "tell", "ask", "call", "calling", "text", "message", "send", "sending", "reply",
        "work", "working", "office", "home", "house", "room", "car", "drive", "driving", "food", "eat", "eating",
        "coffee", "tea", "water", "lunch", "dinner", "breakfast", "party", "movie", "music", "game", "play",
        "phone", "app", "keyboard", "voice", "mic", "audio", "video", "photo", "screen", "battery", "update",
        "check", "checking", "wait", "waiting", "ready", "busy", "free", "late", "early", "fast", "slow",
        "happy", "excited", "impress", "impressed", "awesome", "amazing", "perfect", "important", "different",
        "actually", "basically", "seriously", "definitely", "probably", "meeting", "project", "problem",
        "friend", "friends", "family", "brother", "sister", "mom", "dad", "team", "plan", "idea", "help",
        "open", "close", "start", "stop", "done", "finish", "try", "trying", "use", "using", "fix", "test",
        "morning", "evening", "night", "weekend", "week", "month", "year", "minute", "minutes", "hour", "hours",
        "people", "person", "thing", "things", "something", "everything", "nothing", "everyone", "someone",
        "because", "before", "after", "around", "through", "between", "without", "together", "again",
        // Common Pinglish / Punjabi
        "sat", "sri", "akal", "waheguru", "ji", "haanji", "shukriya", "dhanvaad",
        "main", "tu", "tusi", "asi", "oh", "eh", "aapa", "mainu", "tainu", "tuhanu", "sanu",
        "mera", "meri", "mere", "tera", "teri", "tere", "sada", "sadi", "sade", "tuhada", "apna",
        "hai", "haan", "ho", "han", "si", "ne", "nu", "vich", "ton", "naal", "layi", "te", "da", "di", "de",
        "ki", "haal", "theek", "vadia", "bahut", "thoda", "zyada", "ghatt", "zaroor", "bilkul", "pata", "achha",
        "ajj", "kal", "hun", "fer", "fir", "pehlan", "baad", "savere", "shaam", "raat",
        "reha", "rahi", "rahe", "keha", "gya", "gayi", "gaye", "aaya", "aayi", "aaye", "hoya", "kita",
        "karna", "jana", "auna", "khana", "peena", "vekhna", "dekhna", "dass", "dasso", "suno", "chall", "chalo",
        "aaja", "aajo", "ruk", "lagda", "chahida", "sakda", "punjab", "punjabi", "ghar", "pind", "shehar",
        "yaar", "veer", "veere", "bhaji", "bhen", "mummy", "papa", "kamm", "gall", "paani", "chaa", "roti",
        "paise", "gaddi", "pyaar", "dil", "kudi", "munda", "vadda", "chhota", "pakka", "kivein", "kyun",
        "kithe", "kadon", "kaun", "nahi", "kujh", "saare", "koi",
    ]

    /// Given a deduplicated sequence of lowercased swiped keys (e.g. ["h","e","r","l","o"]),
    /// returns the best matching word.
    static func match(path: [Character]) -> String? {
        guard path.count >= 2, let first = path.first, let last = path.last else { return nil }
        let pathStr = String(path)

        // Exact match if user swiped a valid short word directly
        if vocab.contains(pathStr) {
            return pathStr
        }

        var bestWord: String?
        var bestScore = Int.max

        for word in vocab {
            guard word.count >= 2,
                  word.first == first,
                  word.last == last,
                  word.count <= path.count + 2 else { continue }

            if isSubsequence(word, of: path) {
                // Prefer closer length to the swipe path
                let extra = abs(path.count - word.count)
                if extra < bestScore {
                    bestScore = extra
                    bestWord = word
                }
            }
        }

        if let bestWord {
            return bestWord
        }

        // Fallback: ask iOS offline UITextChecker for English guesses on the raw path
        let checker = UITextChecker()
        let range = NSRange(location: 0, length: pathStr.utf16.count)
        let misspelled = checker.rangeOfMisspelledWord(
            in: pathStr,
            range: range,
            startingAt: 0,
            wrap: false,
            language: "en_US"
        )
        if misspelled.location == NSNotFound {
            return pathStr
        }
        if let guesses = checker.guesses(forWordRange: range, in: pathStr, language: "en_US") {
            if let hit = guesses.first(where: { $0.lowercased().first == first && $0.lowercased().last == last }) {
                return hit.lowercased()
            }
            if let firstGuess = guesses.first {
                return firstGuess.lowercased()
            }
        }
        return nil
    }

    private static func isSubsequence(_ word: String, of path: [Character]) -> Bool {
        var idx = 0
        let chars = Array(word)
        var prevChar: Character?
        for c in chars {
            // Allow double letters (e.g. "hello", "good") without needing two separate swipes on the same key
            if c == prevChar { continue }
            var found = false
            while idx < path.count {
                if path[idx] == c {
                    idx += 1
                    found = true
                    break
                }
                idx += 1
            }
            if !found { return false }
            prevChar = c
        }
        return true
    }
}
