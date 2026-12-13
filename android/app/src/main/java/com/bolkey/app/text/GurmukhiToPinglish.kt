package com.bolkey.app.text

/**
 * Deterministic, zero-latency Eastern Punjabi (Gurmukhi -> casual Pinglish) transliterator.
 *
 * Designed to produce natural WhatsApp-style Roman Punjabi rather than academic diacritics:
 * - Preserves non-Gurmukhi (English, numbers, emojis, URLs) tokens untouched.
 * - Handles Gurmukhi-specific marks: addak (gemination), tippi/bindi (context-sensitive m/n),
 *   pairin halant conjuncts, nukta consonants, Gurmukhi digits, and danda punctuation.
 * - Applies Punjabi schwa deletion using syllable structure.
 * - Uses a curated everyday colloquial lexicon for high-frequency Punjabi words.
 */
object GurmukhiToPinglish {

    private val CONSONANTS: Map<Char, String> = mapOf(
        '\u0A15' to "k",   // ਕ
        '\u0A16' to "kh",  // ਖ
        '\u0A17' to "g",   // ਗ
        '\u0A18' to "gh",  // ਘ
        '\u0A19' to "ng",  // ਙ
        '\u0A1A' to "ch",  // ਚ
        '\u0A1B' to "chh", // ਛ
        '\u0A1C' to "j",   // ਜ
        '\u0A1D' to "jh",  // ਝ
        '\u0A1E' to "ny",  // ਞ
        '\u0A1F' to "t",   // ਟ
        '\u0A20' to "th",  // ਠ
        '\u0A21' to "d",   // ਡ
        '\u0A22' to "dh",  // ਢ
        '\u0A23' to "n",   // ਣ
        '\u0A24' to "t",   // ਤ
        '\u0A25' to "th",  // ਥ
        '\u0A26' to "d",   // ਦ
        '\u0A27' to "dh",  // ਧ
        '\u0A28' to "n",   // ਨ
        '\u0A2A' to "p",   // ਪ
        '\u0A2B' to "ph",  // ਫ
        '\u0A2C' to "b",   // ਬ
        '\u0A2D' to "bh",  // ਭ
        '\u0A2E' to "m",   // ਮ
        '\u0A2F' to "y",   // ਯ
        '\u0A30' to "r",   // ਰ
        '\u0A32' to "l",   // ਲ
        '\u0A33' to "l",   // ਲ਼
        '\u0A35' to "v",   // ਵ
        '\u0A36' to "sh",  // ਸ਼
        '\u0A38' to "s",   // ਸ
        '\u0A39' to "h",   // ਹ
        '\u0A59' to "kh",  // ਖ਼
        '\u0A5A' to "g",   // ਗ਼
        '\u0A5B' to "z",   // ਜ਼
        '\u0A5C' to "r",   // ੜ
        '\u0A5E' to "f",   // ਫ਼
    )

    private val NUKTA_MAP: Map<Char, String> = mapOf(
        '\u0A38' to "sh", // ਸ + ਼ -> ਸ਼
        '\u0A16' to "kh", // ਖ + ਼ -> ਖ਼
        '\u0A17' to "g",  // ਗ + ਼ -> ਗ਼
        '\u0A1C' to "z",  // ਜ + ਼ -> ਜ਼
        '\u0A2B' to "f",  // ਫ + ਼ -> ਫ਼
        '\u0A32' to "l",  // ਲ + ਼ -> ਲ਼
    )

    private val INDEPENDENT_VOWELS: Map<Char, String> = mapOf(
        '\u0A05' to "a",  // ਅ
        '\u0A06' to "aa", // ਆ
        '\u0A07' to "i",  // ਇ
        '\u0A08' to "i",  // ਈ
        '\u0A09' to "u",  // ਉ
        '\u0A0A' to "oo", // ਊ
        '\u0A0F' to "e",  // ਏ
        '\u0A10' to "ai", // ਐ
        '\u0A13' to "o",  // ਓ
        '\u0A14' to "au", // ਔ
    )

    private val MATRAS: Map<Char, String> = mapOf(
        '\u0A3E' to "a",  // ਾ kanna
        '\u0A3F' to "i",  // ਿ sihari
        '\u0A40' to "i",  // ੀ bihari
        '\u0A41' to "u",  // ੁ aunkar
        '\u0A42' to "oo", // ੂ dulankar
        '\u0A47' to "e",  // ੇ lavan
        '\u0A48' to "ai", // ੈ dulavan
        '\u0A4B' to "o",  // ੋ hora
        '\u0A4C' to "au", // ੌ kanaura
    )

    private val LABIALS = setOf('\u0A2A', '\u0A2B', '\u0A2C', '\u0A2D', '\u0A2E', '\u0A5E')

    private const val VIRAMA = '\u0A4D'
    private const val NUKTA = '\u0A3C'
    private const val ADDAK = '\u0A71'
    private const val TIPPI = '\u0A70'
    private const val BINDI = '\u0A02'
    private const val ADAK_BINDI = '\u0A01'

    /**
     * Curated everyday Eastern Punjabi WhatsApp/chat spellings for the most frequent words.
     * Keys are normalized (NFC + nukta-composed) Gurmukhi tokens.
     */
    private val LEXICON: Map<String, String> = mapOf(
        // Greetings & respectful terms
        "ਸਤਿ" to "sat",
        "ਸ੍ਰੀ" to "sri",
        "ਅਕਾਲ" to "akal",
        "ਵਾਹਿਗੁਰੂ" to "waheguru",
        "ਨਮਸਤੇ" to "namaste",
        "ਜੀ" to "ji",
        "ਹਾਂਜੀ" to "haanji",
        "ਸ਼ੁਕਰੀਆ" to "shukriya",
        "ਧੰਨਵਾਦ" to "dhanvaad",
        "ਮੁਬਾਰਕ" to "mubarak",
        // Pronouns
        "ਮੈਂ" to "main",
        "ਤੂੰ" to "tu",
        "ਤੁਸੀਂ" to "tusi",
        "ਅਸੀਂ" to "asi",
        "ਉਹ" to "oh",
        "ਇਹ" to "eh",
        "ਆਪਾਂ" to "aapa",
        "ਮੈਨੂੰ" to "mainu",
        "ਤੈਨੂੰ" to "tainu",
        "ਤੁਹਾਨੂੰ" to "tuhanu",
        "ਸਾਨੂੰ" to "sanu",
        "ਉਹਨੂੰ" to "ohnu",
        "ਇਹਨੂੰ" to "ehnu",
        "ਮੇਰਾ" to "mera",
        "ਮੇਰੀ" to "meri",
        "ਮੇਰੇ" to "mere",
        "ਤੇਰਾ" to "tera",
        "ਤੇਰੀ" to "teri",
        "ਤੇਰੇ" to "tere",
        "ਸਾਡਾ" to "sada",
        "ਸਾਡੀ" to "sadi",
        "ਸਾਡੇ" to "sade",
        "ਤੁਹਾਡਾ" to "tuhada",
        "ਤੁਹਾਡੀ" to "tuhadi",
        "ਤੁਹਾਡੇ" to "tuhade",
        "ਉਹਦਾ" to "ohda",
        "ਉਹਦੀ" to "ohdi",
        "ਆਪਣਾ" to "apna",
        "ਆਪਣੀ" to "apni",
        "ਆਪਣੇ" to "apne",
        // Auxiliaries & postpositions
        "ਹੈ" to "hai",
        "ਹਾਂ" to "haan",
        "ਹੋ" to "ho",
        "ਹਨ" to "han",
        "ਸੀ" to "si",
        "ਸਨ" to "san",
        "ਆ" to "aa",
        "ਏ" to "ae",
        "ਨੇ" to "ne",
        "ਨੂੰ" to "nu",
        "ਵਿੱਚ" to "vich",
        "ਵਿਚ" to "vich",
        "ਤੋਂ" to "ton",
        "ਨਾਲ" to "naal",
        "ਲਈ" to "layi",
        "ਤੇ" to "te",
        "ਦਾ" to "da",
        "ਦੀ" to "di",
        "ਦੇ" to "de",
        "ਦੀਆਂ" to "diyan",
        "ਕੋਲ" to "kol",
        "ਉੱਤੇ" to "utte",
        "ਥੱਲੇ" to "thalle",
        "ਅੰਦਰ" to "andar",
        "ਬਾਹਰ" to "bahar",
        "ਕੋਈ" to "koi",
        "ਕੁਝ" to "kujh",
        "ਸਭ" to "sabh",
        "ਸਾਰੇ" to "saare",
        // Questions & common adverbs
        "ਕੀ" to "ki",
        "ਕਿਵੇਂ" to "kivein",
        "ਕਿਉਂ" to "kyun",
        "ਕਿਉਂਕਿ" to "kyunki",
        "ਕਿੱਥੇ" to "kithe",
        "ਕਦੋਂ" to "kadon",
        "ਕੌਣ" to "kaun",
        "ਕਿਹੜਾ" to "kehda",
        "ਕਿਹੜੀ" to "kehdi",
        "ਨਹੀਂ" to "nahi",
        "ਨਾ" to "na",
        "ਹਾਲ" to "haal",
        "ਠੀਕ" to "theek",
        "ਵਧੀਆ" to "vadia",
        "ਬਹੁਤ" to "bahut",
        "ਥੋੜ੍ਹਾ" to "thoda",
        "ਥੋੜਾ" to "thoda",
        "ਜ਼ਿਆਦਾ" to "zyada",
        "ਘੱਟ" to "ghatt",
        "ਜ਼ਰੂਰ" to "zaroor",
        "ਬਿਲਕੁਲ" to "bilkul",
        "ਸ਼ਾਇਦ" to "shayad",
        "ਪਤਾ" to "pata",
        "ਅੱਛਾ" to "achha",
        // Time words
        "ਅੱਜ" to "ajj",
        "ਕੱਲ੍ਹ" to "kal",
        "ਕੱਲ" to "kal",
        "ਪਰਸੋਂ" to "parson",
        "ਹੁਣ" to "hun",
        "ਫੇਰ" to "fer",
        "ਫਿਰ" to "fir",
        "ਪਹਿਲਾਂ" to "pehlan",
        "ਬਾਅਦ" to "baad",
        "ਵੇਲੇ" to "vele",
        "ਸਵੇਰੇ" to "savere",
        "ਦੁਪਹਿਰ" to "dupehar",
        "ਸ਼ਾਮ" to "shaam",
        "ਰਾਤ" to "raat",
        "ਟਾਈਮ" to "time",
        // Common verbs
        "ਰਿਹਾ" to "reha",
        "ਰਹੀ" to "rahi",
        "ਰਹੇ" to "rahe",
        "ਕਿਹਾ" to "keha",
        "ਗਿਆ" to "gya",
        "ਗਈ" to "gayi",
        "ਗਏ" to "gaye",
        "ਆਇਆ" to "aaya",
        "ਆਈ" to "aayi",
        "ਆਏ" to "aaye",
        "ਹੋਇਆ" to "hoya",
        "ਹੋਈ" to "hoyi",
        "ਹੋਏ" to "hoye",
        "ਕੀਤਾ" to "kita",
        "ਕੀਤੀ" to "kiti",
        "ਕੀਤੇ" to "kite",
        "ਕਰਨਾ" to "karna",
        "ਜਾਣਾ" to "jana",
        "ਆਉਣਾ" to "auna",
        "ਖਾਣਾ" to "khana",
        "ਪੀਣਾ" to "peena",
        "ਸੌਣਾ" to "sauna",
        "ਵੇਖਣਾ" to "vekhna",
        "ਦੇਖਣਾ" to "dekhna",
        "ਦੱਸ" to "dass",
        "ਦੱਸੋ" to "dasso",
        "ਸੁਣੋ" to "suno",
        "ਚੱਲ" to "chall",
        "ਚਲੋ" to "chalo",
        "ਆਜਾ" to "aaja",
        "ਆਜੋ" to "aajo",
        "ਬਹਿ" to "beh",
        "ਰੁਕ" to "ruk",
        "ਲੱਗਦਾ" to "lagda",
        "ਲੱਗਣਗੇ" to "lagange",
        "ਚਾਹੀਦਾ" to "chahida",
        "ਸਕਦਾ" to "sakda",
        "ਸਕਦੇ" to "sakde",
        "ਸਕਦੀ" to "sakdi",
        // Everyday nouns
        "ਪੰਜਾਬ" to "punjab",
        "ਪੰਜਾਬੀ" to "punjabi",
        "ਘਰ" to "ghar",
        "ਪਿੰਡ" to "pind",
        "ਸ਼ਹਿਰ" to "shehar",
        "ਯਾਰ" to "yaar",
        "ਵੀਰ" to "veer",
        "ਵੀਰੇ" to "veere",
        "ਭਾਜੀ" to "bhaji",
        "ਭੈਣ" to "bhen",
        "ਮੰਮੀ" to "mummy",
        "ਪਾਪਾ" to "papa",
        "ਬੇਬੇ" to "bebe",
        "ਬਾਪੂ" to "bapu",
        "ਕੰਮ" to "kamm",
        "ਗੱਲ" to "gall",
        "ਗੱਲਾਂ" to "gallan",
        "ਪਾਣੀ" to "paani",
        "ਚਾਹ" to "chaa",
        "ਰੋਟੀ" to "roti",
        "ਪੈਸੇ" to "paise",
        "ਗੱਡੀ" to "gaddi",
        "ਫੋਨ" to "phone",
        "ਫ਼ੋਨ" to "phone",
        "ਸਕੂਲ" to "school",
        "ਦਫ਼ਤਰ" to "daftar",
        "ਪਿਆਰ" to "pyaar",
        "ਦਿਲ" to "dil",
        "ਕੁੜੀ" to "kudi",
        "ਮੁੰਡਾ" to "munda",
        "ਵੱਡਾ" to "vadda",
        "ਛੋਟਾ" to "chhota",
        "ਪੱਕਾ" to "pakka",
        // Everyday English loanwords spoken in Punjabi (preserves standard English spelling)
        "ਇਮਪ੍ਰੈੱਸ" to "impress", "ਇਮਪ੍ਰੈਸ" to "impress", "ਇੰਪ੍ਰੈੱਸ" to "impress", "ਇੰਪ੍ਰੈਸ" to "impress",
        "ਇਮਪ੍ਰੈੱਸਡ" to "impressed", "ਇੰਪ੍ਰੈੱਸਡ" to "impressed",
        "ਮੈਸੇਜ" to "message", "ਆਫ਼ਿਸ" to "office", "ਆਫਿਸ" to "office", "ਮੀਟਿੰਗ" to "meeting",
        "ਕਾਲ" to "call", "ਪਲੀਜ਼" to "please", "ਪਲੀਜ" to "please", "ਸੌਰੀ" to "sorry", "ਸੋਰੀ" to "sorry",
        "ਥੈਂਕਸ" to "thanks", "ਓਕੇ" to "okay", "ਪ੍ਰੌਬਲਮ" to "problem", "ਪ੍ਰੋਬਲਮ" to "problem",
        "ਪ੍ਰੋਜੈਕਟ" to "project", "ਅਪਡੇਟ" to "update", "ਐਪ" to "app", "ਕੀਬੋਰਡ" to "keyboard",
        "ਵੀਡੀਓ" to "video", "ਫ਼ੋਟੋ" to "photo", "ਫੋਟੋ" to "photo", "ਗੂਗਲ" to "Google",
        "ਵਟਸਐਪ" to "WhatsApp", "ਵੱਟਸਐਪ" to "WhatsApp", "ਆਈਫ਼ੋਨ" to "iPhone", "ਆਈਫੋਨ" to "iPhone",
        "ਐਂਡਰਾਇਡ" to "Android", "ਇੰਟਰਨੈੱਟ" to "internet", "ਲੈਪਟਾਪ" to "laptop", "ਕੰਪਿਊਟਰ" to "computer",
        "ਕੈਮਰਾ" to "camera", "ਬੈਟਰੀ" to "battery", "ਚਾਰਜਰ" to "charger",
        "ਸੈਟਿੰਗ" to "setting", "ਸੈਟਿੰਗਜ਼" to "settings", "ਡਾਊਨਲੋਡ" to "download", "ਇੰਸਟਾਲ" to "install",
        "ਡਿਲੀਟ" to "delete", "ਕੈਂਸਲ" to "cancel", "ਕਨਫ਼ਰਮ" to "confirm", "ਕਨਫਰਮ" to "confirm",
        "ਪੇਮੈਂਟ" to "payment", "ਅਕਾਊਂਟ" to "account", "ਪਾਸਵਰਡ" to "password", "ਨੰਬਰ" to "number",
        "ਐਡਰੈੱਸ" to "address", "ਐਡਰੈਸ" to "address", "ਲੋਕੇਸ਼ਨ" to "location", "ਆਰਡਰ" to "order",
        "ਸ਼ਾਪਿੰਗ" to "shopping", "ਆਨਲਾਈਨ" to "online", "ਵੈੱਬਸਾਈਟ" to "website", "ਈਮੇਲ" to "email",
        "ਵੌਇਸ" to "voice", "ਮਾਈਕ" to "mic", "ਟਿਕਟ" to "ticket", "ਹੋਟਲ" to "hotel",
        "ਏਅਰਪੋਰਟ" to "airport", "ਫਲਾਈਟ" to "flight", "ਡਾਕਟਰ" to "doctor", "ਕਾਲਜ" to "college",
        "ਯੂਨੀਵਰਸਿਟੀ" to "university", "ਪਾਰਟੀ" to "party", "ਬਰਥਡੇ" to "birthday",
        "ਪਰਫ਼ੈਕਟ" to "perfect", "ਪਰਫੈਕਟ" to "perfect", "ਆਸਮ" to "awesome", "ਅਮੇਜ਼ਿੰਗ" to "amazing",
        "ਨਾਈਸ" to "nice", "ਕੂਲ" to "cool", "ਗੁੱਡ" to "good", "ਗ੍ਰੇਟ" to "great", "ਬੈਸਟ" to "best",
        "ਫਾਈਨ" to "fine", "ਬਿਜ਼ੀ" to "busy", "ਬਿਜੀ" to "busy", "ਫ੍ਰੀ" to "free", "ਫ਼੍ਰੀ" to "free",
        "ਲੇਟ" to "late", "ਫਾਸਟ" to "fast", "ਈਜ਼ੀ" to "easy", "ਈਜੀ" to "easy", "ਸਿੰਪਲ" to "simple",
        "ਕਲੀਅਰ" to "clear", "ਸ਼ਿਓਰ" to "sure", "ਰਾਈਟ" to "right", "ਰੌਂਗ" to "wrong", "ਮੇਬੀ" to "maybe",
        "ਐਕਚੁਅਲੀ" to "actually", "ਬੇਸਿਕਲੀ" to "basically", "ਸੀਰੀਅਸਲੀ" to "seriously",
        "ਐਗਜ਼ੈਕਟਲੀ" to "exactly", "ਡੈਫੀਨੇਟਲੀ" to "definitely",
        "ਇੰਪੋਰਟੈਂਟ" to "important", "ਇੰਪੌਰਟੈਂਟ" to "important", "ਡਿਫਰੈਂਟ" to "different",
        "ਆਲਰੇਡੀ" to "already", "ਰੈਡੀ" to "ready", "ਚੈੱਕ" to "check", "ਚੈਕ" to "check",
        "ਸੈਂਡ" to "send", "ਵਰਕ" to "work", "ਵੀਕਐਂਡ" to "weekend",
        "ਫ੍ਰੈਂਡ" to "friend", "ਫ਼੍ਰੈਂਡ" to "friend", "ਫੈਮਿਲੀ" to "family", "ਫ਼ੈਮਿਲੀ" to "family",
        "ਡਿਨਰ" to "dinner", "ਲੰਚ" to "lunch", "ਕੌਫ਼ੀ" to "coffee", "ਮੂਵੀ" to "movie",
        "ਮਿਊਜ਼ਿਕ" to "music", "ਟ੍ਰੈਫਿਕ" to "traffic", "ਡਰਾਈਵਿੰਗ" to "driving",
        "ਜੌਬ" to "job", "ਇੰਟਰਵਿਊ" to "interview", "ਕੰਪਨੀ" to "company", "ਮੈਨੇਜਰ" to "manager",
        "ਟੀਮ" to "team", "ਪਲਾਨ" to "plan", "ਆਈਡੀਆ" to "idea", "ਪ੍ਰਾਈਸ" to "price",
        "ਬਿੱਲ" to "bill", "ਬੈਂਕ" to "bank", "ਬ੍ਰੋ" to "bro", "ਹੈਲੋ" to "hello", "ਬਾਏ" to "bye",
        "ਯੈੱਸ" to "yes", "ਯੈਸ" to "yes", "ਸਪੈਸ਼ਲ" to "special", "ਨਾਰਮਲ" to "normal",
        "ਫਾਈਨਲ" to "final", "ਲੋਕਲ" to "local", "ਪਬਲਿਕ" to "public", "ਪ੍ਰਾਈਵੇਟ" to "private",
        "ਪਰਸਨਲ" to "personal", "ਸਪੋਰਟ" to "support", "ਫੀਡਬੈਕ" to "feedback",
        "ਇੰਟਰੈਸਟਿੰਗ" to "interesting", "ਐਕਸਾਈਟਡ" to "excited", "ਹੈਪੀ" to "happy",
        "ਕਨਫਿਊਜ਼" to "confused", "ਸਰਪ੍ਰਾਈਜ਼" to "surprise", "ਪ੍ਰਾਊਡ" to "proud",
        "ਕੰਫਰਟੇਬਲ" to "comfortable", "ਪੌਸੀਬਲ" to "possible", "ਅਵੇਲੇਬਲ" to "available",
        "ਟੈਸਟ" to "test", "ਫਿਕਸ" to "fix", "ਸ਼ੇਅਰ" to "share", "ਸੇਵ" to "save",
        "ਕਾਪੀ" to "copy", "ਪੇਸਟ" to "paste", "ਐਡਿਟ" to "edit", "ਸਟਾਰਟ" to "start",
        "ਸਟਾਪ" to "stop", "ਸਟੌਪ" to "stop", "ਵੇਟ" to "wait", "ਹੈਲਪ" to "help",
        "ਟਰਾਈ" to "try", "ਟ੍ਰਾਈ" to "try", "ਯੂਜ਼" to "use", "ਯੂਜ" to "use",
        "ਪਲੇ" to "play", "ਰਨ" to "run", "ਓਪਨ" to "open", "ਕਲੋਜ਼" to "close",
        "ਚੇਂਜ" to "change", "ਮੂਵ" to "move", "ਕਲੀਨ" to "clean", "ਸਮਾਰਟ" to "smart",
        "ਕੁਇੱਕ" to "quick", "ਰਿਪਲਾਈ" to "reply", "ਚੈਟ" to "chat", "ਟੈਕਸਟ" to "text",
        "ਇੰਗਲਿਸ਼" to "English", "ਹਿੰਦੀ" to "Hindi", "ਪਿੰਗਲਿਸ਼" to "Pinglish",
    ).mapKeys { normalizeNukta(it.key) }

    private data class Unit(
        val text: String,
        val isConsonant: Boolean,
        var vowel: String,
        val explicitVowel: Boolean,
        var nasal: String = "",
        val geminated: Boolean = false,
        val rawConsonant: Char = '\u0000',
        val hasVirama: Boolean = false,
    )

    fun containsGurmukhi(text: String): Boolean =
        text.any { isGurmukhiChar(it) || it == '\u0964' || it == '\u0965' }

    private fun isGurmukhiChar(ch: Char): Boolean = ch in '\u0A00'..'\u0A7F'

    /**
     * Converts mixed Gurmukhi + English text into casual Pinglish while preserving
     * Latin words, ASCII digits, punctuation, whitespace, and emojis untouched.
     */
    fun convert(input: String): String {
        if (input.isEmpty() || !containsGurmukhi(input)) return input

        val out = StringBuilder(input.length)
        var i = 0
        while (i < input.length) {
            val ch = input[i]
            when {
                ch == '\u0964' || ch == '\u0965' -> {
                    out.append('.')
                    i++
                }
                ch in '\u0A66'..'\u0A6F' -> {
                    out.append(('0'.code + (ch.code - 0x0A66)).toChar())
                    i++
                }
                isGurmukhiChar(ch) -> {
                    val start = i
                    while (i < input.length && isGurmukhiChar(input[i]) && input[i] !in '\u0A66'..'\u0A6F') {
                        i++
                    }
                    val token = input.substring(start, i)
                    out.append(convertWord(token))
                }
                else -> {
                    out.append(ch)
                    i++
                }
            }
        }
        return out.toString()
    }

    private val ROMANIZED_ENGLISH_FIXES: Map<String, String> = mapOf(
        "imapraiss" to "impress", "impraiss" to "impress", "imapres" to "impress", "impres" to "impress", "imprais" to "impress",
        "imapraissd" to "impressed", "impraissd" to "impressed", "imapresd" to "impressed",
        "maisaij" to "message", "maisej" to "message", "mesej" to "message",
        "praulablam" to "problem", "problam" to "problem", "praublam" to "problem",
        "aupadet" to "update", "apdet" to "update",
        "kibord" to "keyboard", "intarnait" to "internet", "intarnet" to "internet",
        "importaint" to "important", "impaaurtaint" to "important",
        "difraint" to "different", "difrent" to "different",
        "ekchuali" to "actually", "aikchuali" to "actually",
        "besikali" to "basically", "siriasli" to "seriously", "definetli" to "definitely",
        "parfaikt" to "perfect", "parfekt" to "perfect", "amezing" to "amazing",
        "raidi" to "ready", "chaik" to "check", "saind" to "send",
        "fraind" to "friend", "faimili" to "family", "traifik" to "traffic",
        "sarpraiz" to "surprise", "kamfartebal" to "comfortable", "avelebal" to "available",
        "intaraisting" to "interesting", "eksaited" to "excited", "aiksaited" to "excited",
        "kanfiuz" to "confused", "kainsal" to "cancel", "daunlod" to "download",
        "saiting" to "setting", "saitings" to "settings", "saitingz" to "settings",
    )

    private fun normalizeNukta(word: String): String =
        word
            .replace("\u0A72\u0A3F", "\u0A07") // ੲ + ਿ -> ਇ
            .replace("\u0A72\u0A40", "\u0A08") // ੲ + ੀ -> ਈ
            .replace("\u0A72\u0A47", "\u0A0F") // ੲ + ੇ -> ਏ
            .replace("\u0A73\u0A41", "\u0A09") // ੳ + ੁ -> ਉ
            .replace("\u0A73\u0A42", "\u0A0A") // ੳ + ੂ -> ਊ
            .replace("\u0A73\u0A4B", "\u0A13") // ੳ + ੋ -> ਓ
            .replace("\u0A05\u0A3E", "\u0A06") // ਅ + ਾ -> ਆ
            .replace("\u0A05\u0A48", "\u0A10") // ਅ + ੈ -> ਐ
            .replace("\u0A05\u0A4C", "\u0A14") // ਅ + ੌ -> ਔ
            .replace("\u0A38\u0A3C", "\u0A36") // ਸ਼
            .replace("\u0A16\u0A3C", "\u0A59") // ਖ਼
            .replace("\u0A17\u0A3C", "\u0A5A") // ਗ਼
            .replace("\u0A1C\u0A3C", "\u0A5B") // ਜ਼
            .replace("\u0A2B\u0A3C", "\u0A5E") // ਫ਼
            .replace("\u0A32\u0A3C", "\u0A33") // ਲ਼

    private fun convertWord(rawWord: String): String {
        val word = normalizeNukta(rawWord)
        LEXICON[word]?.let { return it }

        val units = mutableListOf<Unit>()
        var pendingGeminate = false
        var i = 0

        while (i < word.length) {
            val ch = word[i]
            when {
                ch == ADDAK -> {
                    pendingGeminate = true
                    i++
                }
                ch == TIPPI || ch == BINDI || ch == ADAK_BINDI -> {
                    val nextChar = word.getOrNull(i + 1)
                    val nasalChar = if (nextChar != null && nextChar in LABIALS) "m" else "n"
                    if (units.isNotEmpty()) {
                        units[units.lastIndex].nasal = nasalChar
                    }
                    i++
                }
                ch in INDEPENDENT_VOWELS -> {
                    val v = INDEPENDENT_VOWELS[ch]!!
                    units.add(
                        Unit(
                            text = "",
                            isConsonant = false,
                            vowel = v,
                            explicitVowel = true,
                        )
                    )
                    pendingGeminate = false
                    i++
                }
                ch == '\u0A72' || ch == '\u0A73' -> {
                    // Vowel bearers ੲ / ੳ followed by matra
                    val next = word.getOrNull(i + 1)
                    val matra = if (next != null) MATRAS[next] else null
                    if (matra != null) {
                        units.add(Unit("", false, matra, true))
                        i += 2
                    } else {
                        i++
                    }
                    pendingGeminate = false
                }
                ch in CONSONANTS -> {
                    var cons = CONSONANTS[ch]!!
                    var step = 1
                    if (i + 1 < word.length && word[i + 1] == NUKTA) {
                        cons = NUKTA_MAP[ch] ?: cons
                        step = 2
                    }
                    val geminated = pendingGeminate
                    pendingGeminate = false

                    val renderedCons = if (geminated) geminate(cons) else cons

                    val afterIdx = i + step
                    val afterChar = word.getOrNull(afterIdx)

                    if (afterChar == VIRAMA) {
                        units.add(
                            Unit(
                                text = renderedCons,
                                isConsonant = true,
                                vowel = "",
                                explicitVowel = false,
                                geminated = geminated,
                                rawConsonant = ch,
                                hasVirama = true,
                            )
                        )
                        i = afterIdx + 1
                    } else if (afterChar != null && afterChar in MATRAS) {
                        val matraVowel = MATRAS[afterChar]!!
                        units.add(
                            Unit(
                                text = renderedCons,
                                isConsonant = true,
                                vowel = matraVowel,
                                explicitVowel = true,
                                geminated = geminated,
                                rawConsonant = ch,
                            )
                        )
                        i = afterIdx + 1
                    } else {
                        units.add(
                            Unit(
                                text = renderedCons,
                                isConsonant = true,
                                vowel = "a",
                                explicitVowel = false,
                                geminated = geminated,
                                rawConsonant = ch,
                            )
                        )
                        i = afterIdx
                    }
                }
                else -> {
                    i++
                }
            }
        }

        if (units.isEmpty()) return word

        // 1. Word-final inherent schwa deletion (e.g. ਘਰ -> ghar, ਦਿਨ -> din)
        if (units.size >= 2) {
            val last = units.last()
            if (last.isConsonant && !last.explicitVowel && !last.hasVirama && last.vowel == "a") {
                last.vowel = ""
            }
        }

        // 2. Medial inherent schwa deletion (right-to-left)
        // Drop inherent 'a' on a consonant when surrounded by vocalic syllables,
        // never dropping the first syllable's vowel or breaking a consonant cluster.
        val firstVowelIdx = units.indexOfFirst { it.vowel.isNotEmpty() }
        for (idx in units.size - 2 downTo 1) {
            val cur = units[idx]
            val prev = units[idx - 1]
            val next = units[idx + 1]
            if (cur.isConsonant &&
                !cur.explicitVowel &&
                !cur.hasVirama &&
                !cur.geminated &&
                cur.vowel == "a" &&
                cur.nasal.isEmpty() &&
                idx > firstVowelIdx &&
                prev.vowel.isNotEmpty() &&
                !prev.hasVirama &&
                (next.vowel.isNotEmpty() || next.hasVirama)
            ) {
                cur.vowel = ""
            }
        }

        val sb = StringBuilder()
        for (u in units) {
            sb.append(u.text)
            sb.append(u.vowel)
            sb.append(u.nasal)
        }
        val raw = sb.toString()
        return ROMANIZED_ENGLISH_FIXES[raw] ?: raw
    }

    private fun geminate(cons: String): String = when {
        cons.isEmpty() -> cons
        cons == "ch" -> "chch"
        cons == "chh" -> "chh"
        cons.length >= 2 && cons.endsWith("h") -> cons.first() + cons
        else -> cons.first() + cons
    }
}
