// ilvtg — your own colors on top of any theme (Settings → ilvtg → Appearance → Colors).
// Copied into submodules/TelegramCore/Sources/Ilv/ by ci/prepare.py. The colors are stored here;
// TelegramPresentationData lays them over the theme (IlvAccent.swift, edits "palette-*").
// Nothing leaves the device.

import Foundation
import SwiftSignalKit

/// What can be recolored.
public enum IlvPaletteElement: String, CaseIterable {
    /// Buttons, links, switches, the selected tab.
    case accent
    case outgoingBubble
    case outgoingText
    case incomingBubble
    case incomingText
    /// The chat background; with `chatBackgroundGradient` a two-color gradient.
    case chatBackground
    case chatBackgroundGradient
    /// Settings and other lists.
    case listBackground
    /// Chat names in the chat list.
    case chatTitles
}

/// A ready-made set of colors. Elements it leaves out keep the theme's colors.
public struct IlvPalettePreset {
    public let id: String
    public let titleRu: String
    public let titleEn: String
    public let colors: [IlvPaletteElement: UInt32]
}

public enum IlvPalette {
    private static let prefix = "ilvtg.palette."
    private static let perAccountKey = "ilvtg.palette.perAccount"
    private static let lastAccountKey = "ilvtg.palette.lastAccount"

    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var revision = 0
        var activeAccount: String?
        var loadedActiveAccount = false
    }
    private static let state = State()
    private static let revisionPromise = ValuePromise<Int>(0, ignoreRepeated: false)

    /// Fires on every change; the presentation data is rebuilt with the new colors.
    public static var updates: Signal<Int, NoError> {
        return revisionPromise.get()
    }

    /// Changes with every edit, so a theme built from older colors is not reused.
    public static var revision: Int {
        state.lock.lock()
        defer { state.lock.unlock() }
        return state.revision
    }

    private static func changed() {
        state.lock.lock()
        state.revision += 1
        let revision = state.revision
        state.lock.unlock()
        revisionPromise.set(revision)
    }

    // MARK: Accounts

    /// Each account keeps its own colors when this is on.
    public static var isPerAccount: Bool {
        get {
            return IlvStore.shared.bool(forKey: perAccountKey)
        }
        set {
            IlvStore.shared.set(newValue, forKey: perAccountKey)
            changed()
        }
    }

    /// The account on screen (set when the active account changes). Remembered, so the colors of
    /// the last account are there right at launch.
    public static func setActiveAccount(_ scope: String?) {
        state.lock.lock()
        let unchanged = state.loadedActiveAccount && state.activeAccount == scope
        state.activeAccount = scope
        state.loadedActiveAccount = true
        state.lock.unlock()
        if unchanged {
            return
        }
        IlvStore.shared.set(scope, forKey: lastAccountKey)
        if isPerAccount {
            changed()
        }
    }

    private static var activeAccount: String? {
        state.lock.lock()
        if !state.loadedActiveAccount {
            state.activeAccount = IlvStore.shared.string(forKey: lastAccountKey)
            state.loadedActiveAccount = true
        }
        let value = state.activeAccount
        state.lock.unlock()
        return value
    }

    private static func key(_ element: IlvPaletteElement) -> String {
        if isPerAccount, let account = activeAccount {
            return prefix + element.rawValue + "@" + account
        }
        return prefix + element.rawValue
    }

    // MARK: Colors

    public static func color(_ element: IlvPaletteElement) -> UInt32? {
        return (IlvStore.shared.object(forKey: key(element)) as? NSNumber).map { UInt32(truncatingIfNeeded: $0.int64Value) }
    }

    public static func setColor(_ element: IlvPaletteElement, _ value: UInt32?) {
        IlvStore.shared.set(value.map { NSNumber(value: Int64($0 & 0xffffff)) }, forKey: key(element))
        changed()
    }

    public static var isEmpty: Bool {
        return IlvPaletteElement.allCases.allSatisfy { color($0) == nil }
    }

    public static func reset() {
        for element in IlvPaletteElement.allCases {
            IlvStore.shared.removeObject(forKey: key(element))
        }
        changed()
    }

    /// Replaces every color with the preset's (elements it leaves out go back to the theme's).
    public static func apply(_ preset: IlvPalettePreset) {
        for element in IlvPaletteElement.allCases {
            IlvStore.shared.set(preset.colors[element].map { NSNumber(value: Int64($0)) }, forKey: key(element))
        }
        changed()
    }

    /// The preset whose colors are exactly the current ones, if any.
    public static var currentPresetId: String? {
        return presets.first(where: { preset in
            IlvPaletteElement.allCases.allSatisfy { color($0) == preset.colors[$0] }
        })?.id
    }

    /// "#A1B2C3", "A1B2C3" or "ABC".
    public static func parse(_ text: String) -> UInt32? {
        var hex = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.hasPrefix("#") {
            hex.removeFirst()
        }
        if hex.count == 3 {
            hex = String(hex.flatMap { [$0, $0] })
        }
        guard hex.count == 6, hex.allSatisfy({ $0.isHexDigit }) else {
            return nil
        }
        return UInt32(hex, radix: 16)
    }

    public static func hexString(_ value: UInt32) -> String {
        return String(format: "#%06X", value & 0xffffff)
    }

    // MARK: Presets

    public static let presets: [IlvPalettePreset] = [
        IlvPalettePreset(id: "cherryNight", titleRu: "Вишнёвая ночь", titleEn: "Cherry night", colors: [
            .accent: 0xE0446A, .outgoingBubble: 0x6E1230, .outgoingText: 0xFFE8EE, .incomingBubble: 0x241318, .incomingText: 0xF4DDE3,
            .chatBackground: 0x0F0709, .chatBackgroundGradient: 0x2A0B16, .listBackground: 0x0F0709
        ]),
        IlvPalettePreset(id: "cherryBlossom", titleRu: "Цветущая вишня", titleEn: "Cherry blossom", colors: [
            .accent: 0xC2185B, .outgoingBubble: 0xF8D0DD, .outgoingText: 0x3B0717, .chatBackground: 0xFDF1F5, .chatBackgroundGradient: 0xF6DCE6
        ]),
        IlvPalettePreset(id: "graphite", titleRu: "Графит", titleEn: "Graphite", colors: [
            .accent: 0xA0A4AB, .outgoingBubble: 0x3A3D42, .outgoingText: 0xF2F3F5, .incomingBubble: 0x24262A, .incomingText: 0xE6E7EA,
            .chatBackground: 0x16171A, .listBackground: 0x16171A, .chatTitles: 0xF2F3F5
        ]),
        IlvPalettePreset(id: "oled", titleRu: "Чёрный экран", titleEn: "Pure black", colors: [
            .accent: 0x4DA3FF, .outgoingBubble: 0x15233A, .outgoingText: 0xFFFFFF, .incomingBubble: 0x111113, .incomingText: 0xFFFFFF,
            .chatBackground: 0x000000, .listBackground: 0x000000
        ]),
        IlvPalettePreset(id: "paper", titleRu: "Бумага", titleEn: "Paper", colors: [
            .accent: 0x5D4E3A, .outgoingBubble: 0xEDE4D3, .outgoingText: 0x2E271D, .incomingBubble: 0xFFFDF8, .incomingText: 0x2E271D,
            .chatBackground: 0xF7F1E6, .chatTitles: 0x2E271D
        ]),
        IlvPalettePreset(id: "lagoon", titleRu: "Лагуна", titleEn: "Lagoon", colors: [
            .accent: 0x009C9A, .outgoingBubble: 0xC9EFEC, .outgoingText: 0x053B3A, .chatBackground: 0xE8F8F6, .chatBackgroundGradient: 0xCDEFF5
        ]),
        IlvPalettePreset(id: "deepSea", titleRu: "Глубина", titleEn: "Deep sea", colors: [
            .accent: 0x38BDF8, .outgoingBubble: 0x0C4A6E, .outgoingText: 0xE0F2FE, .incomingBubble: 0x0B1E2E, .incomingText: 0xD7ECF8,
            .chatBackground: 0x04111C, .chatBackgroundGradient: 0x08263D, .listBackground: 0x04111C
        ]),
        IlvPalettePreset(id: "pine", titleRu: "Хвоя", titleEn: "Pine", colors: [
            .accent: 0x4CAF7A, .outgoingBubble: 0x1F4D36, .outgoingText: 0xE3F5EA, .incomingBubble: 0x15241C, .incomingText: 0xDCEDE3,
            .chatBackground: 0x0A140F, .chatBackgroundGradient: 0x13291D, .listBackground: 0x0A140F
        ]),
        IlvPalettePreset(id: "matcha", titleRu: "Матча", titleEn: "Matcha", colors: [
            .accent: 0x6B8E23, .outgoingBubble: 0xE2EDC9, .outgoingText: 0x26330B, .chatBackground: 0xF4F8EA, .chatBackgroundGradient: 0xE6EFD2
        ]),
        IlvPalettePreset(id: "apricot", titleRu: "Абрикос", titleEn: "Apricot", colors: [
            .accent: 0xF0803C, .outgoingBubble: 0xFFDCC2, .outgoingText: 0x4A2208, .chatBackground: 0xFFF5EC, .chatBackgroundGradient: 0xFFE6D1
        ]),
        IlvPalettePreset(id: "amber", titleRu: "Янтарь", titleEn: "Amber", colors: [
            .accent: 0xF2B233, .outgoingBubble: 0x5A3E0C, .outgoingText: 0xFFF1D2, .incomingBubble: 0x2A2010, .incomingText: 0xF5E6C8,
            .chatBackground: 0x15100A, .chatBackgroundGradient: 0x2B1E0C, .listBackground: 0x15100A
        ]),
        IlvPalettePreset(id: "lilac", titleRu: "Сирень", titleEn: "Lilac", colors: [
            .accent: 0x9B5DE5, .outgoingBubble: 0xEADCFB, .outgoingText: 0x2F1150, .chatBackground: 0xF8F3FE, .chatBackgroundGradient: 0xEDE2FC
        ]),
        IlvPalettePreset(id: "violetNight", titleRu: "Фиолетовая ночь", titleEn: "Violet night", colors: [
            .accent: 0xB18CFF, .outgoingBubble: 0x4B2C86, .outgoingText: 0xF1EAFF, .incomingBubble: 0x1E1731, .incomingText: 0xE7E0F7,
            .chatBackground: 0x0E0A18, .chatBackgroundGradient: 0x221538, .listBackground: 0x0E0A18
        ]),
        IlvPalettePreset(id: "aurora", titleRu: "Северное сияние", titleEn: "Aurora", colors: [
            .accent: 0x5EEAD4, .outgoingBubble: 0x134E4A, .outgoingText: 0xE6FFFA, .incomingBubble: 0x1A1F35, .incomingText: 0xE2E8F0,
            .chatBackground: 0x0B1026, .chatBackgroundGradient: 0x0F3B3A, .listBackground: 0x0B1026, .chatTitles: 0x99F6E4
        ]),
        IlvPalettePreset(id: "terminal", titleRu: "Терминал", titleEn: "Terminal", colors: [
            .accent: 0x39FF88, .outgoingBubble: 0x0B2A17, .outgoingText: 0x7CFFB0, .incomingBubble: 0x0D0F0E, .incomingText: 0x5CE69A,
            .chatBackground: 0x050605, .listBackground: 0x050605, .chatTitles: 0x39FF88
        ]),
        IlvPalettePreset(id: "sunset", titleRu: "Закат над морем", titleEn: "Sea sunset", colors: [
            .accent: 0xFF6B6B, .outgoingBubble: 0xFFD3C2, .outgoingText: 0x4A1515, .chatBackground: 0xFFE3D3, .chatBackgroundGradient: 0xC9D8F5
        ])
    ]
}
