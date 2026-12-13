import SwiftUI

/// Iridescent-derived identity, independent of Metal and the special-purpose materials.
/// Shared by Theme and native controls; material palettes remain independent.
enum CoreColors {
    static let primary = adaptive(0x454961, 0xC9C8DE)
    static let secondary = adaptive(0x656B91, 0xA8AEC8)
    static let tertiary = adaptive(0x5E7C8C, 0x8AABBA)
    static let accent = adaptive(0x3F5C6B, 0x9BB8C6)
    static let canvas = adaptive(0xF4F4F2, 0x18191B)
    static let surface = adaptive(0xFCFCFA, 0x202124)
    static let raised = adaptive(0xECECEA, 0x292B2E)
    static let text = adaptive(0x292C30, 0xEBECEE)
    static let textSecondary = adaptive(0x5B6065, 0xB4B9BD)
    static let border = adaptive(0xCED0D0, 0x46494E)
    static let nativeSelectionSurface = adaptive(0xDCE1E3, 0x343A3D)
    static let nativeSelectionBorder = adaptive(0x929DA3, 0x748189)
    static let selectedSurface = adaptive(0xE4EBEE, 0x2C383E)
    static let selectedText = adaptive(0x24343C, 0xE4EEF2)
    static let focusRing = adaptive(0x5E7C8C, 0x8AABBA)
    static let disabledText = adaptive(0x777B8C, 0x818599)

    /// Source swatches are references, never semantic success/warning/error mappings.
    static let identityPalette: [UInt32] = [
        0x454961, 0x656B91, 0x7869A5, 0xA39AC8,
        0x839EAE, 0xA4B9A5, 0xD0CDA5, 0xD0C8D6
    ]

    private static func adaptive(_ light: UInt32, _ dark: UInt32) -> Color {
        Color(light: light, dark: dark)
    }
}
