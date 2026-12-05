// ilvtg — profile additions: the "ilvtg" settings row icon, the "ID" row and streamer mode.
// Copied into submodules/TelegramUI/Components/PeerInfo/PeerInfoScreen/Sources/ by ci/prepare.py.

import Foundation
import UIKit
import Display
import AccountContext
import TelegramCore
import TelegramPresentationData
import UndoUI
import SettingsUI
import PeerInfoData

/// Icon of the "ilvtg" row in the main Settings list (edit "settings-row").
let ilvSettingsRowIcon: UIImage = ilvSettingsIcon

/// Streamer mode: personal values in profiles are shown as dots until tapped. Revealed values stay
/// visible until the app restarts or streamer mode is switched off and on.
enum IlvStreamer {
    private static var revealed = Set<String>()
    private static var revealedWhileActive = false

    /// The screen is being recorded, broadcast or mirrored (AirPlay, cable).
    private static var isScreenCaptured: Bool {
        guard Thread.isMainThread else {
            return false
        }
        return UIScreen.main.isCaptured
    }

    static var isActive: Bool {
        let active = IlvPrivacy.isEnabled(.streamerMode) || (IlvPrivacy.isEnabled(.streamerWhileRecording) && isScreenCaptured)
        if !active && revealedWhileActive {
            revealed.removeAll()
            revealedWhileActive = false
        }
        return active
    }

    static func isHidden(_ value: String) -> Bool {
        return isActive && !revealed.contains(value)
    }

    /// The value, or dots while it is hidden.
    static func text(_ value: String) -> String {
        if isHidden(value) {
            return String(repeating: "•", count: max(6, min(12, value.count)))
        }
        return value
    }

    static func optionalText(_ value: String?) -> String? {
        guard let value = value else {
            return nil
        }
        return text(value)
    }

    /// Reveals a hidden value. Returns true if the tap was used for that, so the caller skips its
    /// normal action.
    static func reveal(_ value: String, interaction: PeerInfoInteraction) -> Bool {
        if !isHidden(value) {
            return false
        }
        revealed.insert(value)
        revealedWhileActive = true
        interaction.requestLayout(true)
        return true
    }
}

/// Bot API style id: users as is, basic groups negative, channels and supergroups -100….
private func ilvPeerIdString(_ peer: EnginePeer) -> String {
    let value = peer.id.id._internalGetInt64Value()
    switch peer {
    case .user, .secretChat:
        return "\(value)"
    case .legacyGroup:
        return "-\(value)"
    case .channel:
        return "-100\(value)"
    case .community:
        return "\(value)"
    }
}

/// The "ID" row at the end of the profile's main section.
func ilvPeerIdItem(data: PeerInfoScreenData, presentationData: PresentationData, interaction: PeerInfoInteraction) -> PeerInfoScreenItem? {
    guard IlvPrivacy.isEnabled(.showPeerId), let peer = data.peer else {
        return nil
    }
    let idText = ilvPeerIdString(peer)
    let copiedText = (Locale.preferredLanguages.first ?? "").hasPrefix("ru") ? "ID скопирован" : "ID copied"
    return PeerInfoScreenLabeledValueItem(id: 99_000, label: "ID", text: IlvStreamer.text(idText), textColor: .primary, action: { _, _ in
        if IlvStreamer.reveal(idText, interaction: interaction) {
            return
        }
        UIPasteboard.general.string = idText
        interaction.getController()?.present(UndoOverlayController(presentationData: presentationData, content: .copy(text: copiedText), elevatedLayout: false, action: { _ in
            return false
        }), in: .current)
    }, requestLayout: { animated in
        interaction.requestLayout(animated)
    })
}

/// "Registered ≈ March 2017" under the ID row, for users. Estimated on the device from the id.
func ilvRegistrationItem(data: PeerInfoScreenData, presentationData: PresentationData) -> PeerInfoScreenItem? {
    guard IlvPrivacy.isEnabled(.showRegistrationDate), let peer = data.peer, case let .user(user) = peer, user.botInfo == nil else {
        return nil
    }
    guard let date = IlvRegistration.estimate(userId: peer.id.id._internalGetInt64Value()) else {
        return nil
    }
    let ru = (Locale.preferredLanguages.first ?? "").hasPrefix("ru")
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: ru ? "ru_RU" : "en_US")
    formatter.setLocalizedDateFormatFromTemplate("LLLLyyyy")
    let text = "≈ " + formatter.string(from: date)
    return PeerInfoScreenLabeledValueItem(id: 99_001, label: ru ? "Регистрация (примерно)" : "Registered (approx.)", text: text, textColor: .primary, action: nil, requestLayout: { _ in
    })
}

/// "Earlier: …" — names, usernames and avatar changes ilvtg noticed, newest first.
func ilvProfileHistoryItem(data: PeerInfoScreenData) -> PeerInfoScreenItem? {
    guard let peer = data.peer, case .user = peer else {
        return nil
    }
    let changes = IlvProfileHistory.changes(peer.id)
    if changes.isEmpty {
        return nil
    }
    let ru = (Locale.preferredLanguages.first ?? "").hasPrefix("ru")
    let formatter = DateFormatter()
    formatter.dateStyle = .short
    formatter.timeStyle = .none
    let text = changes.prefix(6).map { change in
        return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(change.date))) + " — " + change.text
    }.joined(separator: "\n")
    return PeerInfoScreenLabeledValueItem(id: 99_002, label: ru ? "Раньше" : "Earlier", text: text, textColor: .primary, textBehavior: .multiLine(maxLines: 8, enabledEntities: []), action: nil, requestLayout: { _ in
    })
}
