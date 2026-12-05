// ilvtg — extra items in the message context menu: the edit history of a message, reading the
// chat on demand while ghost mode is on for it, saving view-once media and voice messages,
// translation on the device, hiding the messages of a group member and deleting all of your own
// messages in a group.
// Copied into submodules/TelegramUI/Sources/Ilv/ by ci/prepare.py and added to the menu by the
// edit "message-context-actions".

import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import ContextUI
import PresentationDataUtils
import UndoUI
import AppBundle
import ChatControllerInteraction
import SettingsUI
import ConvertOpusToAAC
import SaveToCameraRoll

private func ilvEditHistoryText(message: EngineRawMessage, versions: [IlvEditVersion], strings: IlvStrings) -> String {
    let formatter = DateFormatter()
    formatter.dateStyle = .short
    formatter.timeStyle = .short
    var parts: [String] = []
    for version in versions {
        let date = formatter.string(from: Date(timeIntervalSince1970: TimeInterval(version.date)))
        parts.append("\(date)\n\(version.text)")
    }
    parts.append(strings.t("Сейчас", "Now") + "\n" + message.text)
    return parts.joined(separator: "\n\n")
}

func ilvMessageContextActions(context: AccountContext, message: EngineRawMessage, controllerInteraction: ChatControllerInteraction) -> [ContextMenuItem] {
    let strings = IlvStrings()
    var items: [ContextMenuItem] = []

    let versions = IlvEditHistory.versions(message.id)
    if !versions.isEmpty {
        items.append(.action(ContextMenuActionItem(text: strings.t("История изменений", "Edit history"), icon: { theme in
            return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Edit"), color: theme.actionSheet.primaryTextColor)
        }, action: { _, f in
            f(.default)
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            let text = ilvEditHistoryText(message: message, versions: versions, strings: strings)
            controllerInteraction.presentController(textAlertController(context: context, title: strings.t("История изменений", "Edit history"), text: text, actions: [
                TextAlertAction(type: .genericAction, title: strings.t("Копировать", "Copy"), action: {
                    UIPasteboard.general.string = text
                }),
                TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})
            ]), nil)
        })))
    }

    if message.flags.contains(.Incoming), message.id.namespace == Namespaces.Message.Cloud, IlvGhost.isEnabled(for: message.id.peerId, scope: context.account.ilvGhostScope) {
        items.append(.action(ContextMenuActionItem(text: strings.t("Отметить чат прочитанным", "Mark chat as read"), icon: { theme in
            return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Read"), color: theme.actionSheet.primaryTextColor)
        }, action: { _, f in
            f(.default)
            let _ = (ilvMarkChatReadOnServer(account: context.account, peerId: message.id.peerId)
            |> deliverOnMainQueue).startStandalone(next: { success in
                let text = success ? strings.t("Собеседник увидит, что вы прочитали чат", "The chat is marked as read for the sender") : strings.t("Не удалось отметить чат прочитанным", "Couldn't mark the chat as read")
                controllerInteraction.displayUndo(.info(title: nil, text: text, timeout: nil, customUndoText: nil))
            })
        })))
    }

    // View-once and self-destructing photos and videos have no "Save" in Telegram's own menu.
    if IlvPrivacy.isEnabled(.ignoreCopyProtection), message.minAutoremoveOrClearTimeout != nil, let media = message.media.first(where: { media in
        if media is TelegramMediaImage {
            return true
        }
        if let file = media as? TelegramMediaFile, file.isVideo {
            return true
        }
        return false
    }) {
        items.append(.action(ContextMenuActionItem(text: strings.t("Сохранить в галерею", "Save to Gallery"), icon: { theme in
            return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Save"), color: theme.actionSheet.primaryTextColor)
        }, action: { _, f in
            f(.default)
            let _ = (saveToCameraRoll(context: context, userLocation: .peer(message.id.peerId), mediaReference: .message(message: MessageReference(message), media: media))
            |> deliverOnMainQueue).startStandalone(completed: {
                controllerInteraction.displayUndo(.info(title: nil, text: strings.t("Сохранено в галерею", "Saved to Gallery"), timeout: nil, customUndoText: nil))
            })
        })))
    }

    if ilvCanTranslateOnDevice, !message.text.isEmpty {
        let text = message.text
        items.append(.action(ContextMenuActionItem(text: strings.t("Перевести на устройстве", "Translate on device"), icon: { theme in
            return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Translate"), color: theme.actionSheet.primaryTextColor)
        }, action: { _, f in
            f(.default)
            let _ = ilvTranslateOnDevice(context: context, text: text)
        })))
    }

    items.append(.action(ContextMenuActionItem(text: strings.t("Статистика чата", "Chat statistics"), icon: { theme in
        return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Statistics"), color: theme.actionSheet.primaryTextColor)
    }, action: { _, f in
        f(.default)
        let peerId = message.id.peerId
        let _ = (ilvChatStatistics(account: context.account, peerId: peerId)
        |> deliverOnMainQueue).startStandalone(next: { text in
            controllerInteraction.presentController(textAlertController(context: context, title: strings.t("Статистика чата", "Chat statistics"), text: text, actions: [
                TextAlertAction(type: .genericAction, title: strings.t("Копировать", "Copy"), action: {
                    UIPasteboard.general.string = text
                }),
                TextAlertAction(type: .defaultAction, title: context.sharedContext.currentPresentationData.with { $0 }.strings.Common_OK, action: {})
            ]), nil)
        })
    })))

    let namespace = message.id.peerId.namespace
    if message.flags.contains(.Incoming), namespace == Namespaces.Peer.CloudGroup || namespace == Namespaces.Peer.CloudChannel, let author = message.author, author.id != message.id.peerId, author.id.namespace == Namespaces.Peer.CloudUser {
        items.append(.action(ContextMenuActionItem(text: strings.t("Скрывать сообщения автора", "Hide messages from this person"), icon: { theme in
            return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/EyeLocked"), color: theme.actionSheet.primaryTextColor)
        }, action: { _, f in
            f(.default)
            IlvFilter.setHidden(userId: author.id, true)
            controllerInteraction.displayUndo(.info(title: nil, text: strings.t("Сообщения скрыты на этом устройстве. Вернуть: Настройки → ilvtg → Сообщения → Фильтры.", "Messages hidden on this device. Undo in Settings → ilvtg → Messages → Filters."), timeout: nil, customUndoText: nil))
        })))
    }

    if !message.flags.contains(.Incoming), message.id.namespace == Namespaces.Message.Cloud, ilvIsGroupChat(message) {
        items.append(.action(ContextMenuActionItem(text: strings.t("Удалить все мои сообщения здесь", "Delete all my messages here"), textColor: .destructive, icon: { theme in
            return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Delete"), color: theme.contextMenu.destructiveColor)
        }, action: { _, f in
            f(.default)
            let peerId = message.id.peerId
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            controllerInteraction.presentController(textAlertController(context: context, title: strings.t("Удалить все ваши сообщения?", "Delete all your messages?"), text: strings.t("Все сообщения, которые вы отправили в эту группу, будут удалены у всех участников. Отменить это нельзя.", "Every message you sent to this group will be deleted for everyone. This can't be undone."), actions: [
                TextAlertAction(type: .genericAction, title: presentationData.strings.Common_Cancel, action: {}),
                TextAlertAction(type: .destructiveAction, title: strings.t("Удалить", "Delete"), action: {
                    controllerInteraction.displayUndo(.info(title: nil, text: strings.t("Ищу ваши сообщения…", "Looking for your messages…"), timeout: nil, customUndoText: nil))
                    let _ = (ilvDeleteOwnMessages(context: context, peerId: peerId)
                    |> deliverOnMainQueue).startStandalone(next: { count in
                        let text = count == 0 ? strings.t("Ваших сообщений здесь не найдено", "No messages of yours found here") : strings.t("Удалено сообщений: \(count)", "Messages deleted: \(count)")
                        controllerInteraction.displayUndo(.info(title: nil, text: text, timeout: nil, customUndoText: nil))
                    })
                })
            ]), nil)
        })))
    }

    if let file = message.media.first(where: { $0 is TelegramMediaFile }) as? TelegramMediaFile, file.isVoice {
        items.append(.action(ContextMenuActionItem(text: strings.t("Сохранить как M4A", "Save as M4A"), icon: { theme in
            return generateTintedImage(image: UIImage(bundleImageName: "Chat/Context Menu/Download"), color: theme.actionSheet.primaryTextColor)
        }, action: { _, f in
            f(.default)
            ilvExportVoiceMessage(context: context, message: message, file: file, controllerInteraction: controllerInteraction)
        })))
    }

    return items
}

private func ilvIsGroupChat(_ message: EngineRawMessage) -> Bool {
    let peerId = message.id.peerId
    if peerId.namespace == Namespaces.Peer.CloudGroup {
        return true
    }
    if peerId.namespace == Namespaces.Peer.CloudChannel, let channel = message.peers[peerId] as? TelegramChannel, case .group = channel.info {
        return true
    }
    return false
}

/// Finds every message this account sent to the chat with the server search (old messages are
/// often not in the local history, and a group upgraded from a basic group is searched too) and
/// deletes them for everyone. Returns how many were deleted.
private func ilvDeleteOwnMessages(context: AccountContext, peerId: EnginePeer.Id) -> Signal<Int, NoError> {
    let accountPeerId = context.account.peerId
    let location: SearchMessagesLocation = .peer(peerId: peerId, fromId: accountPeerId, tags: nil, reactions: nil, threadId: nil, minDate: nil, maxDate: nil)
    func collect(state: SearchMessagesState?, found: Set<EngineMessage.Id>, page: Int) -> Signal<Set<EngineMessage.Id>, NoError> {
        return context.engine.messages.searchMessages(location: location, query: "", state: state, limit: 100)
        |> take(1)
        |> mapToSignal { result, nextState -> Signal<Set<EngineMessage.Id>, NoError> in
            var updated = found
            for message in result.messages where message.id.namespace == Namespaces.Message.Cloud && message.author?.id == accountPeerId {
                updated.insert(message.id)
            }
            // Stop when the server has nothing more, or when a page brought nothing new.
            if result.completed || (page > 0 && updated.count == found.count) || page >= 500 {
                return .single(updated)
            }
            return collect(state: nextState, found: updated, page: page + 1)
        }
    }
    return collect(state: nil, found: Set(), page: 0)
    |> mapToSignal { ids -> Signal<Int, NoError> in
        if ids.isEmpty {
            return .single(0)
        }
        return context.engine.messages.deleteMessagesInteractively(messageIds: Array(ids), type: .forEveryone)
        |> take(1)
        |> map { _ -> Int in
            return ids.count
        }
    }
}

/// Downloads the voice message if needed, converts it from Opus to AAC and opens the share sheet
/// with an .m4a file.
private func ilvExportVoiceMessage(context: AccountContext, message: EngineRawMessage, file: TelegramMediaFile, controllerInteraction: ChatControllerInteraction) {
    let strings = IlvStrings()
    let fetch = messageMediaFileInteractiveFetched(context: context, message: message, file: file, userInitiated: true)
    let signal: Signal<String?, NoError> = context.engine.resources.data(id: EngineMediaResource.Id(file.resource.id))
    |> filter { $0.isComplete }
    |> take(1)
    |> mapToSignal { data -> Signal<String?, NoError> in
        return convertOpusToAAC(sourcePath: data.path, allocateTempFile: {
            return EngineTempBox.shared.tempFile(fileName: "audio.m4a").path
        })
    }
    let fetchDisposable = fetch.start()
    let _ = (signal
    |> timeout(60.0, queue: Queue.mainQueue(), alternate: .single(nil))
    |> deliverOnMainQueue).startStandalone(next: { path in
        fetchDisposable.dispose()
        guard let path = path else {
            controllerInteraction.displayUndo(.info(title: nil, text: strings.t("Не удалось сохранить голосовое", "Couldn't save the voice message"), timeout: nil, customUndoText: nil))
            return
        }
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let name = strings.t("Голосовое", "Voice") + " " + formatter.string(from: Date(timeIntervalSince1970: TimeInterval(message.timestamp))) + ".m4a"
        let target = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(name)
        try? FileManager.default.removeItem(at: target)
        guard (try? FileManager.default.copyItem(at: URL(fileURLWithPath: path), to: target)) != nil else {
            return
        }
        try? FileManager.default.removeItem(atPath: path)
        let activityController = UIActivityViewController(activityItems: [target], applicationActivities: nil)
        activityController.completionWithItemsHandler = { _, _, _, _ in
            try? FileManager.default.removeItem(at: target)
        }
        context.sharedContext.applicationBindings.presentNativeController(activityController)
    })
}
