// ilvtg — the accent color for the built-in themes (cherry by default).
// Copied into submodules/TelegramPresentationData/Sources/ by ci/prepare.py and applied in
// makePresentationTheme (edit "cherry-accent").

import Foundation
import UIKit
import Display
import TelegramCore
import TelegramUIPreferences

private let ilvDefaultBlueAccents: Set<UInt32> = [0x0088ff, 0x3e88f7, 0x007aff, 0x007ee5]

/// The accent color for a built-in theme: the color chosen in Settings → ilvtg → Appearance
/// (cherry by default) when no accent was chosen in Telegram or the default blue is in use, the
/// user's own Telegram accent otherwise.
func ilvAccentColor(_ accentColor: UIColor?, reference: PresentationBuiltinThemeReference) -> UIColor? {
    guard let colors = IlvAppearance.accentColors else {
        return accentColor
    }
    if let accentColor = accentColor, !ilvDefaultBlueAccents.contains(accentColor.rgb) {
        return accentColor
    }
    switch reference {
    case .night, .nightAccent, .neutralNight:
        return UIColor(rgb: colors.1)
    case .day, .dayClassic, .neutral:
        return UIColor(rgb: colors.0)
    }
}
