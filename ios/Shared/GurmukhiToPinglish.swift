import Foundation

/// Deterministic, zero-latency Eastern Punjabi (Gurmukhi -> casual Pinglish) transliterator.
/// Parity-matched with Android's GurmukhiToPinglish.kt and tested against shared/pinglish_test_vectors.json.
enum GurmukhiToPinglish {

    private static let consonants: [UInt32: String] = [
        0x0A15: "k",   // ਕ
        0x0A16: "kh",  // ਖ
        0x0A17: "g",   // ਗ
        0x0A18: "gh",  // ਘ
        0x0A19: "ng",  // ਙ
        0x0A1A: "ch",  // ਚ
        0x0A1B: "chh", // ਛ
        0x0A1C: "j",   // ਜ
        0x0A1D: "jh",  // ਝ
        0x0A1E: "ny",  // ਞ
        0x0A1F: "t",   // ਟ
        0x0A20: "th",  // ਠ
        0x0A21: "d",   // ਡ
        0x0A22: "dh",  // ਢ
        0x0A23: "n",   // ਣ
        0x0A24: "t",   // ਤ
        0x0A25: "th",  // ਥ
        0x0A26: "d",   // ਦ
        0x0A27: "dh",  // ਧ
        0x0A28: "n",   // ਨ
        0x0A2A: "p",   // ਪ
        0x0A2B: "ph",  // ਫ
        0x0A2C: "b",   // ਬ
        0x0A2D: "bh",  // ਭ
        0x0A2E: "m",   // ਮ
        0x0A2F: "y",   // ਯ
        0x0A30: "r",   // ਰ
        0x0A32: "l",   // ਲ
        0x0A33: "l",   // ਲ਼
        0x0A35: "v",   // ਵ
        0x0A36: "sh",  // ਸ਼
        0x0A38: "s",   // ਸ
        0x0A39: "h",   // ਹ
        0x0A59: "kh",  // ਖ਼
        0x0A5A: "g",   // ਗ਼
        0x0A5B: "z",   // ਜ਼
        0x0A5C: "r",   // ੜ
        0x0A5E: "f",   // ਫ਼
    ]

    private static let nuktaMap: [UInt32: String] = [
        0x0A38: "sh",
        0x0A16: "kh",
        0x0A17: "g",
        0x0A1C: "z",
        0x0A2B: "f",
        0x0A32: "l",
    ]

    private static let independentVowels: [UInt32: String] = [
        0x0A05: "a",
        0x0A06: "aa",
        0x0A07: "i",
        0x0A08: "i",
        0x0A09: "u",
        0x0A0A: "oo",
        0x0A0F: "e",
        0x0A10: "ai",
        0x0A13: "o",
        0x0A14: "au",
    ]

    private static let matras: [UInt32: String] = [
        0x0A3E: "a",
        0x0A3F: "i",
        0x0A40: "i",
        0x0A41: "u",
        0x0A42: "oo",
        0x0A47: "e",
        0x0A48: "ai",
        0x0A4B: "o",
        0x0A4C: "au",
    ]

    private static let labials: Set<UInt32> = [0x0A2A, 0x0A2B, 0x0A2C, 0x0A2D, 0x0A2E, 0x0A5E]

    private static let virama: UInt32 = 0x0A4D
    private static let nukta: UInt32 = 0x0A3C
    private static let addak: UInt32 = 0x0A71
    private static let tippi: UInt32 = 0x0A70
    private static let bindi: UInt32 = 0x0A02
    private static let adakBindi: UInt32 = 0x0A01

    private static let lexicon: [String: String] = [
        "ਸਤਿ": "sat", "ਸ੍ਰੀ": "sri", "ਅਕਾਲ": "akal", "ਵਾਹਿਗੁਰੂ": "waheguru",
        "ਨਮਸਤੇ": "namaste", "ਜੀ": "ji", "ਹਾਂਜੀ": "haanji", "ਸ਼ੁਕਰੀਆ": "shukriya",
        "ਧੰਨਵਾਦ": "dhanvaad", "ਮੁਬਾਰਕ": "mubarak",
        "ਮੈਂ": "main", "ਤੂੰ": "tu", "ਤੁਸੀਂ": "tusi", "ਅਸੀਂ": "asi", "ਉਹ": "oh",
        "ਇਹ": "eh", "ਆਪਾਂ": "aapa", "ਮੈਨੂੰ": "mainu", "ਤੈਨੂੰ": "tainu",
        "ਤੁਹਾਨੂੰ": "tuhanu", "ਸਾਨੂੰ": "sanu", "ਉਹਨੂੰ": "ohnu", "ਇਹਨੂੰ": "ehnu",
        "ਮੇਰਾ": "mera", "ਮੇਰੀ": "meri", "ਮੇਰੇ": "mere", "ਤੇਰਾ": "tera", "ਤੇਰੀ": "teri",
        "ਤੇਰੇ": "tere", "ਸਾਡਾ": "sada", "ਸਾਡੀ": "sadi", "ਸਾਡੇ": "sade",
        "ਤੁਹਾਡਾ": "tuhada", "ਤੁਹਾਡੀ": "tuhadi", "ਤੁਹਾਡੇ": "tuhade",
        "ਉਹਦਾ": "ohda", "ਉਹਦੀ": "ohdi", "ਆਪਣਾ": "apna", "ਆਪਣੀ": "apni", "ਆਪਣੇ": "apne",
        "ਹੈ": "hai", "ਹਾਂ": "haan", "ਹੋ": "ho", "ਹਨ": "han", "ਸੀ": "si", "ਸਨ": "san",
        "ਆ": "aa", "ਏ": "ae", "ਨੇ": "ne", "ਨੂੰ": "nu", "ਵਿੱਚ": "vich", "ਵਿਚ": "vich",
        "ਤੋਂ": "ton", "ਨਾਲ": "naal", "ਲਈ": "layi", "ਤੇ": "te", "ਦਾ": "da", "ਦੀ": "di",
        "ਦੇ": "de", "ਦੀਆਂ": "diyan", "ਕੋਲ": "kol", "ਉੱਤੇ": "utte", "ਥੱਲੇ": "thalle",
        "ਅੰਦਰ": "andar", "ਬਾਹਰ": "bahar", "ਕੋਈ": "koi", "ਕੁਝ": "kujh", "ਸਭ": "sabh", "ਸਾਰੇ": "saare",
        "ਕੀ": "ki", "ਕਿਵੇਂ": "kivein", "ਕਿਉਂ": "kyun", "ਕਿਉਂਕਿ": "kyunki", "ਕਿੱਥੇ": "kithe",
        "ਕਦੋਂ": "kadon", "ਕੌਣ": "kaun", "ਕਿਹੜਾ": "kehda", "ਕਿਹੜੀ": "kehdi",
        "ਨਹੀਂ": "nahi", "ਨਾ": "na", "ਹਾਲ": "haal", "ਠੀਕ": "theek", "ਵਧੀਆ": "vadia",
        "ਬਹੁਤ": "bahut", "ਥੋੜ੍ਹਾ": "thoda", "ਥੋੜਾ": "thoda", "ਜ਼ਿਆਦਾ": "zyada",
        "ਘੱਟ": "ghatt", "ਜ਼ਰੂਰ": "zaroor", "ਬਿਲਕੁਲ": "bilkul", "ਸ਼ਾਇਦ": "shayad",
        "ਪਤਾ": "pata", "ਅੱਛਾ": "achha",
        "ਅੱਜ": "ajj", "ਕੱਲ੍ਹ": "kal", "ਕੱਲ": "kal", "ਪਰਸੋਂ": "parson", "ਹੁਣ": "hun",
        "ਫੇਰ": "fer", "ਫਿਰ": "fir", "ਪਹਿਲਾਂ": "pehlan", "ਬਾਅਦ": "baad", "ਵੇਲੇ": "vele",
        "ਸਵੇਰੇ": "savere", "ਦੁਪਹਿਰ": "dupehar", "ਸ਼ਾਮ": "shaam", "ਰਾਤ": "raat", "ਟਾਈਮ": "time",
        "ਰਿਹਾ": "reha", "ਰਹੀ": "rahi", "ਰਹੇ": "rahe", "ਕਿਹਾ": "keha",
        "ਗਿਆ": "gya", "ਗਈ": "gayi", "ਗਏ": "gaye", "ਆਇਆ": "aaya", "ਆਈ": "aayi", "ਆਏ": "aaye",
        "ਹੋਇਆ": "hoya", "ਹੋਈ": "hoyi", "ਹੋਏ": "hoye", "ਕੀਤਾ": "kita", "ਕੀਤੀ": "kiti", "ਕੀਤੇ": "kite",
        "ਕਰਨਾ": "karna", "ਜਾਣਾ": "jana", "ਆਉਣਾ": "auna", "ਖਾਣਾ": "khana", "ਪੀਣਾ": "peena",
        "ਸੌਣਾ": "sauna", "ਵੇਖਣਾ": "vekhna", "ਦੇਖਣਾ": "dekhna", "ਦੱਸ": "dass", "ਦੱਸੋ": "dasso",
        "ਸੁਣੋ": "suno", "ਚੱਲ": "chall", "ਚਲੋ": "chalo", "ਆਜਾ": "aaja", "ਆਜੋ": "aajo",
        "ਬਹਿ": "beh", "ਰੁਕ": "ruk", "ਲੱਗਦਾ": "lagda", "ਲੱਗਣਗੇ": "lagange",
        "ਚਾਹੀਦਾ": "chahida", "ਸਕਦਾ": "sakda", "ਸਕਦੇ": "sakde", "ਸਕਦੀ": "sakdi",
        "ਪੰਜਾਬ": "punjab", "ਪੰਜਾਬੀ": "punjabi", "ਘਰ": "ghar", "ਪਿੰਡ": "pind", "ਸ਼ਹਿਰ": "shehar",
        "ਯਾਰ": "yaar", "ਵੀਰ": "veer", "ਵੀਰੇ": "veere", "ਭਾਜੀ": "bhaji", "ਭੈਣ": "bhen",
        "ਮੰਮੀ": "mummy", "ਪਾਪਾ": "papa", "ਬੇਬੇ": "bebe", "ਬਾਪੂ": "bapu",
        "ਕੰਮ": "kamm", "ਗੱਲ": "gall", "ਗੱਲਾਂ": "gallan", "ਪਾਣੀ": "paani", "ਚਾਹ": "chaa",
        "ਰੋਟੀ": "roti", "ਪੈਸੇ": "paise", "ਗੱਡੀ": "gaddi", "ਫੋਨ": "phone", "ਫ਼ੋਨ": "phone",
        "ਸਕੂਲ": "school", "ਦਫ਼ਤਰ": "daftar", "ਪਿਆਰ": "pyaar", "ਦਿਲ": "dil",
        "ਕੁੜੀ": "kudi", "ਮੁੰਡਾ": "munda", "ਵੱਡਾ": "vadda", "ਛੋਟਾ": "chhota", "ਪੱਕਾ": "pakka",
        // Everyday English loanwords spoken in Punjabi (preserves standard English spelling)
        "ਇਮਪ੍ਰੈੱਸ": "impress", "ਇਮਪ੍ਰੈਸ": "impress", "ਇੰਪ੍ਰੈੱਸ": "impress", "ਇੰਪ੍ਰੈਸ": "impress",
        "ਇਮਪ੍ਰੈੱਸਡ": "impressed", "ਇੰਪ੍ਰੈੱਸਡ": "impressed",
        "ਮੈਸੇਜ": "message", "ਆਫ਼ਿਸ": "office", "ਆਫਿਸ": "office", "ਮੀਟਿੰਗ": "meeting",
        "ਕਾਲ": "call", "ਪਲੀਜ਼": "please", "ਪਲੀਜ": "please", "ਸੌਰੀ": "sorry", "ਸੋਰੀ": "sorry",
        "ਥੈਂਕਸ": "thanks", "ਓਕੇ": "okay", "ਪ੍ਰੌਬਲਮ": "problem", "ਪ੍ਰੋਬਲਮ": "problem",
        "ਪ੍ਰੋਜੈਕਟ": "project", "ਅਪਡੇਟ": "update", "ਐਪ": "app", "ਕੀਬੋਰਡ": "keyboard",
        "ਵੀਡੀਓ": "video", "ਫ਼ੋਟੋ": "photo", "ਫੋਟੋ": "photo", "ਗੂਗਲ": "Google",
        "ਵਟਸਐਪ": "WhatsApp", "ਵੱਟਸਐਪ": "WhatsApp", "ਆਈਫ਼ੋਨ": "iPhone", "ਆਈਫੋਨ": "iPhone",
        "ਐਂਡਰਾਇਡ": "Android", "ਇੰਟਰਨੈੱਟ": "internet", "ਲੈਪਟਾਪ": "laptop", "ਕੰਪਿਊਟਰ": "computer",
        "ਕੈਮਰਾ": "camera", "ਬੈਟਰੀ": "battery", "ਚਾਰਜਰ": "charger",
        "ਸੈਟਿੰਗ": "setting", "ਸੈਟਿੰਗਜ਼": "settings", "ਡਾਊਨਲੋਡ": "download", "ਇੰਸਟਾਲ": "install",
        "ਡਿਲੀਟ": "delete", "ਕੈਂਸਲ": "cancel", "ਕਨਫ਼ਰਮ": "confirm", "ਕਨਫਰਮ": "confirm",
        "ਪੇਮੈਂਟ": "payment", "ਅਕਾਊਂਟ": "account", "ਪਾਸਵਰਡ": "password", "ਨੰਬਰ": "number",
        "ਐਡਰੈੱਸ": "address", "ਐਡਰੈਸ": "address", "ਲੋਕੇਸ਼ਨ": "location", "ਆਰਡਰ": "order",
        "ਸ਼ਾਪਿੰਗ": "shopping", "ਆਨਲਾਈਨ": "online", "ਵੈੱਬਸਾਈਟ": "website", "ਈਮੇਲ": "email",
        "ਵੌਇਸ": "voice", "ਮਾਈਕ": "mic", "ਟਿਕਟ": "ticket", "ਹੋਟਲ": "hotel",
        "ਏਅਰਪੋਰਟ": "airport", "ਫਲਾਈਟ": "flight", "ਡਾਕਟਰ": "doctor", "ਕਾਲਜ": "college",
        "ਯੂਨੀਵਰਸਿਟੀ": "university", "ਪਾਰਟੀ": "party", "ਬਰਥਡੇ": "birthday",
        "ਪਰਫ਼ੈਕਟ": "perfect", "ਪਰਫੈਕਟ": "perfect", "ਆਸਮ": "awesome", "ਅਮੇਜ਼ਿੰਗ": "amazing",
        "ਨਾਈਸ": "nice", "ਕੂਲ": "cool", "ਗੁੱਡ": "good", "ਗ੍ਰੇਟ": "great", "ਬੈਸਟ": "best",
        "ਫਾਈਨ": "fine", "ਬਿਜ਼ੀ": "busy", "ਬਿਜੀ": "busy", "ਫ੍ਰੀ": "free", "ਫ਼੍ਰੀ": "free",
        "ਲੇਟ": "late", "ਫਾਸਟ": "fast", "ਈਜ਼ੀ": "easy", "ਈਜੀ": "easy", "ਸਿੰਪਲ": "simple",
        "ਕਲੀਅਰ": "clear", "ਸ਼ਿਓਰ": "sure", "ਰਾਈਟ": "right", "ਰੌਂਗ": "wrong", "ਮੇਬੀ": "maybe",
        "ਐਕਚੁਅਲੀ": "actually", "ਬੇਸਿਕਲੀ": "basically", "ਸੀਰੀਅਸਲੀ": "seriously",
        "ਐਗਜ਼ੈਕਟਲੀ": "exactly", "ਡੈਫੀਨੇਟਲੀ": "definitely",
        "ਇੰਪੋਰਟੈਂਟ": "important", "ਇੰਪੌਰਟੈਂਟ": "important", "ਡਿਫਰੈਂਟ": "different",
        "ਆਲਰੇਡੀ": "already", "ਰੈਡੀ": "ready", "ਚੈੱਕ": "check", "ਚੈਕ": "check",
        "ਸੈਂਡ": "send", "ਵਰਕ": "work", "ਵੀਕਐਂਡ": "weekend",
        "ਫ੍ਰੈਂਡ": "friend", "ਫ਼੍ਰੈਂਡ": "friend", "ਫੈਮਿਲੀ": "family", "ਫ਼ੈਮਿਲੀ": "family",
        "ਡਿਨਰ": "dinner", "ਲੰਚ": "lunch", "ਕੌਫ਼ੀ": "coffee", "ਮੂਵੀ": "movie",
        "ਮਿਊਜ਼ਿਕ": "music", "ਟ੍ਰੈਫਿਕ": "traffic", "ਡਰਾਈਵਿੰਗ": "driving",
        "ਜੌਬ": "job", "ਇੰਟਰਵਿਊ": "interview", "ਕੰਪਨੀ": "company", "ਮੈਨੇਜਰ": "manager",
        "ਟੀਮ": "team", "ਪਲਾਨ": "plan", "ਆਈਡੀਆ": "idea", "ਪ੍ਰਾਈਸ": "price",
        "ਬਿੱਲ": "bill", "ਬੈਂਕ": "bank", "ਬ੍ਰੋ": "bro", "ਹੈਲੋ": "hello", "ਬਾਏ": "bye",
        "ਯੈੱਸ": "yes", "ਯੈਸ": "yes", "ਸਪੈਸ਼ਲ": "special", "ਨਾਰਮਲ": "normal",
        "ਫਾਈਨਲ": "final", "ਲੋਕਲ": "local", "ਪਬਲਿਕ": "public", "ਪ੍ਰਾਈਵੇਟ": "private",
        "ਪਰਸਨਲ": "personal", "ਸਪੋਰਟ": "support", "ਫੀਡਬੈਕ": "feedback",
        "ਇੰਟਰੈਸਟਿੰਗ": "interesting", "ਐਕਸਾਈਟਡ": "excited", "ਹੈਪੀ": "happy",
        "ਕਨਫਿਊਜ਼": "confused", "ਸਰਪ੍ਰਾਈਜ਼": "surprise", "ਪ੍ਰਾਊਡ": "proud",
        "ਕੰਫਰਟੇਬਲ": "comfortable", "ਪੌਸੀਬਲ": "possible", "ਅਵੇਲੇਬਲ": "available",
        "ਟੈਸਟ": "test", "ਫਿਕਸ": "fix", "ਸ਼ੇਅਰ": "share", "ਸੇਵ": "save",
        "ਕਾਪੀ": "copy", "ਪੇਸਟ": "paste", "ਐਡਿਟ": "edit", "ਸਟਾਰਟ": "start",
        "ਸਟਾਪ": "stop", "ਸਟੌਪ": "stop", "ਵੇਟ": "wait", "ਹੈਲਪ": "help",
        "ਟਰਾਈ": "try", "ਟ੍ਰਾਈ": "try", "ਯੂਜ਼": "use", "ਯੂਜ": "use",
        "ਪਲੇ": "play", "ਰਨ": "run", "ਓਪਨ": "open", "ਕਲੋਜ਼": "close",
        "ਚੇਂਜ": "change", "ਮੂਵ": "move", "ਕਲੀਨ": "clean", "ਸਮਾਰਟ": "smart",
        "ਕੁਇੱਕ": "quick", "ਰਿਪਲਾਈ": "reply", "ਚੈਟ": "chat", "ਟੈਕਸਟ": "text",
        "ਇੰਗਲਿਸ਼": "English", "ਹਿੰਦੀ": "Hindi", "ਪਿੰਗਲਿਸ਼": "Pinglish",
    ]

    private static let normalizedLexicon: [String: String] = Dictionary(
        lexicon.map { (normalizeNukta($0.key), $0.value) },
        uniquingKeysWith: { first, _ in first }
    )

    private struct Unit {
        let text: String
        let isConsonant: Bool
        var vowel: String
        let explicitVowel: Bool
        var nasal: String = ""
        let geminated: Bool
        let hasVirama: Bool
    }

    static func containsGurmukhi(_ text: String) -> Bool {
        text.unicodeScalars.contains { s in
            (0x0A00...0x0A7F).contains(s.value) || s.value == 0x0964 || s.value == 0x0965
        }
    }

    static func convert(_ input: String) -> String {
        guard !input.isEmpty, containsGurmukhi(input) else { return input }

        let scalars = Array(input.unicodeScalars)
        var out = ""
        var i = 0

        while i < scalars.count {
            let v = scalars[i].value
            if v == 0x0964 || v == 0x0965 {
                out.append(".")
                i += 1
            } else if (0x0A66...0x0A6F).contains(v) {
                let digit = UnicodeScalar(0x30 + (v - 0x0A66))!
                out.append(Character(digit))
                i += 1
            } else if (0x0A00...0x0A7F).contains(v) {
                let start = i
                while i < scalars.count {
                    let cur = scalars[i].value
                    if (0x0A00...0x0A7F).contains(cur) && !(0x0A66...0x0A6F).contains(cur) {
                        i += 1
                    } else {
                        break
                    }
                }
                let token = String(String.UnicodeScalarView(scalars[start..<i]))
                out.append(convertWord(token))
            } else {
                out.unicodeScalars.append(scalars[i])
                i += 1
            }
        }
        return out
    }

    private static let romanizedEnglishFixes: [String: String] = [
        "imapraiss": "impress", "impraiss": "impress", "imapres": "impress", "impres": "impress", "imprais": "impress",
        "imapraissd": "impressed", "impraissd": "impressed", "imapresd": "impressed",
        "maisaij": "message", "maisej": "message", "mesej": "message",
        "praulablam": "problem", "problam": "problem", "praublam": "problem",
        "aupadet": "update", "apdet": "update",
        "kibord": "keyboard", "intarnait": "internet", "intarnet": "internet",
        "importaint": "important", "impaaurtaint": "important",
        "difraint": "different", "difrent": "different",
        "ekchuali": "actually", "aikchuali": "actually",
        "besikali": "basically", "siriasli": "seriously", "definetli": "definitely",
        "parfaikt": "perfect", "parfekt": "perfect", "amezing": "amazing",
        "raidi": "ready", "chaik": "check", "saind": "send",
        "fraind": "friend", "faimili": "family", "traifik": "traffic",
        "sarpraiz": "surprise", "kamfartebal": "comfortable", "avelebal": "available",
        "intaraisting": "interesting", "eksaited": "excited", "aiksaited": "excited",
        "kanfiuz": "confused", "kainsal": "cancel", "daunlod": "download",
        "saiting": "setting", "saitings": "settings", "saitingz": "settings",
    ]

    private static func normalizeNukta(_ word: String) -> String {
        word
            // Normalize decomposed Gurmukhi vowel carriers (e.g. ੲ + ਿ -> ਇ)
            .replacingOccurrences(of: "\u{0A72}\u{0A3F}", with: "\u{0A07}")
            .replacingOccurrences(of: "\u{0A72}\u{0A40}", with: "\u{0A08}")
            .replacingOccurrences(of: "\u{0A72}\u{0A47}", with: "\u{0A0F}")
            .replacingOccurrences(of: "\u{0A73}\u{0A41}", with: "\u{0A09}")
            .replacingOccurrences(of: "\u{0A73}\u{0A42}", with: "\u{0A0A}")
            .replacingOccurrences(of: "\u{0A73}\u{0A4B}", with: "\u{0A13}")
            .replacingOccurrences(of: "\u{0A05}\u{0A3E}", with: "\u{0A06}")
            .replacingOccurrences(of: "\u{0A05}\u{0A48}", with: "\u{0A10}")
            .replacingOccurrences(of: "\u{0A05}\u{0A4C}", with: "\u{0A14}")
            // Normalize decomposed nukta consonants
            .replacingOccurrences(of: "\u{0A38}\u{0A3C}", with: "\u{0A36}")
            .replacingOccurrences(of: "\u{0A16}\u{0A3C}", with: "\u{0A59}")
            .replacingOccurrences(of: "\u{0A17}\u{0A3C}", with: "\u{0A5A}")
            .replacingOccurrences(of: "\u{0A1C}\u{0A3C}", with: "\u{0A5B}")
            .replacingOccurrences(of: "\u{0A2B}\u{0A3C}", with: "\u{0A5E}")
            .replacingOccurrences(of: "\u{0A32}\u{0A3C}", with: "\u{0A33}")
    }

    private static func convertWord(_ rawWord: String) -> String {
        let word = normalizeNukta(rawWord)
        if let hit = normalizedLexicon[word] { return hit }

        let scalars = Array(word.unicodeScalars).map(\.value)
        var units: [Unit] = []
        var pendingGeminate = false
        var i = 0

        while i < scalars.count {
            let v = scalars[i]
            if v == addak {
                pendingGeminate = true
                i += 1
            } else if v == tippi || v == bindi || v == adakBindi {
                let nextVal = i + 1 < scalars.count ? scalars[i + 1] : 0
                let nasal = labials.contains(nextVal) ? "m" : "n"
                if !units.isEmpty {
                    units[units.count - 1].nasal = nasal
                }
                i += 1
            } else if let vowel = independentVowels[v] {
                units.append(Unit(text: "", isConsonant: false, vowel: vowel, explicitVowel: true, geminated: false, hasVirama: false))
                pendingGeminate = false
                i += 1
            } else if v == 0x0A72 || v == 0x0A73 {
                if i + 1 < scalars.count, let matra = matras[scalars[i + 1]] {
                    units.append(Unit(text: "", isConsonant: false, vowel: matra, explicitVowel: true, geminated: false, hasVirama: false))
                    i += 2
                } else {
                    i += 1
                }
                pendingGeminate = false
            } else if var cons = consonants[v] {
                var step = 1
                if i + 1 < scalars.count && scalars[i + 1] == nukta {
                    cons = nuktaMap[v] ?? cons
                    step = 2
                }
                let geminated = pendingGeminate
                pendingGeminate = false
                let rendered = geminated ? geminate(cons) : cons

                let afterIdx = i + step
                let afterVal = afterIdx < scalars.count ? scalars[afterIdx] : 0

                if afterVal == virama {
                    units.append(Unit(text: rendered, isConsonant: true, vowel: "", explicitVowel: false, geminated: geminated, hasVirama: true))
                    i = afterIdx + 1
                } else if let matra = matras[afterVal] {
                    units.append(Unit(text: rendered, isConsonant: true, vowel: matra, explicitVowel: true, geminated: geminated, hasVirama: false))
                    i = afterIdx + 1
                } else {
                    units.append(Unit(text: rendered, isConsonant: true, vowel: "a", explicitVowel: false, geminated: geminated, hasVirama: false))
                    i = afterIdx
                }
            } else {
                i += 1
            }
        }

        guard !units.isEmpty else { return word }

        // 1. Word-final inherent schwa deletion
        if units.count >= 2 {
            let lastIdx = units.count - 1
            if units[lastIdx].isConsonant && !units[lastIdx].explicitVowel && !units[lastIdx].hasVirama && units[lastIdx].vowel == "a" {
                units[lastIdx].vowel = ""
            }
        }

        // 2. Medial inherent schwa deletion (right-to-left)
        let firstVowelIdx = units.firstIndex(where: { !$0.vowel.isEmpty }) ?? 0
        if units.count >= 3 {
            for idx in stride(from: units.count - 2, through: 1, by: -1) {
                let cur = units[idx]
                let prev = units[idx - 1]
                let next = units[idx + 1]
                if cur.isConsonant &&
                    !cur.explicitVowel &&
                    !cur.hasVirama &&
                    !cur.geminated &&
                    cur.vowel == "a" &&
                    cur.nasal.isEmpty &&
                    idx > firstVowelIdx &&
                    !prev.vowel.isEmpty &&
                    !prev.hasVirama &&
                    (!next.vowel.isEmpty || next.hasVirama)
                {
                    units[idx].vowel = ""
                }
            }
        }

        let raw = units.map { "\($0.text)\($0.vowel)\($0.nasal)" }.joined()
        return romanizedEnglishFixes[raw] ?? raw
    }

    private static func geminate(_ cons: String) -> String {
        guard let first = cons.first else { return cons }
        if cons == "ch" { return "chch" }
        if cons == "chh" { return "chh" }
        return "\(first)\(cons)"
    }
}
