// ilvtg — notifications without push. A sideloaded build has no push certificate, so Telegram's
// servers cannot wake the app. Instead the app posts a notification itself for every new message
// that arrives while it is not on screen: in the seconds after it is closed, and whenever iOS lets
// it refresh in the background (Background App Refresh, a few times an hour at best — iOS decides
// how often). Copied into submodules/TelegramUI/Sources/Ilv/ by ci/prepare.py; ApplicationContext
// hands it new messages (edit "local-notifications-post") and AppDelegate registers the refresh
// task at launch (edit "local-notifications-refresh").

import Foundation
import UIKit
import UserNotifications
import BackgroundTasks
import SwiftSignalKit
import TelegramCore
import AccountContext
import TelegramPresentationData

private func ilvNotificationT(_ ru: String, _ en: String) -> String {
    return (Locale.preferredLanguages.first ?? "").hasPrefix("ru") ? ru : en
}

private final class IlvOnce {
    private let lock = NSLock()
    private var done = false

    /// True the first time only.
    func claim() -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        if self.done {
            return false
        }
        self.done = true
        return true
    }
}

enum IlvLocalNotifications {
    private static let identifierPrefix = "ilvtg.msg."
    private static var observers: [NSObjectProtocol] = []
    private static var refreshTaskId: String?

    // MARK: - Posting

    /// New messages from ApplicationContext while the app is not active. Engine types only: TelegramUI
    /// code here must not import Postbox, so the caller wraps each message in EngineMessage.
    static func post(context: AccountContext, messageList: [([EngineMessage], Bool, MessageHistoryThreadData?)]) {
        guard IlvPrivacy.isEnabled(.localNotifications) else {
            return
        }
        let appLock = context.sharedContext.appLockContext
        let _ = (combineLatest(appLock.isPasscodeLocked |> take(1), appLock.autolockDeadline |> take(1))
        |> deliverOnMainQueue).start(next: { isLocked, autolockDeadline in
            // With an app passcode the notification says only that something came, like the lock
            // screen of the app itself.
            let hideContent = isLocked || autolockDeadline != nil || !IlvPrivacy.isEnabled(.localNotificationPreviews)
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            for (messages, notify, threadData) in messageList {
                guard notify, let message = messages.first else {
                    continue
                }
                guard let content = self.content(context: context, message: message, count: messages.count, threadData: threadData, hideContent: hideContent, presentationData: presentationData) else {
                    continue
                }
                let identifier = "\(self.identifierPrefix)\(message.id.peerId.toInt64()).\(message.id.namespace).\(message.id.id)"
                UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil), withCompletionHandler: nil)
            }
        })
    }

    private static func content(context: AccountContext, message: EngineMessage, count: Int, threadData: MessageHistoryThreadData?, hideContent: Bool, presentationData: PresentationData) -> UNMutableNotificationContent? {
        let peerId = message.id.peerId
        if !message.flags.contains(.Incoming) || peerId == context.account.peerId {
            return nil
        }
        if IlvHiddenChats.isHidden(peerId) || IlvFilter.hides(message._asMessage()) {
            return nil
        }
        if message.media.contains(where: { $0 is TelegramMediaAction }) {
            return nil
        }
        if let forwardInfo = message.forwardInfo, forwardInfo.flags.contains(.isImported) {
            return nil
        }
        let isMuted = message.attributes.contains(where: { attribute in
            if let attribute = attribute as? NotificationInfoMessageAttribute {
                return attribute.flags.contains(.muted)
            }
            return false
        })

        let content = UNMutableNotificationContent()
        var userInfo: [AnyHashable: Any] = [
            "peerId": peerId.toInt64(),
            "accountId": context.account.id.int64
        ]
        if threadData != nil, let threadId = message.threadId {
            userInfo["threadId"] = threadId
        }
        content.userInfo = userInfo
        content.threadIdentifier = "ilvtg.\(peerId.toInt64())"
        if !isMuted {
            content.sound = .default
        }

        if hideContent || IlvChatLock.isLocked(peerId) {
            content.title = "ilvtg"
            content.body = ilvNotificationT("Новое сообщение", "New message")
            return content
        }

        let chatPeer = message.enginePeers[peerId]
        let chatTitle = chatPeer?.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) ?? "ilvtg"
        var body = self.text(message: message, count: count)
        content.title = chatTitle
        if peerId.namespace != Namespaces.Peer.CloudUser && peerId.namespace != Namespaces.Peer.SecretChat {
            if let threadData = threadData {
                content.subtitle = threadData.info.title
            }
            if let author = message.author, author.id != peerId {
                let authorName = author.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
                if !authorName.isEmpty {
                    body = "\(authorName): \(body)"
                }
            }
        }
        if peerId.namespace == Namespaces.Peer.SecretChat {
            body = ilvNotificationT("Новое сообщение", "New message")
        }
        content.body = body
        return content
    }

    private static func text(message: EngineMessage, count: Int) -> String {
        if !message.text.isEmpty {
            return message.text
        }
        for media in message.media {
            if media is TelegramMediaImage {
                return count > 1 ? ilvNotificationT("Альбом: \(count)", "Album: \(count)") : ilvNotificationT("Фото", "Photo")
            } else if let file = media as? TelegramMediaFile {
                if file.isVoice {
                    return ilvNotificationT("Голосовое сообщение", "Voice message")
                } else if file.isInstantVideo {
                    return ilvNotificationT("Видеосообщение", "Video message")
                } else if file.isSticker || file.isAnimatedSticker {
                    return ilvNotificationT("Стикер", "Sticker")
                } else if file.isAnimated {
                    return "GIF"
                } else if file.isVideo {
                    return count > 1 ? ilvNotificationT("Альбом: \(count)", "Album: \(count)") : ilvNotificationT("Видео", "Video")
                } else if file.isMusic {
                    return ilvNotificationT("Музыка", "Music")
                } else {
                    return ilvNotificationT("Файл", "File")
                }
            } else if media is TelegramMediaPoll {
                return ilvNotificationT("Опрос", "Poll")
            } else if media is TelegramMediaMap {
                return ilvNotificationT("Геопозиция", "Location")
            } else if media is TelegramMediaContact {
                return ilvNotificationT("Контакт", "Contact")
            } else if media is TelegramMediaDice {
                return ilvNotificationT("Кубик", "Dice")
            }
        }
        return ilvNotificationT("Новое сообщение", "New message")
    }

    // MARK: - Background refresh

    /// AppDelegate, during launch: the refresh task, permission and cleanup observers.
    static func install(baseAppBundleId: String, wakeup: @escaping () -> Void) {
        let taskId = "\(baseAppBundleId).refresh"
        self.refreshTaskId = taskId
        BGTaskScheduler.shared.register(forTaskWithIdentifier: taskId, using: DispatchQueue.main) { task in
            self.scheduleRefresh()
            let once = IlvOnce()
            let finish: () -> Void = {
                if once.claim() {
                    task.setTaskCompleted(success: true)
                }
            }
            task.expirationHandler = finish
            guard IlvPrivacy.isEnabled(.localNotifications) else {
                finish()
                return
            }
            // The connection stays up for about 20 seconds: enough to fetch what came meanwhile,
            // which ApplicationContext then hands to post(...).
            wakeup()
            DispatchQueue.main.asyncAfter(deadline: .now() + 22.0, execute: {
                finish()
            })
        }

        let center = NotificationCenter.default
        self.observers.append(center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main, using: { _ in
            self.scheduleRefresh()
        }))
        self.observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main, using: { _ in
            self.removeDelivered()
        }))
        if IlvPrivacy.isEnabled(.localNotifications) {
            self.requestPermissionIfNeeded()
        }
    }

    /// The settings switch was turned on.
    static func didEnable() {
        self.requestPermissionIfNeeded()
        self.scheduleRefresh()
    }

    static func requestPermissionIfNeeded() {
        let center = UNUserNotificationCenter.current()
        center.getNotificationSettings(completionHandler: { settings in
            if settings.authorizationStatus == .notDetermined {
                center.requestAuthorization(options: [.alert, .sound, .badge], completionHandler: { _, _ in })
            }
        })
    }

    private static func scheduleRefresh() {
        guard let taskId = self.refreshTaskId, IlvPrivacy.isEnabled(.localNotifications) else {
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: taskId)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15.0 * 60.0)
        do {
            try BGTaskScheduler.shared.submit(request)
        } catch {
        }
    }

    /// Opening the app clears the notifications it posted itself: the chats are on screen now.
    private static func removeDelivered() {
        let center = UNUserNotificationCenter.current()
        center.getDeliveredNotifications(completionHandler: { notifications in
            let ids = notifications.map { $0.request.identifier }.filter { $0.hasPrefix(self.identifierPrefix) }
            if !ids.isEmpty {
                center.removeDeliveredNotifications(withIdentifiers: ids)
            }
        })
    }
}
