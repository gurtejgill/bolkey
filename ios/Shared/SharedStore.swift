import Foundation
import UIKit

enum KeyboardLayout: String, CaseIterable, Identifiable {
    case voiceFirst = "voice_first"
    case fullQwerty = "full_qwerty"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .voiceFirst: return "Voice-First"
        case .fullQwerty: return "Full QWERTY"
        }
    }
}

/// Shared state bridge between the BolKey host app and the BolKeyKeyboard extension.
/// Uses App Group UserDefaults when provisioned, and mirrors the latest dictation to
/// UIPasteboard as a zero-provisioning fallback.
enum SharedStore {
    static let appGroupId = "group.com.gurtejgill.bolkey.shared"

    private static let keyActiveMode = "bolkey_active_mode"
    private static let keyKeyboardLayout = "bolkey_keyboard_layout"
    private static let keyPendingText = "bolkey_pending_text"
    private static let keyPendingTimestamp = "bolkey_pending_ts"
    private static let keyVoiceCommands = "bolkey_voice_commands"
    private static let keyAutoSilence = "bolkey_auto_silence"
    private static let keyHaptics = "bolkey_haptics"
    private static let keyModelPrefix = "bolkey_model_for_"

    private static var defaults: UserDefaults {
        UserDefaults(suiteName: appGroupId) ?? .standard
    }

    static var activeMode: DictationMode {
        get { DictationMode(rawValue: defaults.string(forKey: keyActiveMode) ?? "") ?? .pinglish }
        set { defaults.set(newValue.rawValue, forKey: keyActiveMode) }
    }

    static var keyboardLayout: KeyboardLayout {
        get { KeyboardLayout(rawValue: defaults.string(forKey: keyKeyboardLayout) ?? "") ?? .voiceFirst }
        set { defaults.set(newValue.rawValue, forKey: keyKeyboardLayout) }
    }

    static var voiceCommandsEnabled: Bool {
        get { defaults.object(forKey: keyVoiceCommands) as? Bool ?? true }
        set { defaults.set(newValue, forKey: keyVoiceCommands) }
    }

    static var autoSilenceStop: Bool {
        get { defaults.object(forKey: keyAutoSilence) as? Bool ?? true }
        set { defaults.set(newValue, forKey: keyAutoSilence) }
    }

    static var hapticsEnabled: Bool {
        get { defaults.object(forKey: keyHaptics) as? Bool ?? true }
        set { defaults.set(newValue, forKey: keyHaptics) }
    }

    static func selectedModelId(for mode: DictationMode) -> String {
        defaults.string(forKey: "\(keyModelPrefix)\(mode.rawValue)") ?? mode.defaultModelId
    }

    static func setSelectedModelId(_ id: String, for mode: DictationMode) {
        defaults.set(id, forKey: "\(keyModelPrefix)\(mode.rawValue)")
    }

    static func publishDictation(_ text: String, mirrorToPasteboard: Bool = true) {
        defaults.set(text, forKey: keyPendingText)
        defaults.set(Date().timeIntervalSince1970, forKey: keyPendingTimestamp)
        if mirrorToPasteboard {
            UIPasteboard.general.string = text
        }
    }

    /// Consumes a fresh dictation (< 90s old) written by the host app into App Group for automatic insertion.
    static func consumeFreshAppGroupDictation(maxAgeSeconds: TimeInterval = 90) -> String? {
        guard let text = defaults.string(forKey: keyPendingText), !text.isEmpty else { return nil }
        let ts = defaults.double(forKey: keyPendingTimestamp)
        guard ts > 0, Date().timeIntervalSince1970 - ts <= maxAgeSeconds else { return nil }
        defaults.removeObject(forKey: keyPendingText)
        return text
    }

    static func consumePendingDictation() -> String? {
        if let text = defaults.string(forKey: keyPendingText), !text.isEmpty {
            defaults.removeObject(forKey: keyPendingText)
            return text
        }
        if let clip = UIPasteboard.general.string, !clip.isEmpty {
            return clip
        }
        return nil
    }

    static func peekPendingDictation() -> String? {
        if let text = defaults.string(forKey: keyPendingText), !text.isEmpty {
            return text
        }
        if let clip = UIPasteboard.general.string, !clip.isEmpty {
            return clip
        }
        return nil
    }
}
