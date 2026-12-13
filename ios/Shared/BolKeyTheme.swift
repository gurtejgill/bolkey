import SwiftUI
import UIKit

/// Claude-inspired warm editorial design system for BolKey (iOS):
/// Automatically adapts between Warm Parchment Light (#FAF9F5) and Warm Charcoal Dark (#191917),
/// paired with Terracotta Clay accent (#C15F3C / #D97757) and Apple's New York editorial serif.
enum BolKeyTheme {

    // MARK: - Dynamic UIKit colors (used by Keyboard Extension & SwiftUI bridge)

    static let uiBgPrimary = dynamic(light: 0xFAF9F5, dark: 0x191917)
    static let uiBgSurface = dynamic(light: 0xFFFFFF, dark: 0x232320)
    static let uiBgSubtle = dynamic(light: 0xF2EFE7, dark: 0x2B2A26)
    static let uiBorder = dynamic(light: 0xE5E1D6, dark: 0x363530)
    static let uiAccent = dynamic(light: 0xC15F3C, dark: 0xD97757)
    static let uiAccentSoft = dynamic(light: 0xF5E5DD, dark: 0x35241E)
    static let uiRecording = dynamic(light: 0xC94A4A, dark: 0xE05A5A)
    static let uiProcessing = dynamic(light: 0xB87D2B, dark: 0xD69A42)
    static let uiTextPrimary = dynamic(light: 0x1F1E1C, dark: 0xEEEDE8)
    static let uiTextSecondary = dynamic(light: 0x68645C, dark: 0xA8A49B)
    static let uiTextMuted = dynamic(light: 0x928D83, dark: 0x7D7970)
    static let uiKeyboardBg = dynamic(light: 0xECE9E0, dark: 0x191917)
    static let uiKeyChar = dynamic(light: 0xFFFFFF, dark: 0x2C2B27)
    static let uiKeyFunc = dynamic(light: 0xDDD9CE, dark: 0x21201D)

    // MARK: - SwiftUI colors

    static let bgPrimary = Color(uiColor: uiBgPrimary)
    static let bgSurface = Color(uiColor: uiBgSurface)
    static let bgSubtle = Color(uiColor: uiBgSubtle)
    static let border = Color(uiColor: uiBorder)
    static let accent = Color(uiColor: uiAccent)
    static let accentSoft = Color(uiColor: uiAccentSoft)
    static let recording = Color(uiColor: uiRecording)
    static let processing = Color(uiColor: uiProcessing)
    static let textPrimary = Color(uiColor: uiTextPrimary)
    static let textSecondary = Color(uiColor: uiTextSecondary)
    static let textMuted = Color(uiColor: uiTextMuted)

    // MARK: - Editorial Serif Typography (Claude-style New York serif + SF Pro pairing)

    static func serif(_ size: CGFloat, weight: Font.Weight = .regular) -> Font {
        .system(size: size, weight: weight, design: .serif)
    }

    static func uiSerif(_ size: CGFloat, weight: UIFont.Weight = .regular) -> UIFont {
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        if let desc = base.fontDescriptor.withDesign(.serif) {
            return UIFont(descriptor: desc, size: size)
        }
        return base
    }

    private static func dynamic(light: UInt32, dark: UInt32) -> UIColor {
        UIColor { traits in
            traits.userInterfaceStyle == .dark ? hex(dark) : hex(light)
        }
    }

    private static func hex(_ value: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((value >> 16) & 0xFF) / 255.0,
            green: CGFloat((value >> 8) & 0xFF) / 255.0,
            blue: CGFloat(value & 0xFF) / 255.0,
            alpha: 1.0
        )
    }
}
