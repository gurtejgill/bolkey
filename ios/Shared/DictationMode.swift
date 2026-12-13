import Foundation

enum DictationMode: String, CaseIterable, Identifiable, Codable {
    case pinglish = "pinglish"
    case punjabiGurmukhi = "punjabi_gurmukhi"
    case hinglish = "hinglish"
    case english = "english"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .pinglish: return "Pinglish"
        case .punjabiGurmukhi: return "ਪੰਜਾਬੀ"
        case .hinglish: return "Hinglish"
        case .english: return "EN"
        }
    }

    var displayName: String {
        switch self {
        case .pinglish: return "Punjabi · Pinglish (Roman)"
        case .punjabiGurmukhi: return "Punjabi · Gurmukhi"
        case .hinglish: return "Hinglish (Roman Hindi)"
        case .english: return "English"
        }
    }

    var defaultModelId: String {
        switch self {
        case .pinglish, .punjabiGurmukhi: return "punjabi-indicconformer"
        case .hinglish: return "hinglish-swift"
        case .english: return "english-nemo"
        }
    }

    var whisperLanguage: String {
        switch self {
        case .pinglish, .punjabiGurmukhi: return "pa"
        case .hinglish: return "hi"
        case .english: return "en"
        }
    }
}
