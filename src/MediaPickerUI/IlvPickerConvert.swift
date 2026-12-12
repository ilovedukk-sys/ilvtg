// ilvtg — "Send as round video" and "Send sound as voice message" in the gallery's ⋯ menu when
// one video is selected (1.3). Copied into submodules/MediaPickerUI/Sources/ by ci/prepare.py;
// MediaPickerScreen adds the two items (edit "picker-round-video"). The conversion runs through
// IlvMediaHooks (AccountContext), and the finished file goes to the chat through the gallery's
// prepared-messages path, which keeps the reply, the topic and paid-message checks.

import Foundation
import UIKit
import Photos
import AVFoundation
import SwiftSignalKit
import Display
import TelegramCore
import AccountContext
import TelegramPresentationData
import PresentationDataUtils

func ilvPickerText(_ ru: String, _ en: String) -> String {
    return (Locale.preferredLanguages.first ?? "").hasPrefix("ru") ? ru : en
}

/// Whether the ⋯ menu can offer the conversions: TelegramUI installed them.
var ilvPickerConversionsAvailable: Bool {
    return IlvMediaHooks.makeRoundVideo != nil && IlvMediaHooks.makeVoice != nil
}

/// Loads the picked video (from iCloud if needed), converts it and hands the file to `send` on the
/// main queue. A spinner covers the screen meanwhile and can cancel it; a failure shows an alert.
func ilvConvertPickedVideo(context: AccountContext, asset: PHAsset, round: Bool, present: @escaping (ViewController) -> Void, send: @escaping (TelegramMediaFile) -> Void) {
    guard let convert = round ? IlvMediaHooks.makeRoundVideo : IlvMediaHooks.makeVoice else {
        return
    }
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let cancelled = Atomic<Bool>(value: false)
    let disposable = MetaDisposable()
    var requestId: PHImageRequestID?
    let statusController = OverlayStatusController(theme: presentationData.theme, type: .loading(cancelled: {
        let _ = cancelled.swap(true)
        disposable.dispose()
        if let requestId = requestId {
            PHImageManager.default().cancelImageRequest(requestId)
        }
    }))
    present(statusController)

    let fail: () -> Void = {
        statusController.dismiss()
        let text = round ? ilvPickerText("Не получилось сделать кружок из этого видео.", "Couldn't make a round video from this video.") : ilvPickerText("Не получилось достать звук из этого видео.", "Couldn't get the sound out of this video.")
        present(textAlertController(context: context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]))
    }

    let options = PHVideoRequestOptions()
    options.isNetworkAccessAllowed = true
    options.deliveryMode = .highQualityFormat
    options.version = .current
    requestId = PHImageManager.default().requestAVAsset(forVideo: asset, options: options, resultHandler: { avAsset, _, _ in
        Queue.mainQueue().async {
            if cancelled.with({ $0 }) {
                return
            }
            guard let avAsset = avAsset else {
                fail()
                return
            }
            disposable.set((convert(context, avAsset)
            |> deliverOnMainQueue).start(next: { file in
                if cancelled.with({ $0 }) {
                    return
                }
                if let file = file {
                    statusController.dismiss()
                    send(file)
                } else {
                    fail()
                }
            }))
        }
    })
}
