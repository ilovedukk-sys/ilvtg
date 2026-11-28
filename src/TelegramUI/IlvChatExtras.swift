// ilvtg — chat additions: a confirmation before a voice message, sticker or GIF is sent (edit
// "confirm-media-send"), translation with the translator built into iOS, which works on the
// device, and hiding the messages of a group member on this device.
// Copied into submodules/TelegramUI/Sources/Ilv/ by ci/prepare.py.

import Foundation
import UIKit
import SwiftUI
@_weakLinked import Translation
import Display
import TelegramCore
import AccountContext
import PresentationDataUtils
import SettingsUI

// MARK: - Confirmation before sending

enum IlvSendConfirm {
    /// Set while the confirmed messages go through sendMessages again.
    static var bypass = false
}

/// Shows the confirmation and returns true if the messages need one; `send` runs if the user
/// agrees. Voice messages sent from the preview after recording are not asked about.
func ilvConfirmSendIfNeeded(context: AccountContext, messages: [EnqueueMessage], present: (ViewController) -> Void, send: @escaping () -> Void) -> Bool {
    guard IlvPrivacy.isEnabled(.confirmMediaSend), !IlvSendConfirm.bypass else {
        return false
    }
    let strings = IlvStrings()
    var question: String?
    for message in messages {
        guard case let .message(_, _, _, mediaReference, _, _, _, _, _, _) = message, let file = mediaReference?.media as? TelegramMediaFile else {
            continue
        }
        if file.isVoice {
            question = strings.t("Отправить голосовое сообщение?", "Send the voice message?")
        } else if file.isSticker || file.isAnimatedSticker || file.isVideoSticker {
            question = strings.t("Отправить стикер?", "Send the sticker?")
        } else if file.isAnimated {
            question = strings.t("Отправить GIF?", "Send the GIF?")
        }
    }
    guard let question = question else {
        return false
    }
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    present(textAlertController(context: context, title: nil, text: question, actions: [
        TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
        TextAlertAction(type: .defaultAction, title: strings.t("Отправить", "Send"), action: {
            send()
        })
    ]))
    return true
}

// MARK: - Translation on the device

@available(iOS 17.4, *)
private struct IlvTranslationView: SwiftUI.View {
    let text: String
    let onDismiss: () -> Void
    @SwiftUI.State private var isPresented = false

    var body: some SwiftUI.View {
        SwiftUI.Color.clear
            .ignoresSafeArea()
            .translationPresentation(isPresented: $isPresented, text: self.text)
            .onAppear {
                DispatchQueue.main.async {
                    self.isPresented = true
                }
            }
            .onChange(of: self.isPresented) { oldValue, newValue in
                if oldValue && !newValue {
                    self.onDismiss()
                }
            }
    }
}

/// Opens Apple's translation sheet for the text. Languages are downloaded once in the iOS
/// settings; the text does not go to Telegram's servers. False before iOS 17.4.
func ilvTranslateOnDevice(context: AccountContext, text: String) -> Bool {
    guard #available(iOS 17.4, *) else {
        return false
    }
    var dismissImpl: (() -> Void)?
    let host = UIHostingController(rootView: IlvTranslationView(text: text, onDismiss: {
        dismissImpl?()
    }))
    host.view.backgroundColor = .clear
    host.modalPresentationStyle = .overFullScreen
    dismissImpl = { [weak host] in
        host?.dismiss(animated: false)
    }
    context.sharedContext.applicationBindings.presentNativeController(host)
    return true
}

var ilvCanTranslateOnDevice: Bool {
    if #available(iOS 17.4, *) {
        return IlvPrivacy.isEnabled(.translateOnDevice)
    }
    return false
}
