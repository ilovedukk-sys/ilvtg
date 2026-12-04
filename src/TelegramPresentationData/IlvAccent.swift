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

// MARK: - Own colors (Settings → ilvtg → Appearance → Colors)

/// Themes with the user's colors laid over them, so a theme is not rebuilt every time the
/// presentation data is. Keyed by the theme they were made from and the colors' revision.
private final class IlvPaletteThemeCache: @unchecked Sendable {
    struct Entry {
        let source: PresentationTheme
        let revision: Int
        let result: PresentationTheme
    }
    let lock = NSLock()
    var entries: [Entry] = []
}
private let ilvPaletteThemeCache = IlvPaletteThemeCache()

private func ilvRecolorBubble(_ bubble: PresentationThemeBubbleColor, fill: UIColor) -> PresentationThemeBubbleColor {
    let highlighted = fill.withMultipliedBrightnessBy(0.88)
    return bubble.withUpdated(
        withWallpaper: bubble.withWallpaper.withUpdated(fill: [fill], highlightedFill: highlighted),
        withoutWallpaper: bubble.withoutWallpaper.withUpdated(fill: [fill], highlightedFill: highlighted)
    )
}

private func ilvRecolorMessages(_ colors: PresentationThemePartedColors, fill: UInt32?, text: UInt32?) -> PresentationThemePartedColors {
    if fill == nil && text == nil {
        return colors
    }
    let textColor = text.map { UIColor(rgb: $0) }
    return colors.withUpdated(
        bubble: fill.map { ilvRecolorBubble(colors.bubble, fill: UIColor(rgb: $0)) },
        primaryTextColor: textColor,
        secondaryTextColor: textColor?.withAlphaComponent(0.65),
        fileTitleColor: textColor,
        fileDescriptionColor: textColor?.withAlphaComponent(0.65),
        fileDurationColor: textColor?.withAlphaComponent(0.65)
    )
}

private func ilvMakePaletteTheme(_ theme: PresentationTheme) -> PresentationTheme {
    var result = theme
    if let accent = IlvPalette.color(.accent) {
        result = customizePresentationTheme(result, editing: false, accentColor: UIColor(rgb: accent), outgoingAccentColor: nil, backgroundColors: [], bubbleColors: [], animateBubbleColors: nil)
    }

    let outgoingFill = IlvPalette.color(.outgoingBubble)
    let outgoingText = IlvPalette.color(.outgoingText)
    let incomingFill = IlvPalette.color(.incomingBubble)
    let incomingText = IlvPalette.color(.incomingText)
    if outgoingFill != nil || outgoingText != nil || incomingFill != nil || incomingText != nil {
        let message = result.chat.message.withUpdated(
            incoming: ilvRecolorMessages(result.chat.message.incoming, fill: incomingFill, text: incomingText),
            outgoing: ilvRecolorMessages(result.chat.message.outgoing, fill: outgoingFill, text: outgoingText)
        )
        result = result.withUpdated(chat: result.chat.withUpdated(message: message))
    }

    let listBackground = IlvPalette.color(.listBackground).map { UIColor(rgb: $0) }
    let chatTitles = IlvPalette.color(.chatTitles).map { UIColor(rgb: $0) }
    if listBackground != nil || chatTitles != nil {
        let list = result.list.withUpdated(blocksBackgroundColor: listBackground, modalBlocksBackgroundColor: listBackground, plainBackgroundColor: listBackground, modalPlainBackgroundColor: listBackground)
        let chatList = result.chatList.withUpdated(backgroundColor: listBackground, titleColor: chatTitles)
        result = PresentationTheme(name: result.name, index: result.index, referenceTheme: result.referenceTheme, overallDarkAppearance: result.overallDarkAppearance, intro: result.intro, passcode: result.passcode, rootController: result.rootController, list: list, chatList: chatList, chat: result.chat, actionSheet: result.actionSheet, contextMenu: result.contextMenu, inAppNotification: result.inAppNotification, chart: result.chart, preview: result.preview)
    }
    return result
}

/// The theme with the user's colors; the theme itself when none are set.
func ilvPaletteTheme(_ theme: PresentationTheme) -> PresentationTheme {
    if IlvPalette.isEmpty {
        return theme
    }
    let revision = IlvPalette.revision
    let cache = ilvPaletteThemeCache
    cache.lock.lock()
    defer { cache.lock.unlock() }
    if let entry = cache.entries.first(where: { $0.revision == revision && ($0.source === theme || $0.result === theme) }) {
        return entry.result
    }
    let result = ilvMakePaletteTheme(theme)
    cache.entries.append(IlvPaletteThemeCache.Entry(source: theme, revision: revision, result: result))
    if cache.entries.count > 4 {
        cache.entries.removeFirst(cache.entries.count - 4)
    }
    return result
}

/// The chat background the user picked (a color or a two-color gradient) instead of the theme's.
func ilvPaletteWallpaper(_ wallpaper: TelegramWallpaper) -> TelegramWallpaper {
    guard let first = IlvPalette.color(.chatBackground) else {
        return wallpaper
    }
    if let second = IlvPalette.color(.chatBackgroundGradient) {
        return .gradient(TelegramWallpaper.Gradient(id: nil, colors: [first, second], settings: WallpaperSettings()))
    }
    return .color(first)
}
