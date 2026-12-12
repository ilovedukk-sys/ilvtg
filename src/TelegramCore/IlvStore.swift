// ilvtg — private storage for ilvtg's own data (settings, per-chat ghost choices, locked chats,
// kept-deleted marks, location emulation, edit history). Copied into
// submodules/TelegramCore/Sources/Ilv/ by ci/prepare.py.
//
// UserDefaults is backed up to iCloud and to computers; Telegram's own database is not. This
// store keeps ilvtg's data next to it in the same way: a property list in Application
// Support/ilvtg, excluded from backups and protected by iOS data protection. The first launch
// moves everything ilvtg had put in UserDefaults here.

import Foundation
import Security
import CommonCrypto

public final class IlvStore {
    public static let shared = IlvStore()

    private let lock = NSLock()
    private var values: [String: Any] = [:]
    private var loaded = false
    private let saveQueue = DispatchQueue(label: "org.ilvtg.store")

    // Until the file can be read (see loadIfNeeded), changes are kept here and applied over it.
    private var lastLoadAttempt: CFAbsoluteTime = 0.0
    private var changedWhileUnloaded = false
    private var removedWhileUnloaded = Set<String>()
    private var removedPrefixesWhileUnloaded: [String] = []

    /// Keys other modules (which cannot link TelegramCore) still read from UserDefaults. They hold
    /// no personal data: bubble opacity, whether tab titles are shown and whether screenshots are
    /// allowed (read by UIKitRuntimeUtils, edit "screenshots-allowed") and custom tab titles.
    private static let mirroredToUserDefaults: Set<String> = ["ilvtg.bubbleAlpha", "ilvtg.tabs.hideTitles", "ilvtg.privacy.hideScreenshots", "ilvtg.tabs.titles", "ilvtg.privacy.classicDesign", "ilvtg.appFont", "ilvtg.newYear"]

    private static let directoryLock = NSLock()
    private static var cachedDirectory: URL?

    /// Application Support/ilvtg, created on demand and excluded from backups. Set up once, then
    /// reused: every save asks for it.
    public static var directory: URL? {
        directoryLock.lock()
        defer { directoryLock.unlock() }
        if let cachedDirectory = cachedDirectory {
            return cachedDirectory
        }
        guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        var url = base.appendingPathComponent("ilvtg", isDirectory: true)
        if !FileManager.default.fileExists(atPath: url.path) {
            do {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            } catch {
                return nil
            }
        }
        var resourceValues = URLResourceValues()
        resourceValues.isExcludedFromBackup = true
        try? url.setResourceValues(resourceValues)
        cachedDirectory = url
        return url
    }

    /// Read directly by DeviceLocationManager (edit "location-helper").
    public static var fileURL: URL? {
        return directory?.appendingPathComponent("store.plist")
    }

    private func loadIfNeeded() {
        if self.loaded {
            return
        }
        // After a restart iOS keeps the file encrypted until the first unlock, and the app can be
        // woken in the background before that. Reading it as empty would show every setting at
        // its default (ghost mode off) for the rest of the session, and the next save would
        // replace the settings for good. So it stays unloaded and is tried again, at most once a
        // second; changes meanwhile stay in memory and are applied over it.
        let now = CFAbsoluteTimeGetCurrent()
        if now - self.lastLoadAttempt < 1.0 {
            return
        }
        self.lastLoadAttempt = now
        guard let url = IlvStore.fileURL else {
            return
        }
        if FileManager.default.fileExists(atPath: url.path) {
            guard let data = try? Data(contentsOf: url) else {
                return
            }
            self.loaded = true
            if let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] {
                self.mergeLoaded(object)
            } else {
                // Damaged: kept aside for a look instead of being overwritten.
                let aside = url.deletingLastPathComponent().appendingPathComponent("store.damaged.plist")
                try? FileManager.default.removeItem(at: aside)
                try? FileManager.default.moveItem(at: url, to: aside)
                self.changedWhileUnloaded = true
            }
            if self.changedWhileUnloaded {
                self.saveLocked()
            }
            self.clearUnloadedChanges()
            return
        }
        self.loaded = true
        // First launch with the store: take over what earlier versions kept in UserDefaults.
        let defaults = UserDefaults.standard
        var migrated = self.changedWhileUnloaded
        for (key, value) in defaults.dictionaryRepresentation() where key.hasPrefix("ilvtg.") {
            if key == "ilvtg.duress.hash" {
                // The old fake-passcode hash was weak; the fake passcode now lives in the Keychain
                // and has to be set again.
                defaults.removeObject(forKey: key)
                continue
            }
            if self.values[key] == nil && !self.removedWhileUnloaded.contains(key) {
                self.values[key] = value
            }
            migrated = true
            if !IlvStore.mirroredToUserDefaults.contains(key) {
                defaults.removeObject(forKey: key)
            }
        }
        self.clearUnloadedChanges()
        if migrated {
            self.saveLocked()
        }
    }

    /// The file's values, with what changed before it could be read on top.
    private func mergeLoaded(_ object: [String: Any]) {
        var merged = object
        let removedPrefixes = self.removedPrefixesWhileUnloaded
        if !removedPrefixes.isEmpty {
            for key in merged.keys where removedPrefixes.contains(where: { key.hasPrefix($0) }) {
                merged.removeValue(forKey: key)
            }
        }
        for key in self.removedWhileUnloaded {
            merged.removeValue(forKey: key)
        }
        for (key, value) in self.values {
            merged[key] = value
        }
        self.values = merged
        // Modules without TelegramCore read these from UserDefaults: keep them in step.
        for key in IlvStore.mirroredToUserDefaults {
            if let value = merged[key] {
                UserDefaults.standard.set(value, forKey: key)
            }
        }
    }

    private func clearUnloadedChanges() {
        self.changedWhileUnloaded = false
        self.removedWhileUnloaded = []
        self.removedPrefixesWhileUnloaded = []
    }

    private var saveScheduled = false

    /// Writes the store a moment later: a burst of changes (a list being edited, several
    /// switches at once) is written once, with the latest values. Nothing is written before the
    /// file has been read.
    private func saveLocked() {
        if !self.loaded {
            self.changedWhileUnloaded = true
            return
        }
        if self.saveScheduled {
            return
        }
        self.saveScheduled = true
        self.saveQueue.asyncAfter(deadline: .now() + 0.15) {
            self.lock.lock()
            let snapshot = self.values
            self.saveScheduled = false
            self.lock.unlock()
            guard let url = IlvStore.fileURL, let data = try? PropertyListSerialization.data(fromPropertyList: snapshot, format: .binary, options: 0) else {
                return
            }
            try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    /// Whether the file has been read. False only while iOS keeps it encrypted (before the first
    /// unlock after a restart): caches built from the store must not be kept until it is true.
    public var isReady: Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.loadIfNeeded()
        return self.loaded
    }

    /// One of ilvtg's own files: its contents, empty if there is none yet, or nil while it exists
    /// but cannot be read (before the first unlock after a restart). Whoever gets nil must not
    /// write the file, or it would replace what is in it.
    static func readFile(_ url: URL?) -> Data? {
        guard let url = url else {
            return nil
        }
        if !FileManager.default.fileExists(atPath: url.path) {
            return Data()
        }
        return try? Data(contentsOf: url)
    }

    public func object(forKey key: String) -> Any? {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.loadIfNeeded()
        return self.values[key]
    }

    public func set(_ value: Any?, forKey key: String) {
        self.lock.lock()
        self.loadIfNeeded()
        if self.loaded {
            // Nothing to write when nothing changes (watchers often store the same list again).
            let current = self.values[key]
            let unchanged: Bool
            if let value = value, let current = current {
                unchanged = (current as? NSObject)?.isEqual(value) ?? false
            } else {
                unchanged = value == nil && current == nil
            }
            if unchanged {
                self.lock.unlock()
                return
            }
        }
        if let value = value {
            self.values[key] = value
            self.removedWhileUnloaded.remove(key)
        } else {
            self.values.removeValue(forKey: key)
            if !self.loaded {
                self.removedWhileUnloaded.insert(key)
            }
        }
        self.saveLocked()
        self.lock.unlock()
        if IlvStore.mirroredToUserDefaults.contains(key) {
            UserDefaults.standard.set(value, forKey: key)
        }
    }

    public func removeObject(forKey key: String) {
        self.set(nil, forKey: key)
    }

    /// Removes every key that starts with one of the prefixes.
    public func removeObjects(withPrefixes prefixes: [String]) {
        self.lock.lock()
        self.loadIfNeeded()
        let keys = self.values.keys.filter { key in prefixes.contains(where: { key.hasPrefix($0) }) }
        for key in keys {
            self.values.removeValue(forKey: key)
        }
        if !self.loaded {
            self.removedPrefixesWhileUnloaded.append(contentsOf: prefixes)
            self.changedWhileUnloaded = true
        } else if !keys.isEmpty {
            self.saveLocked()
        }
        self.lock.unlock()
        for key in keys where IlvStore.mirroredToUserDefaults.contains(key) {
            UserDefaults.standard.removeObject(forKey: key)
        }
    }

    public func keys(withPrefix prefix: String) -> [String] {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.loadIfNeeded()
        return self.values.keys.filter { $0.hasPrefix(prefix) }
    }

    public func bool(forKey key: String) -> Bool {
        return (self.object(forKey: key) as? NSNumber)?.boolValue ?? false
    }

    public func integer(forKey key: String) -> Int {
        return (self.object(forKey: key) as? NSNumber)?.intValue ?? 0
    }

    public func double(forKey key: String) -> Double {
        return (self.object(forKey: key) as? NSNumber)?.doubleValue ?? 0.0
    }

    public func string(forKey key: String) -> String? {
        return self.object(forKey: key) as? String
    }

    public func array(forKey key: String) -> [Any]? {
        return self.object(forKey: key) as? [Any]
    }

    public func stringArray(forKey key: String) -> [String]? {
        return self.object(forKey: key) as? [String]
    }

    public func dictionary(forKey key: String) -> [String: Any]? {
        return self.object(forKey: key) as? [String: Any]
    }
}

/// One of ilvtg's own files in IlvStore's directory, written a moment after the last change on
/// its own queue: a burst of changes (a busy channel editing posts) is encoded and written once,
/// with the latest contents.
final class IlvFileWriter: @unchecked Sendable {
    private let lock = NSLock()
    private let queue: DispatchQueue
    private let fileName: String
    private let delay: Double
    private var pending: (() -> Data?)?
    private var scheduled = false

    init(fileName: String, delay: Double = 1.0) {
        self.fileName = fileName
        self.delay = delay
        self.queue = DispatchQueue(label: "org.ilvtg.file." + fileName)
    }

    var url: URL? {
        return IlvStore.directory?.appendingPathComponent(self.fileName)
    }

    /// `encode` runs later on the writer's queue; only the latest one given is used.
    func schedule(_ encode: @escaping () -> Data?) {
        self.lock.lock()
        self.pending = encode
        let start = !self.scheduled
        self.scheduled = true
        self.lock.unlock()
        if start {
            self.queue.asyncAfter(deadline: .now() + self.delay) {
                self.flush()
            }
        }
    }

    private func flush() {
        self.lock.lock()
        let encode = self.pending
        self.pending = nil
        self.scheduled = false
        self.lock.unlock()
        guard let encode = encode, let url = self.url, let data = encode() else {
            return
        }
        try? data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Drops a pending write and removes the file.
    func remove() {
        self.lock.lock()
        self.pending = nil
        self.lock.unlock()
        self.queue.async {
            if let url = self.url {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }
}

/// Secrets that must not leave this device: the Keychain, only while the device is unlocked,
/// never synced or restored from a backup to another device.
enum IlvKeychain {
    private static let service = "org.ilvtg.secure"

    static func data(_ account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else {
            return nil
        }
        return result as? Data
    }

    @discardableResult
    static func set(_ data: Data?, _ account: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
        guard let data = data else {
            return true
        }
        var insert = query
        insert[kSecValueData as String] = data
        insert[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(insert as CFDictionary, nil) == errSecSuccess
    }

    /// PBKDF2-HMAC-SHA256, so a short code cannot be tested quickly even if the hash leaks.
    static func derive(_ code: String, salt: Data) -> Data {
        let password = Array(code.utf8)
        if password.isEmpty {
            return Data()
        }
        var derived = Data(count: 32)
        let saltBytes = [UInt8](salt)
        let derivedCount = derived.count
        let status = derived.withUnsafeMutableBytes { buffer -> Int32 in
            guard let output = buffer.bindMemory(to: UInt8.self).baseAddress else {
                return -1
            }
            return password.withUnsafeBufferPointer { passwordBuffer -> Int32 in
                return passwordBuffer.baseAddress!.withMemoryRebound(to: Int8.self, capacity: password.count) { passwordPointer -> Int32 in
                    return CCKeyDerivationPBKDF(CCPBKDFAlgorithm(kCCPBKDF2), passwordPointer, password.count, saltBytes, saltBytes.count, CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 200_000, output, derivedCount)
                }
            }
        }
        if status != 0 {
            return Data()
        }
        return derived
    }

    static func randomSalt() -> Data {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes)
    }
}
