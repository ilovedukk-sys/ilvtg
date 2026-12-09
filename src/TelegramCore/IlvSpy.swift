// ilvtg — hidden chats, message templates, activity tracking with "online" alerts, the history of
// profile changes and chat statistics. Everything is stored and counted on this device.
// Copied into submodules/TelegramCore/Sources/Ilv/ by ci/prepare.py.

import Foundation
import Postbox
import SwiftSignalKit
import UserNotifications

private var ilvIsRussian: Bool {
    return (Locale.preferredLanguages.first ?? "").hasPrefix("ru")
}

private func ilvT(_ ru: String, _ en: String) -> String {
    return ilvIsRussian ? ru : en
}

// MARK: - Hidden chats

/// Chats left out of every chat list (edit "hidden-chats"); they open from Settings → ilvtg →
/// Security → Hidden chats after Face ID.
public enum IlvHiddenChats {
    private static let key = "ilvtg.hiddenChats"

    private final class Cache: @unchecked Sendable {
        let lock = NSLock()
        var ids: Set<Int64>?
    }
    private static let cache = Cache()

    public static var ids: [Int64] {
        return IlvStore.shared.stringArray(forKey: key)?.compactMap { Int64($0) } ?? []
    }

    public static func isHidden(_ peerId: PeerId) -> Bool {
        cache.lock.lock()
        defer { cache.lock.unlock() }
        if let cached = cache.ids {
            return cached.contains(peerId.toInt64())
        }
        // Not kept until the store can be read: hidden chats would show for the whole session.
        let current = Set(ids)
        if IlvStore.shared.isReady {
            cache.ids = current
        }
        return current.contains(peerId.toInt64())
    }

    static func resetCache() {
        cache.lock.lock()
        cache.ids = nil
        cache.lock.unlock()
    }

    public static func setHidden(_ peerId: PeerId, _ hidden: Bool) {
        var current = ids.filter { $0 != peerId.toInt64() }
        if hidden {
            current.append(peerId.toInt64())
        }
        IlvStore.shared.set(current.map { String($0) }, forKey: key)
        cache.lock.lock()
        cache.ids = Set(current)
        cache.lock.unlock()
    }
}

// MARK: - Templates

/// Saved phrases: a message that is exactly "/name" is sent as the phrase saved under that name.
public enum IlvTemplates {
    private static let key = "ilvtg.templates"

    /// Name and text, in the order they were added.
    public static var all: [(String, String)] {
        guard let items = IlvStore.shared.array(forKey: key) as? [[String]] else {
            return []
        }
        return items.compactMap { item -> (String, String)? in
            guard item.count == 2 else {
                return nil
            }
            return (item[0], item[1])
        }
    }

    public static func normalizedName(_ name: String) -> String {
        var name = name.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while name.hasPrefix("/") {
            name.removeFirst()
        }
        return name.components(separatedBy: .whitespacesAndNewlines).joined(separator: "_")
    }

    public static func set(name: String, text: String) {
        let name = normalizedName(name)
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty || text.isEmpty {
            return
        }
        var items = all.filter { $0.0 != name }
        items.append((name, text))
        IlvStore.shared.set(items.map { [$0.0, $0.1] }, forKey: key)
    }

    public static func remove(name: String) {
        IlvStore.shared.set(all.filter { $0.0 != name }.map { [$0.0, $0.1] }, forKey: key)
    }

    /// The saved phrase if the whole message is "/name" of a template.
    static func expand(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/"), trimmed.count > 1, !trimmed.contains(" "), !trimmed.contains("\n") else {
            return nil
        }
        let name = normalizedName(trimmed)
        return all.first(where: { $0.0 == name })?.1
    }
}

// MARK: - Activity tracking

/// Chosen people: every time they come online and go offline is logged, and an alert can be
/// shown when they come online. Works while the app runs; Telegram reports the status of
/// contacts and recent chats reliably, of others less so.
public enum IlvTracking {
    private static let usersKey = "ilvtg.tracking.users"
    private static let queue = Queue(name: "org.ilvtg.tracking")
    private static let usersPromise = ValuePromise<[Int64]>(ignoreRepeated: true)
    private static let started = Atomic<Bool>(value: false)

    public struct Session: Equatable {
        public let start: Int32
        public let end: Int32?
    }

    public static var userIds: [Int64] {
        return IlvStore.shared.stringArray(forKey: usersKey)?.compactMap { Int64($0) } ?? []
    }

    public static func isTracked(_ peerId: PeerId) -> Bool {
        return userIds.contains(peerId.toInt64())
    }

    public static func setTracked(_ peerId: PeerId, _ tracked: Bool) {
        var current = userIds.filter { $0 != peerId.toInt64() }
        if tracked {
            current.append(peerId.toInt64())
        }
        IlvStore.shared.set(current.map { String($0) }, forKey: usersKey)
        usersPromise.set(current)
        if tracked {
            UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound], completionHandler: { _, _ in })
        }
    }

    // The log: user id -> sessions, newest last, at most 300 per user. Only used on `queue`.
    private static var log: [String: [[Int32]]]?
    private static let file = IlvFileWriter(fileName: "activity.json")

    /// nil while the file cannot be read yet (before the first unlock after a restart).
    private static func loadLog() -> [String: [[Int32]]]? {
        if let log = log {
            return log
        }
        guard let data = IlvStore.readFile(file.url) else {
            return nil
        }
        let value = (try? JSONDecoder().decode([String: [[Int32]]].self, from: data)) ?? [:]
        log = value
        return value
    }

    /// Several people changing status at once are written in one go.
    private static func saveLog(_ value: [String: [[Int32]]]) {
        log = value
        file.schedule {
            return try? JSONEncoder().encode(value)
        }
    }

    /// Sessions of a user, newest first. An open session has no end.
    public static func sessions(_ peerId: PeerId) -> Signal<[Session], NoError> {
        return Signal { subscriber in
            queue.async {
                let items = loadLog()?[String(peerId.toInt64())] ?? []
                let result = items.reversed().compactMap { item -> Session? in
                    guard let start = item.first else {
                        return nil
                    }
                    return Session(start: start, end: item.count > 1 ? item[1] : nil)
                }
                subscriber.putNext(result)
                subscriber.putCompletion()
            }
            return EmptyDisposable
        }
    }

    public static func clearLog(_ peerId: PeerId) {
        queue.async {
            guard var value = loadLog() else {
                return
            }
            value.removeValue(forKey: String(peerId.toInt64()))
            saveLog(value)
        }
    }

    /// Forgets the tracked people and their log (fake passcode).
    static func wipe() {
        usersPromise.set([])
        queue.async {
            log = [:]
            file.remove()
        }
    }

    private static func record(userId: Int64, online: Bool, timestamp: Int32) -> Bool {
        guard var value = loadLog() else {
            return false
        }
        let key = String(userId)
        var items = value[key] ?? []
        var cameOnline = false
        if online {
            if let last = items.last, last.count == 1 {
                return false
            }
            items.append([timestamp])
            cameOnline = true
        } else {
            guard let last = items.last, last.count == 1 else {
                return false
            }
            items[items.count - 1] = [last[0], max(last[0], timestamp)]
        }
        if items.count > 300 {
            items.removeFirst(items.count - 300)
        }
        value[key] = items
        saveLog(value)
        return cameOnline
    }

    /// Started once per launch from ilvAccountStarted.
    static func start(account: Account) -> Disposable {
        usersPromise.set(userIds)
        let postbox = account.postbox
        return (usersPromise.get()
        |> mapToSignal { ids -> Signal<[PeerId: (Bool, Int32, String)], NoError> in
            if ids.isEmpty {
                return .single([:])
            }
            let peerIds = Set(ids.map { PeerId($0) })
            return postbox.combinedView(keys: [.peerPresences(peerIds: peerIds)])
            |> mapToSignal { views -> Signal<[PeerId: (Bool, Int32, String)], NoError> in
                let presences = (views.views[.peerPresences(peerIds: peerIds)] as? PeerPresencesView)?.presences ?? [:]
                return postbox.transaction { transaction -> [PeerId: (Bool, Int32, String)] in
                    let now = Int32(Date().timeIntervalSince1970)
                    var result: [PeerId: (Bool, Int32, String)] = [:]
                    for (peerId, presence) in presences {
                        guard let presence = presence as? TelegramUserPresence else {
                            continue
                        }
                        var name = ""
                        if let user = transaction.getPeer(peerId) as? TelegramUser {
                            name = [user.firstName, user.lastName].compactMap { $0 }.joined(separator: " ")
                        }
                        switch presence.status {
                        case let .present(until):
                            if until > now {
                                result[peerId] = (true, now, name)
                            } else {
                                result[peerId] = (false, until, name)
                            }
                        default:
                            result[peerId] = (false, now, name)
                        }
                    }
                    return result
                }
            }
        }
        |> deliverOn(queue)).start(next: { states in
            for (peerId, state) in states {
                let (online, timestamp, name) = state
                if record(userId: peerId.toInt64(), online: online, timestamp: timestamp), IlvPrivacy.isEnabled(.notifyTrackedOnline) {
                    let content = UNMutableNotificationContent()
                    content.title = name.isEmpty ? "ilvtg" : name
                    content.body = ilvT("В сети", "Online")
                    content.sound = .default
                    let request = UNNotificationRequest(identifier: "ilvtg.online.\(peerId.toInt64()).\(timestamp)", content: content, trigger: nil)
                    UNUserNotificationCenter.current().add(request, withCompletionHandler: nil)
                }
            }
        })
    }
}

// MARK: - Profile history

/// Earlier names, usernames and avatar changes of people, recorded when Telegram reports a change
/// (edit "profile-history"). Kept for every user, at most 20 changes each.
public enum IlvProfileHistory {
    public struct Change: Equatable {
        public let date: Int32
        public let text: String
    }

    private static let queue = Queue(name: "org.ilvtg.profile-history")
    private static var store: [String: [[String]]]?
    private static let file = IlvFileWriter(fileName: "profile-history.json", delay: 2.0)
    /// People kept: those changed most recently. Large groups bring in many strangers.
    private static let userLimit = 4000

    /// nil while the file cannot be read yet (before the first unlock after a restart).
    private static func load() -> [String: [[String]]]? {
        if let store = store {
            return store
        }
        guard let data = IlvStore.readFile(file.url) else {
            return nil
        }
        let value = (try? JSONDecoder().decode([String: [[String]]].self, from: data)) ?? [:]
        store = value
        return value
    }

    private static func fullName(_ user: TelegramUser) -> String {
        return [user.firstName, user.lastName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    static func record(previous: Peer?, updated: Peer) {
        guard let previous = previous as? TelegramUser, let updated = updated as? TelegramUser, updated.botInfo == nil else {
            return
        }
        // Called for every user Telegram updates (thousands when a big group loads): nothing is
        // built when the name, username and avatar stay the same.
        if previous.firstName == updated.firstName && previous.lastName == updated.lastName && previous.addressName == updated.addressName && previous.photo.first?.resource.id == updated.photo.first?.resource.id {
            return
        }
        var changes: [String] = []
        let previousName = fullName(previous)
        let updatedName = fullName(updated)
        if !previousName.isEmpty, !updatedName.isEmpty, previousName != updatedName {
            changes.append(ilvT("Имя: ", "Name: ") + previousName)
        }
        if let previousUsername = previous.addressName, !previousUsername.isEmpty, previousUsername != updated.addressName {
            changes.append(ilvT("Юзернейм: @", "Username: @") + previousUsername)
        }
        let previousPhoto = previous.photo.first?.resource.id.stringRepresentation
        let updatedPhoto = updated.photo.first?.resource.id.stringRepresentation
        if let previousPhoto = previousPhoto, previousPhoto != updatedPhoto {
            changes.append(updatedPhoto == nil ? ilvT("Удалил(а) аватар", "Removed the avatar") : ilvT("Сменил(а) аватар", "Changed the avatar"))
        }
        if changes.isEmpty {
            return
        }
        let key = String(updated.id.toInt64())
        let date = String(Int32(Date().timeIntervalSince1970))
        queue.async {
            guard var value = load() else {
                return
            }
            var items = value[key] ?? []
            for change in changes {
                items.append([date, change])
            }
            if items.count > 20 {
                items.removeFirst(items.count - 20)
            }
            value[key] = items
            if value.count > userLimit + userLimit / 10 {
                // Drop the people whose last change is oldest, a tenth at a time.
                let byLastChange = value.map { ($0.key, Int32($0.value.last?.first ?? "") ?? 0) }.sorted { $0.1 < $1.1 }
                for (staleKey, _) in byLastChange.prefix(value.count - userLimit) {
                    value.removeValue(forKey: staleKey)
                }
            }
            store = value
            file.schedule {
                return try? JSONEncoder().encode(value)
            }
        }
    }

    /// Forgets every recorded change (fake passcode).
    static func wipe() {
        queue.async {
            store = [:]
            file.remove()
        }
    }

    /// Changes of a user, newest first.
    public static func changes(_ peerId: PeerId) -> [Change] {
        var result: [Change] = []
        queue.sync {
            result = (load()?[String(peerId.toInt64())] ?? []).reversed().compactMap { item -> Change? in
                guard item.count == 2, let date = Int32(item[0]) else {
                    return nil
                }
                return Change(date: date, text: item[1])
            }
        }
        return result
    }
}

// MARK: - Chat statistics

/// Counted over the messages of the chat that are on this device (up to the latest 20 000).
public func ilvChatStatistics(account: Account, peerId: PeerId) -> Signal<String, NoError> {
    return account.postbox.transaction { transaction -> String in
        var total = 0
        var byAuthor: [PeerId: Int] = [:]
        var names: [PeerId: String] = [:]
        var words: [String: Int] = [:]
        var hours = [Int](repeating: 0, count: 24)
        var media = 0
        var first: Int32 = Int32.max
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone.current
        transaction.scanTopMessages(peerId: peerId, namespace: Namespaces.Message.Cloud, limit: 20000, { message in
            if message.media.contains(where: { $0 is TelegramMediaAction }) {
                return true
            }
            total += 1
            first = min(first, message.timestamp)
            let authorId = message.author?.id ?? message.id.peerId
            byAuthor[authorId, default: 0] += 1
            if names[authorId] == nil, let author = message.author {
                names[authorId] = author.debugDisplayTitle
            }
            if !message.media.isEmpty {
                media += 1
            }
            let hour = calendar.component(.hour, from: Date(timeIntervalSince1970: TimeInterval(message.timestamp)))
            hours[hour] += 1
            for word in message.text.lowercased().components(separatedBy: CharacterSet.letters.inverted) where word.count >= 4 {
                words[word, default: 0] += 1
            }
            return true
        })
        if total == 0 {
            return ilvT("На устройстве нет сообщений этого чата.", "No messages of this chat on this device.")
        }
        var lines: [String] = []
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        lines.append(ilvT("Сообщений: ", "Messages: ") + "\(total)" + ilvT(" (с медиа: ", " (with media: ") + "\(media))")
        lines.append(ilvT("Самое раннее на устройстве: ", "Earliest on this device: ") + formatter.string(from: Date(timeIntervalSince1970: TimeInterval(first))))
        lines.append("")
        lines.append(ilvT("Кто сколько писал:", "Who wrote how much:"))
        for (authorId, count) in byAuthor.sorted(by: { $0.value > $1.value }).prefix(8) {
            let name = names[authorId] ?? "ID \(authorId.id._internalGetInt64Value())"
            let percent = Int((Double(count) / Double(total) * 100.0).rounded())
            lines.append("• \(name): \(count) (\(percent)%)")
        }
        lines.append("")
        lines.append(ilvT("Частые слова:", "Frequent words:"))
        lines.append(words.sorted(by: { $0.value > $1.value }).prefix(10).map { "\($0.key) (\($0.value))" }.joined(separator: ", "))
        lines.append("")
        lines.append(ilvT("Активность по часам:", "Activity by hour:"))
        let maxHour = max(1, hours.max() ?? 1)
        for hour in 0 ..< 24 where hours[hour] > 0 {
            let bar = String(repeating: "▇", count: max(1, Int((Double(hours[hour]) / Double(maxHour) * 12.0).rounded())))
            lines.append(String(format: "%02d  ", hour) + bar + " \(hours[hour])")
        }
        return lines.joined(separator: "\n")
    }
}
