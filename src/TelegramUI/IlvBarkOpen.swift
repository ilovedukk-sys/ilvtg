// ilvtg — where a tapped Bark notification leads (1.3). The notification opens ilvtg through its own
// URL scheme, ilvtg:// (IlvBark puts it in the Bark address; the official app answers to tg://, so
// with both apps installed tg:// may open the wrong one). The push itself carries nothing readable,
// so the app finds the chat on the device: it first catches up with the server, then opens the
// newest chat with unread messages that is not muted (Telegram sends no web pushes for muted chats).
//
// Copied into submodules/TelegramUI/Sources/Ilv/ by ci/prepare.py; AppDelegate calls it for
// ilvtg:// links (edit "bark-open") and opens the chat it finds.

import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext

/// The newest unread chat of one account that is not muted and not hidden, with the time of its
/// last message, or nil when there is none.
func ilvBarkNewestUnread(context: AccountContext) -> Signal<(EnginePeer.Id, Int32)?, NoError> {
    // The message the notification was about may not be on the device yet: wait until everything
    // the server had queued has been processed, but not for long when there is no network.
    let caughtUp: Signal<Void, NoError> = context.account.stateManager.pollStateUpdateCompletion()
    |> take(1)
    |> map { _ -> Void in
        return Void()
    }
    |> timeout(6.0, queue: Queue.concurrentDefaultQueue(), alternate: .single(Void()))

    return caughtUp
    |> mapToSignal { _ -> Signal<(EnginePeer.Id, Int32)?, NoError> in
        let lists = [EngineChatList.Group.root, EngineChatList.Group.archive].map { group -> Signal<(EnginePeer.Id, Int32)?, NoError> in
            return context.engine.messages.chatList(group: group, count: 50)
            |> filter { chatList in
                return !chatList.isLoading
            }
            |> take(1)
            |> map { chatList -> (EnginePeer.Id, Int32)? in
                return ilvBarkNewestUnreadItem(in: chatList)
            }
            |> timeout(4.0, queue: Queue.concurrentDefaultQueue(), alternate: .single(nil))
        }
        return combineLatest(lists)
        |> take(1)
        |> map { found -> (EnginePeer.Id, Int32)? in
            return found.compactMap { $0 }.max(by: { lhs, rhs in
                return lhs.1 < rhs.1
            })
        }
    }
}

private func ilvBarkNewestUnreadItem(in chatList: EngineChatList) -> (EnginePeer.Id, Int32)? {
    var newest: (EnginePeer.Id, Int32)?
    for item in chatList.items {
        guard case let .chatList(peerId) = item.id else {
            continue
        }
        guard !item.isMuted, let readCounters = item.readCounters, readCounters.isUnread else {
            continue
        }
        if IlvHiddenChats.isHidden(peerId) {
            continue
        }
        let timestamp = item.messages.map { $0.timestamp }.max() ?? 0
        if let current = newest, current.1 >= timestamp {
            continue
        }
        newest = (peerId, timestamp)
    }
    return newest
}
