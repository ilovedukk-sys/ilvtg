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

/// New Year mode (1.3): snow over the whole app, a garland on the tab bar and the New Year app
/// icon, all switched by one setting. The tab bar's garland reads the mirrored UserDefaults value
/// and follows `didChangeNotification`; the chat effect views draw `IlvChatEffect.shown`.
public enum IlvNewYear {
    public static let storeKey = "ilvtg.newYear"
    public static let didChangeNotification = Notification.Name("ilvtg.newYearChanged")
    /// The alternate icon made from branding/icons/08-new-year.png.
    public static let iconName = "IlvNewYear"
    private static let previousIconKey = "ilvtg.newYear.previousIcon"

    public static var isEnabled: Bool {
        get {
            return IlvStore.shared.bool(forKey: storeKey)
        }
        set {
            IlvStore.shared.set(newValue ? true : nil, forKey: storeKey)
            NotificationCenter.default.post(name: didChangeNotification, object: nil)
            NotificationCenter.default.post(name: IlvChatEffect.didChangeNotification, object: nil)
        }
    }

    /// The icon that was set before the New Year one: "" for the main icon, nil if the mode did
    /// not change the icon.
    public static var previousIcon: String? {
        get {
            return IlvStore.shared.string(forKey: previousIconKey)
        }
        set {
            IlvStore.shared.set(newValue, forKey: previousIconKey)
        }
    }
}

public extension IlvChatEffect {
    /// The effect the chat and app-wide effect views draw: snow in New Year mode.
    static var shown: IlvChatEffect {
        return IlvNewYear.isEnabled ? .snow : IlvChatEffect.current
    }

    /// Whether that effect covers the whole app: always in New Year mode.
    static var shownEverywhere: Bool {
        return IlvNewYear.isEnabled || IlvChatEffect.everywhere
    }
}

/// Call recordings (1.3): AAC files in Application Support/ilvtg/call-recordings. Not in Documents,
/// which iTunes/Finder file sharing would show to a computer, and out of iCloud and computer backups.
/// Each file is encrypted by iOS while the phone is locked, except one a call is still writing
/// (`completeUnlessOpen`). The call audio device writes them (IlvCallRecorder); Settings → ilvtg →
/// Calls lists them; the fake passcode deletes them all (`wipe`).
public enum IlvCallRecordings {
    public static var directory: URL? {
        return IlvStore.directory?.appendingPathComponent("call-recordings", isDirectory: true)
    }

    /// Where a test build of 1.3 kept them.
    private static var legacyDirectory: URL? {
        return FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?.appendingPathComponent("ilvtg-call-recordings", isDirectory: true)
    }

    /// The folder, created if needed, with recordings of a test build moved in.
    private static func prepareDirectory() -> URL? {
        guard let directory = IlvCallRecordings.directory else {
            return nil
        }
        let manager = FileManager.default
        let protection: [FileAttributeKey: Any] = [.protectionKey: FileProtectionType.completeUnlessOpen]
        if !manager.fileExists(atPath: directory.path) {
            do {
                try manager.createDirectory(at: directory, withIntermediateDirectories: true, attributes: protection)
            } catch {
                return nil
            }
        }
        if let legacy = IlvCallRecordings.legacyDirectory, manager.fileExists(atPath: legacy.path) {
            for file in (try? manager.contentsOfDirectory(at: legacy, includingPropertiesForKeys: nil, options: [])) ?? [] {
                let target = directory.appendingPathComponent(file.lastPathComponent)
                if (try? manager.moveItem(at: file, to: target)) != nil {
                    try? manager.setAttributes(protection, ofItemAtPath: target.path)
                }
            }
            try? manager.removeItem(at: legacy)
        }
        return directory
    }

    /// A new file for a call starting now. It takes the folder's protection.
    public static func newFileURL() -> URL? {
        guard let directory = IlvCallRecordings.prepareDirectory() else {
            return nil
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HH-mm-ss"
        return directory.appendingPathComponent("call-\(formatter.string(from: Date())).m4a")
    }

    /// Deletes every recording (the fake passcode's wipe).
    static func wipe() {
        if let directory = IlvCallRecordings.directory {
            try? FileManager.default.removeItem(at: directory)
        }
        if let legacy = IlvCallRecordings.legacyDirectory {
            try? FileManager.default.removeItem(at: legacy)
        }
    }

    /// The recordings, newest first.
    public static func all() -> [URL] {
        guard let directory = IlvCallRecordings.prepareDirectory(), let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) else {
            return []
        }
        return files.filter { $0.pathExtension == "m4a" }.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
}
