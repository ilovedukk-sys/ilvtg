// ilvtg — streaks with friends (1.3): a flame and the number of days in a row on which you and
// the other person both wrote, next to the name in the chat list, the chat's title and the profile
// (drawn by IlvStreakBadge in Display: in color once today counts, gray while it does not yet).
// Copied into submodules/TelegramCore/Sources/ by ci/prepare.py. ChatListItem asks `shown` while
// laying out a private chat (edit "streak-title"); the chat's title and the profile ask `info`
// (edits "streak-chat-title-*" and "streak-profile-*"). They update on `didChangeNotification`.
//
// The count comes from the messages stored on this phone. A chat is read back from its newest
// message, a day at a time, until a day where one of you did not write; the result is kept, so
// the next reading stops where the kept streak ends. Reading happens in short Postbox
// transactions of a few hundred messages, so it never holds the database for long. The newest
// message of a chat, which the row already has, updates today's state at once.
//
// When a streak is about to end (yesterday counted, today not yet), one local notification at
// 20:00 reminds about it, if that is enabled. It names nobody, since the lock screen shows it: only
// how many streaks end at midnight. Hidden and locked chats are left out of it. Nothing here leaves
// the phone; the fake passcode wipes it (`wipe`).
//
// Each streak's flame can be dressed up on its own screen (IlvStreakPet in PeerInfoScreen): a
// name, a color, which the flame next to the name takes too, and things to wear, which unlock as
// the streak grows. That is kept here too (`pet`), per person, only on this phone.

import Foundation
import Postbox
import SwiftSignalKit
import UserNotifications

public enum IlvStreaks {
    public static let didChangeNotification = Notification.Name("ilvtg.streaksChanged")

    /// What is shown: the days in a row, and whether today already counts (otherwise the streak
    /// ends at midnight unless you both write).
    public struct Info: Equatable {
        public let count: Int
        public let isActiveToday: Bool
    }

    /// Shorter streaks are not shown.
    public static let minimumShown = 3

    private static let storeKey = "ilvtg.streaks"
    private static let batchSize = 300
    private static let maxScannedMessages = 30000

    /// One chat's streak. `endDay`: the last day of the current run of days on which both wrote,
    /// `count`: the days in it. `maskDay`/`mask`: who wrote on the newest day seen (1 them, 2 you).
    /// `scannedTop`/`scannedDay`: the newest message and the day at the last full reading.
    private struct State: Equatable {
        var endDay: Int = -1
        var count: Int = 0
        var maskDay: Int = -1
        var mask: Int = 0
        var scannedTop: Int32 = 0
        var scannedDay: Int = -1

        init() {
        }

        init?(_ values: [Int]) {
            guard values.count == 6 else {
                return nil
            }
            self.endDay = values[0]
            self.count = values[1]
            self.maskDay = values[2]
            self.mask = values[3]
            self.scannedTop = Int32(clamping: values[4])
            self.scannedDay = values[5]
        }

        var values: [Int] {
            return [self.endDay, self.count, self.maskDay, self.mask, Int(self.scannedTop), self.scannedDay]
        }
    }

    private final class Box {
        let lock = NSLock()
        var loaded = false
        var states: [Int64: State] = [:]
        var scanning: Set<Int64> = []
        var rescan: Set<Int64> = []
        var saveScheduled = false
        var reminderSignature = ""
        /// After the fake passcode's wipe nothing is read or kept again until the app restarts.
        var frozen = false
        var pets: [Int64: Pet] = [:]
        var petsLoaded = false
    }
    private static let box = Box()

    public static var isEnabled: Bool {
        return IlvPrivacy.isEnabled(.showStreaks)
    }

    /// The local calendar day of a timestamp.
    static func day(_ timestamp: Int32) -> Int {
        let seconds = Int(timestamp) + TimeZone.current.secondsFromGMT()
        return seconds >= 0 ? seconds / 86400 : (seconds - 86399) / 86400
    }

    private static func today() -> Int {
        return day(Int32(clamping: Int(Date().timeIntervalSince1970)))
    }

    private static func loadIfNeeded() {
        if box.loaded {
            return
        }
        box.loaded = true
        if let stored = IlvStore.shared.dictionary(forKey: storeKey) {
            for (key, value) in stored {
                if let peerId = Int64(key), let values = value as? [Int], let state = State(values) {
                    box.states[peerId] = state
                }
            }
        }
        // Reminders of a test build named the person, one per chat.
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: box.states.keys.map { "ilvtg.streak.\($0)" })
    }

    /// Forgets every streak and the reminder (the fake passcode's wipe; IlvStore's copy goes with
    /// the "ilvtg.streaks" prefix).
    static func wipe() {
        box.lock.lock()
        box.states = [:]
        box.rescan = []
        box.reminderSignature = ""
        box.loaded = true
        box.frozen = true
        box.pets = [:]
        box.petsLoaded = true
        box.lock.unlock()
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: [reminderIdentifier])
    }

    private static func scheduleSave() {
        if box.saveScheduled {
            return
        }
        box.saveScheduled = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: {
            box.lock.lock()
            box.saveScheduled = false
            let today = IlvStreaks.today()
            var stored: [String: [Int]] = [:]
            for (peerId, state) in box.states where state.endDay >= today - 1 || state.maskDay >= today - 1 {
                stored[String(peerId)] = state.values
            }
            box.lock.unlock()
            IlvStore.shared.set(stored, forKey: storeKey)
        })
    }

    /// What a chat list row shows after the name. Nil when there is no streak of at least
    /// `minimumShown` days or the feature is off. `topTimestamp`/`topIncoming`: the chat's newest
    /// message, nil when it has none. Also starts a reading of the chat when its newest message
    /// changed since the last one. Safe off the main thread.
    public static func shown(postbox: Postbox, peerId: PeerId, title: String, topTimestamp: Int32?, topIncoming: Bool) -> Info? {
        if !IlvStreaks.isEnabled {
            return nil
        }
        let key = peerId.toInt64()
        let today = IlvStreaks.today()
        var needsScan = false
        box.lock.lock()
        loadIfNeeded()
        if box.frozen {
            box.lock.unlock()
            return nil
        }
        var state = box.states[key] ?? State()
        let previous = state
        if let topTimestamp = topTimestamp {
            IlvStreaks.observe(&state, day: day(topTimestamp), incoming: topIncoming)
            if state.scannedDay != today || state.scannedTop < topTimestamp {
                needsScan = true
            }
        }
        let changed = state != previous
        if changed {
            box.states[key] = state
            scheduleSave()
        }
        box.lock.unlock()
        let info = IlvStreaks.info(state, today: today)
        if changed {
            IlvStreaks.updateReminder(today: today)
            // The chat's title and the profile follow; the rows ask again and find no change.
            if info != IlvStreaks.info(previous, today: today) {
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: didChangeNotification, object: nil)
                }
            }
        }
        if needsScan {
            IlvStreaks.scan(postbox: postbox, peerId: peerId, topTimestamp: topTimestamp ?? 0)
        }
        return info
    }

    /// The streak with a person as last read, for the chat's title and the profile. Reads the chat
    /// when it was not read today yet. Safe off the main thread.
    public static func info(account: Account, peerId: PeerId) -> Info? {
        if !IlvStreaks.isEnabled {
            return nil
        }
        let postbox = account.postbox
        let key = peerId.toInt64()
        let today = IlvStreaks.today()
        box.lock.lock()
        loadIfNeeded()
        if box.frozen {
            box.lock.unlock()
            return nil
        }
        let state = box.states[key]
        box.lock.unlock()
        if state == nil || state?.scannedDay != today {
            IlvStreaks.scan(postbox: postbox, peerId: peerId, topTimestamp: 0)
        }
        return state.flatMap { IlvStreaks.info($0, today: today) }
    }

    /// Who wrote today, for the flame's screen: you, and the other person.
    public static func wroteToday(peerId: PeerId) -> (mine: Bool, theirs: Bool) {
        let today = IlvStreaks.today()
        box.lock.lock()
        defer {
            box.lock.unlock()
        }
        loadIfNeeded()
        guard !box.frozen, let state = box.states[peerId.toInt64()], state.maskDay == today else {
            return (false, false)
        }
        return ((state.mask & 2) != 0, (state.mask & 1) != 0)
    }

    /// How a streak's flame looks: its name and color, and what it wears. Empty values are the
    /// defaults; the screen knows the choices.
    public struct Pet: Equatable {
        public var name: String
        public var color: String
        public var hat: String
        public var face: String
        public var item: String

        public init(name: String = "", color: String = "", hat: String = "", face: String = "", item: String = "") {
            self.name = name
            self.color = color
            self.hat = hat
            self.face = face
            self.item = item
        }

        init(_ values: [String: String]) {
            self.init(name: values["name"] ?? "", color: values["color"] ?? "", hat: values["hat"] ?? "", face: values["face"] ?? "", item: values["item"] ?? "")
        }

        var values: [String: String] {
            return ["name": self.name, "color": self.color, "hat": self.hat, "face": self.face, "item": self.item].filter { !$0.value.isEmpty }
        }
    }

    /// Under the "ilvtg.streaks" prefix, so the fake passcode's wipe takes it too.
    private static let petsKey = "ilvtg.streaks.pets"

    private static func loadPetsIfNeeded() {
        if box.petsLoaded || !IlvStore.shared.isReady {
            return
        }
        box.petsLoaded = true
        if let stored = IlvStore.shared.dictionary(forKey: petsKey) {
            for (key, value) in stored {
                if let peerId = Int64(key), let values = value as? [String: String] {
                    box.pets[peerId] = Pet(values)
                }
            }
        }
    }

    /// The look of the flame with a person. Safe off the main thread.
    public static func pet(peerId: PeerId) -> Pet {
        box.lock.lock()
        defer {
            box.lock.unlock()
        }
        loadPetsIfNeeded()
        if box.frozen {
            return Pet()
        }
        return box.pets[peerId.toInt64()] ?? Pet()
    }

    /// Keeps a new look, and the rows, the chat's title and the profile draw the flame again.
    public static func setPet(_ pet: Pet, peerId: PeerId) {
        box.lock.lock()
        loadPetsIfNeeded()
        if box.frozen || !box.petsLoaded {
            box.lock.unlock()
            return
        }
        let key = peerId.toInt64()
        if box.pets[key] == pet {
            box.lock.unlock()
            return
        }
        if pet == Pet() {
            box.pets.removeValue(forKey: key)
        } else {
            box.pets[key] = pet
        }
        var stored: [String: [String: String]] = [:]
        for (peerId, pet) in box.pets {
            stored[String(peerId)] = pet.values
        }
        box.lock.unlock()
        IlvStore.shared.set(stored, forKey: petsKey)
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: didChangeNotification, object: nil)
        }
    }

    private static func info(_ state: State, today: Int) -> Info? {
        guard state.endDay >= today - 1, state.count >= minimumShown else {
            return nil
        }
        return Info(count: state.count, isActiveToday: state.endDay == today)
    }

    /// Today's state from one message: who wrote on its day, and the run when both did.
    private static func observe(_ state: inout State, day: Int, incoming: Bool) {
        if day < state.maskDay {
            return
        }
        if day > state.maskDay {
            state.maskDay = day
            state.mask = 0
        }
        state.mask |= incoming ? 1 : 2
        if state.mask == 3 && state.endDay != day {
            if state.endDay == day - 1 {
                state.count += 1
            } else {
                state.count = 1
            }
            state.endDay = day
        }
    }

    /// The reading of one chat, newest message first, a day at a time.
    private final class Scan {
        let today: Int
        let kept: State?
        var cursor: MessageIndex?
        var scanned = 0
        var currentDay = Int.min
        var currentMask = 0
        var latestDay: Int?
        var latestMask = 0
        var endDay = -1
        var count = 0
        var expected = 0
        var finished = false
        /// The newest message's time.
        var top: Int32 = 0

        init(today: Int, kept: State?) {
            self.today = today
            self.kept = kept
        }

        /// Takes the finished day; false when the streak cannot go further back.
        func finish(day: Int, mask: Int) -> Bool {
            if self.latestDay == nil {
                self.latestDay = day
                self.latestMask = mask
            }
            if self.endDay == -1 {
                if mask == 3 && day >= self.today - 1 {
                    self.endDay = day
                    self.count = 1
                    self.expected = day - 1
                    if let kept = self.kept, kept.scannedDay >= 0, kept.endDay == day, kept.count > 0 {
                        self.count = kept.count
                        return false
                    }
                    return true
                }
                // Today may still be in progress; the streak can end yesterday.
                return day == self.today
            }
            if day == self.expected && mask == 3 {
                if let kept = self.kept, kept.scannedDay >= 0, kept.endDay == day, kept.count > 0 {
                    self.count += kept.count
                    return false
                }
                self.count += 1
                self.expected = day - 1
                return true
            }
            return false
        }

        /// Takes one message; false when the reading is over.
        func take(timestamp: Int32, incoming: Bool) -> Bool {
            let day = IlvStreaks.day(timestamp)
            if day != self.currentDay {
                if self.currentDay != Int.min && !self.finish(day: self.currentDay, mask: self.currentMask) {
                    return false
                }
                self.currentDay = day
                self.currentMask = 0
            }
            self.currentMask |= incoming ? 1 : 2
            return true
        }

        /// The end of the stored history.
        func end() {
            if self.currentDay != Int.min {
                let _ = self.finish(day: self.currentDay, mask: self.currentMask)
            }
        }
    }

    private static func scan(postbox: Postbox, peerId: PeerId, topTimestamp: Int32) {
        let key = peerId.toInt64()
        box.lock.lock()
        if box.scanning.contains(key) {
            box.rescan.insert(key)
            box.lock.unlock()
            return
        }
        box.scanning.insert(key)
        let kept = box.states[key]
        box.lock.unlock()

        let scan = Scan(today: IlvStreaks.today(), kept: kept)
        IlvStreaks.continueScan(scan, postbox: postbox, peerId: peerId, topTimestamp: topTimestamp)
    }

    private static func continueScan(_ scan: Scan, postbox: Postbox, peerId: PeerId, topTimestamp: Int32) {
        let _ = (postbox.transaction { transaction -> Void in
            let namespace = Namespaces.Message.Cloud
            let lowerBound = MessageIndex.lowerBound(peerId: peerId, namespace: namespace)
            let from = scan.cursor ?? MessageIndex.upperBound(peerId: peerId, namespace: namespace)
            let messages = transaction.getMessages(peerId: peerId, namespace: namespace, from: from, includeFrom: false, to: lowerBound, limit: IlvStreaks.batchSize)
            if messages.isEmpty {
                scan.end()
                scan.finished = true
                return
            }
            if scan.top == 0, let first = messages.first {
                scan.top = first.timestamp
            }
            for message in messages {
                scan.cursor = message.index
                scan.scanned += 1
                if message.media.contains(where: { $0 is TelegramMediaAction }) {
                    continue
                }
                if !scan.take(timestamp: message.timestamp, incoming: message.flags.contains(.Incoming)) {
                    scan.finished = true
                    return
                }
            }
            if scan.scanned >= IlvStreaks.maxScannedMessages {
                scan.end()
                scan.finished = true
            }
        }
        |> deliverOnMainQueue).start(completed: {
            if scan.finished {
                IlvStreaks.complete(scan, postbox: postbox, peerId: peerId, topTimestamp: topTimestamp)
            } else {
                IlvStreaks.continueScan(scan, postbox: postbox, peerId: peerId, topTimestamp: topTimestamp)
            }
        })
    }

    private static func complete(_ scan: Scan, postbox: Postbox, peerId: PeerId, topTimestamp: Int32) {
        let key = peerId.toInt64()
        var state = State()
        state.endDay = scan.endDay
        state.count = scan.endDay >= 0 ? scan.count : 0
        state.maskDay = scan.latestDay ?? -1
        state.mask = scan.latestMask
        state.scannedTop = max(topTimestamp, scan.top)
        state.scannedDay = scan.today

        box.lock.lock()
        if box.frozen {
            box.scanning.remove(key)
            box.lock.unlock()
            return
        }
        let previous = box.states[key]
        box.states[key] = state
        box.scanning.remove(key)
        let again = box.rescan.remove(key) != nil
        scheduleSave()
        box.lock.unlock()

        let today = IlvStreaks.today()
        if previous.flatMap({ IlvStreaks.info($0, today: today) }) != IlvStreaks.info(state, today: today) {
            NotificationCenter.default.post(name: didChangeNotification, object: nil)
        }
        IlvStreaks.updateReminder(today: today)
        if again {
            IlvStreaks.scan(postbox: postbox, peerId: peerId, topTimestamp: topTimestamp)
        }
    }

    private static let reminderIdentifier = "ilvtg.streaks.reminder"

    /// Schedules or removes the reminder again, after its settings changed.
    public static func refreshReminder() {
        box.lock.lock()
        loadIfNeeded()
        box.reminderSignature = "-"
        box.lock.unlock()
        IlvStreaks.updateReminder(today: IlvStreaks.today())
    }

    /// One notification at 20:00 today while some streak counted yesterday and not today yet;
    /// removed once none does. It says only how many streaks end and the longest one, never who:
    /// the lock screen shows it. Hidden and locked chats do not count here.
    private static func updateReminder(today: Int) {
        box.lock.lock()
        let states = box.states
        box.lock.unlock()

        var atRisk: [Int] = []
        if IlvStreaks.isEnabled && IlvPrivacy.isEnabled(.streakReminders) {
            for (key, state) in states where state.count >= minimumShown && state.endDay == today - 1 {
                let peerId = PeerId(key)
                if IlvHiddenChats.isHidden(peerId) || IlvChatLock.isLocked(peerId) {
                    continue
                }
                atRisk.append(state.count)
            }
        }
        let signature = atRisk.isEmpty ? "" : "\(today)/\(atRisk.count)/\(atRisk.max() ?? 0)"
        box.lock.lock()
        let unchanged = signature == box.reminderSignature
        box.reminderSignature = signature
        box.lock.unlock()
        if unchanged {
            return
        }

        let center = UNUserNotificationCenter.current()
        guard let longest = atRisk.max() else {
            center.removePendingNotificationRequests(withIdentifiers: [reminderIdentifier])
            return
        }
        var components = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        components.hour = 20
        components.minute = 0
        guard let fireDate = Calendar.current.date(from: components), fireDate > Date() else {
            return
        }
        let ru = (Locale.preferredLanguages.first ?? "").hasPrefix("ru")
        let content = UNMutableNotificationContent()
        if atRisk.count == 1 {
            content.title = ru ? "Стрик сгорит в полночь" : "A streak ends at midnight"
            content.body = ru ? "🔥\(longest): сегодня вы ещё не переписывались." : "🔥\(longest): you haven't written to each other today."
        } else {
            content.title = ru ? "Стрики сгорят в полночь" : "Streaks end at midnight"
            content.body = ru ? "\(atRisk.count) \(ruStreaks(atRisk.count)) — сегодня вы ещё не переписывались, самый длинный 🔥\(longest)." : "\(atRisk.count) streaks: you haven't written to each other today, the longest is 🔥\(longest)."
        }
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        center.add(UNNotificationRequest(identifier: reminderIdentifier, content: content, trigger: trigger), withCompletionHandler: nil)
    }

    private static func ruStreaks(_ n: Int) -> String {
        let tens = n % 100
        let ones = n % 10
        if tens >= 11 && tens <= 14 {
            return "стриков"
        }
        if ones == 1 {
            return "стрик"
        }
        if ones >= 2 && ones <= 4 {
            return "стрика"
        }
        return "стриков"
    }
}
