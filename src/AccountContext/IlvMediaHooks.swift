// ilvtg — the gallery's "Send as round video" and "Send sound as voice message" (1.3).
// Copied into submodules/AccountContext/Sources/ by ci/prepare.py. The gallery (MediaPickerUI)
// cannot import the converters: round videos are made in VideoMessageCameraScreen, where the
// video message effects live, and voice messages in TelegramUI, which has the Opus encoder.
// TelegramUI installs both here at launch (ilvInstallMediaHooks, edit "media-hooks-install").

import Foundation
import AVFoundation
import SwiftSignalKit
import TelegramCore

public enum IlvMediaHooks {
    /// A video turned into a round video message (a square, 400×400, the first 60 seconds, with
    /// the enabled effects). Nil when it could not be converted.
    public static var makeRoundVideo: ((AccountContext, AVAsset) -> Signal<TelegramMediaFile?, NoError>)?
    /// Any sound (an audio file or a video's sound track) turned into a voice message: Opus in
    /// Ogg with a waveform. Nil when there is no sound or it could not be converted.
    public static var makeVoice: ((AccountContext, AVAsset) -> Signal<TelegramMediaFile?, NoError>)?
}
