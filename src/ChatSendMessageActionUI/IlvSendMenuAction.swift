// ilvtg — more ways to send from the send button's menu (1.3): with one video picked in the
// gallery, holding the send button also offers "Send as Round Video" and "Send as Voice Message".
// Copied into submodules/ChatSendMessageActionUI/Sources/ by ci/prepare.py. The gallery's picker
// context is an IlvSendMenuSource (MediaPickerScreen, edit "picker-send-menu-source"); the
// attachment panel hands its actions to the menu (edits "send-menu-params-*"), which lists them
// first (edit "send-menu-items").

import Foundation

/// One more item of the send button's menu. The menu closes, then `action` runs.
public final class IlvSendMenuAction {
    public let title: String
    /// An SF Symbol.
    public let systemIcon: String
    public let action: () -> Void

    public init(title: String, systemIcon: String, action: @escaping () -> Void) {
        self.title = title
        self.systemIcon = systemIcon
        self.action = action
    }
}

/// Something that offers more ways to send what is selected.
public protocol IlvSendMenuSource: AnyObject {
    func ilvSendMenuActions() -> [IlvSendMenuAction]
}

/// The parameters with the actions of `source`, when it offers any.
public func ilvWithSendMenuActions(_ source: Any?, _ params: SendMessageActionSheetControllerParams.SendMessage) -> SendMessageActionSheetControllerParams.SendMessage {
    if let source = source as? IlvSendMenuSource {
        params.ilvExtraActions = source.ilvSendMenuActions()
    }
    return params
}
