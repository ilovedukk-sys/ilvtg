// ilvtg — settings for video message effects and the app font.
// Copied into submodules/TelegramCore/Sources/Ilv/ by ci/prepare.py. The effects themselves run
// in IlvVideoMessageProcessor (VideoMessageCameraScreen); the font is applied by IlvFont in
// Display, which cannot link TelegramCore and reads the mirrored UserDefaults key.

import Foundation

/// What replaces the background behind the person in a video message.
public enum IlvVideoBackground: Int, CaseIterable {
    case off = 0
    case blur = 1
    case strongBlur = 2
    case black = 3
    case white = 4
    case gradient = 5
}

/// A color filter over the whole video message.
public enum IlvVideoFilter: Int, CaseIterable {
    case off = 0
    case noir = 1
    case film = 2
    case sepia = 3
    case vivid = 4
    case cold = 5
    case warm = 6
    case comic = 7
}

public enum IlvVideoEffects {
    private static let backgroundKey = "ilvtg.video.background"
    private static let filterKey = "ilvtg.video.filter"
    private static let beautyKey = "ilvtg.video.beauty"

    public static var background: IlvVideoBackground {
        get {
            return IlvVideoBackground(rawValue: IlvStore.shared.integer(forKey: backgroundKey)) ?? .off
        }
        set {
            IlvStore.shared.set(newValue == .off ? nil : newValue.rawValue, forKey: backgroundKey)
        }
    }

    public static var filter: IlvVideoFilter {
        get {
            return IlvVideoFilter(rawValue: IlvStore.shared.integer(forKey: filterKey)) ?? .off
        }
        set {
            IlvStore.shared.set(newValue == .off ? nil : newValue.rawValue, forKey: filterKey)
        }
    }

    /// Smoother skin on faces and a slightly brighter picture.
    public static var beauty: Bool {
        get {
            return IlvStore.shared.bool(forKey: beautyKey)
        }
        set {
            IlvStore.shared.set(newValue ? true : nil, forKey: beautyKey)
        }
    }

    public static var isAnyEnabled: Bool {
        return self.background != .off || self.filter != .off || self.beauty
    }
}

/// The font of the whole app. The raw value is what IlvFont in Display reads from UserDefaults
/// ("" is the system font).
public enum IlvAppFont: String, CaseIterable {
    case system = ""
    case rounded = "rounded"
    case serif = "serif"
    case mono = "mono"
    case helveticaNeue = "helveticaNeue"
    case georgia = "georgia"
    case timesNewRoman = "timesNewRoman"
    case courierNew = "courierNew"
    case verdana = "verdana"
    case trebuchet = "trebuchet"

    /// Mirrored to UserDefaults by IlvStore (Display reads it there).
    public static let storeKey = "ilvtg.appFont"

    public static var current: IlvAppFont {
        get {
            return IlvAppFont(rawValue: IlvStore.shared.string(forKey: storeKey) ?? "") ?? .system
        }
        set {
            IlvStore.shared.set(newValue == .system ? nil : newValue.rawValue, forKey: storeKey)
        }
    }
}
