// ilvtg — features inspired by AyuGram, written for ilvtg (no third-party servers involved):
// sending in ghost mode, forwards from protected chats, reading a chat on demand while ghost mode
// is on, and the edit history of messages.
// Copied into submodules/TelegramCore/Sources/Ilv/ by ci/prepare.py.

import Foundation
import Postbox
import SwiftSignalKit
import MtProtoKit
internal import TelegramApi

// MARK: - Sending in ghost mode

private func ilvIsServiceMessage(_ message: EnqueueMessage) -> Bool {
    if case let .message(_, _, _, mediaReference, _, _, _, _, _, _) = message, mediaReference?.media is TelegramMediaAction {
        return true
    }
    return false
}

private func ilvIsUserScheduled(_ message: EnqueueMessage) -> Bool {
    if case let .message(_, attributes, _, _, _, _, _, _, _, _) = message {
        return attributes.contains(where: { $0 is OutgoingScheduleInfoMessageAttribute || $0 is OutgoingQuickReplyMessageAttribute })
    }
    return false
}

/// Edit "ghost-sending" runs this in enqueueMessages. In a chat where ghost mode hides reading,
/// "send silently" adds the no-sound flag to every message. ("Read after sending" waits for the
/// server to accept the message: `ilvReadAfterSent`.)
func ilvPrepareGhostMessages(account: Account, peerId: PeerId, messages: [(Bool, EnqueueMessage)]) -> Signal<[(Bool, EnqueueMessage)], NoError> {
    let scope = account.ilvGhostScope
    if peerId == account.peerId || peerId.namespace == Namespaces.Peer.SecretChat || !IlvGhost.isActive(.readReceipts, peerId: peerId, scope: scope) {
        return .single(messages)
    }
    if !IlvPrivacy.isEnabled(.ghostSilentSend, scope: scope) || !messages.contains(where: { !ilvIsServiceMessage($0.1) && !ilvIsUserScheduled($0.1) }) {
        return .single(messages)
    }
    return account.postbox.transaction { transaction -> Bool in
        // Posts in your own channel keep their notifications; reading a channel tells nobody.
        if let channel = transaction.getPeer(peerId) as? TelegramChannel, case .broadcast = channel.info {
            return false
        }
        return true
    }
    |> map { applies -> [(Bool, EnqueueMessage)] in
        if !applies {
            return messages
        }
        if !IlvPrivacy.isEnabled(.ghostSilentSend, scope: scope) {
            return messages
        }
        return messages.map { transformed, message -> (Bool, EnqueueMessage) in
            if ilvIsServiceMessage(message) {
                return (transformed, message)
            }
            return (transformed, message.withUpdatedAttributes { attributes in
                if attributes.contains(where: { ($0 as? NotificationInfoMessageAttribute)?.flags.contains(.muted) == true }) {
                    return attributes
                }
                return attributes.filter { !($0 is NotificationInfoMessageAttribute) } + [NotificationInfoMessageAttribute(flags: .muted)]
            })
        }
    }
}

/// Edit "ghost-read-after-send": PendingMessageManager calls this as soon as the server accepted
/// a message (or an album), never for one that failed or still waits in the queue. With "read after
/// sending" on, in a chat where ghost mode hides reading, the chat is read up to its last message:
/// the sender of what you answered sees it read, as if ghost mode were off for that moment.
func ilvReadAfterSent(postbox: Postbox, network: Network, stateManager: AccountStateManager, accountPeerId: PeerId, messages: [Message]) {
    guard let first = messages.first, first.id.peerId != accountPeerId else {
        return
    }
    let peerId = first.id.peerId
    let scope = network.ilvGhostScope
    guard IlvPrivacy.isEnabled(.ghostReadAfterSend, scope: scope), IlvGhost.isActive(.readReceipts, peerId: peerId, scope: scope) else {
        return
    }
    // Scheduled messages and quick replies are not "you were here now".
    if messages.contains(where: { message in
        return message.id.peerId != peerId || message.attributes.contains(where: { $0 is OutgoingScheduleInfoMessageAttribute || $0 is OutgoingQuickReplyMessageAttribute })
    }) {
        return
    }
    let _ = ilvReadChatOnServer(postbox: postbox, network: network, stateManager: stateManager, peerId: peerId).start()
}

/// Edit "ghost-reaction": a reaction in a chat where ghost mode hides reading marks it read.
func ilvAfterReaction(account: Account, messageIds: [MessageId], reactions: [UpdateMessageReaction]) {
    guard !reactions.isEmpty, let peerId = messageIds.first?.peerId, peerId != account.peerId else {
        return
    }
    let scope = account.ilvGhostScope
    if IlvPrivacy.isEnabled(.ghostReadAfterReaction, scope: scope) && IlvGhost.isActive(.readReceipts, peerId: peerId, scope: scope) {
        let _ = ilvReadChatOnServer(postbox: account.postbox, network: account.network, stateManager: account.stateManager, peerId: peerId).start()
    }
}

/// "Read everything here": clears the unread counters on this device without telling anyone. The
/// server keeps the chats unread, so the senders see no read marks and other devices still show
/// them unread. Returns how many chats were cleared.
public func ilvReadAllLocally(account: Account) -> Signal<Int, NoError> {
    return account.postbox.transaction { transaction -> Int in
        var count = 0
        for groupId in [PeerGroupId.root, Namespaces.PeerGroup.archive] {
            for peerId in transaction.getUnreadChatListPeerIds(groupId: groupId, filterPredicate: nil, additionalFilter: nil, stopOnFirstMatch: false) {
                guard let topId = transaction.getTopPeerMessageId(peerId: peerId, namespace: Namespaces.Message.Cloud) else {
                    continue
                }
                transaction.applyIncomingReadMaxId(topId)
                // The server's unread state must not bring the counters back.
                IlvGhostRead.record(peerId, maxIncomingReadId: topId.id)
                count += 1
            }
        }
        return count
    }
}

// MARK: - Protected content

/// The protection the server enforces, whatever the local bypass says.
private func ilvIsServerCopyProtected(transaction: Transaction, message: Message) -> Bool {
    if message.flags.contains(.CopyProtected) {
        return true
    }
    if let group = transaction.getPeer(message.id.peerId) as? TelegramGroup, group.flags.contains(.copyProtectionEnabled) {
        return true
    }
    if let channel = transaction.getPeer(message.id.peerId) as? TelegramChannel, channel.flags.contains(.copyProtectionEnabled) {
        return true
    }
    if let cachedUserData = transaction.getPeerCachedData(peerId: message.id.peerId) as? CachedUserData, cachedUserData.flags.contains(.copyProtectionEnabled) || cachedUserData.flags.contains(.myCopyProtectionEnabled) {
        return true
    }
    return false
}

/// The server refuses to forward messages from protected chats and to reuse their media. Such
/// forwards are sent as new messages instead: the text and formatting are copied, and photos,
/// videos, voice messages and files are downloaded and uploaded again as new files. Albums stay
/// grouped. A message that cannot be copied keeps its original forward request.
/// Edit "ghost-sending" runs this in enqueueMessages.
func ilvPrepareProtectedForwards(account: Account, messages: [(Bool, EnqueueMessage)]) -> Signal<[(Bool, EnqueueMessage)], NoError> {
    let hasForwards = messages.contains(where: { _, message in
        if case .forward = message {
            return true
        }
        return false
    })
    guard IlvPrivacy.isEnabled(.ignoreCopyProtection), hasForwards else {
        return .single(messages)
    }
    return account.postbox.transaction { transaction -> [Int: Message] in
        var sources: [Int: Message] = [:]
        for index in 0 ..< messages.count {
            if case let .forward(sourceId, _, _, _, _) = messages[index].1, let source = transaction.getMessage(sourceId), ilvIsServerCopyProtected(transaction: transaction, message: source) {
                sources[index] = source
            }
        }
        return sources
    }
    |> mapToSignal { sources -> Signal<[(Bool, EnqueueMessage)], NoError> in
        if sources.isEmpty {
            return .single(messages)
        }
        var groupingKeys: [Int64: Int64] = [:]
        var signals: [Signal<(Bool, EnqueueMessage), NoError>] = []
        for index in 0 ..< messages.count {
            let original = messages[index]
            guard let source = sources[index], case let .forward(_, threadId, grouping, attributes, correlationId) = original.1 else {
                signals.append(.single(original))
                continue
            }
            var localGroupingKey: Int64?
            if case .auto = grouping, let sourceKey = source.groupingKey {
                if let current = groupingKeys[sourceKey] {
                    localGroupingKey = current
                } else {
                    let value = Int64.random(in: 1 ... Int64.max)
                    groupingKeys[sourceKey] = value
                    localGroupingKey = value
                }
            }
            signals.append(ilvCopyProtectedMessage(account: account, source: source, threadId: threadId, attributes: attributes, correlationId: correlationId, localGroupingKey: localGroupingKey)
            |> map { copy -> (Bool, EnqueueMessage) in
                return copy ?? original
            })
        }
        return combineLatest(signals)
    }
}

private func ilvCopyProtectedMessage(account: Account, source: Message, threadId: Int64?, attributes: [MessageAttribute], correlationId: Int64?, localGroupingKey: Int64?) -> Signal<(Bool, EnqueueMessage)?, NoError> {
    var hideCaptions = false
    var outgoingAttributes: [MessageAttribute] = []
    for attribute in attributes {
        if let options = attribute as? ForwardOptionsMessageAttribute {
            hideCaptions = options.hideCaptions
        } else {
            outgoingAttributes.append(attribute)
        }
    }
    let media = source.media.first(where: { !($0 is TelegramMediaWebpage) })
    let text = hideCaptions && media != nil ? "" : source.text
    if !text.isEmpty, let entities = source.textEntitiesAttribute?.entities, !entities.isEmpty {
        outgoingAttributes.append(TextEntitiesMessageAttribute(entities: entities))
    }
    let messageAttributes = outgoingAttributes

    func makeMessage(_ mediaReference: AnyMediaReference?) -> (Bool, EnqueueMessage) {
        return (true, .message(text: text, attributes: messageAttributes, inlineStickers: [:], mediaReference: mediaReference, threadId: threadId, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: localGroupingKey, correlationId: correlationId, bubbleUpEmojiOrStickersets: []))
    }

    guard let media = media else {
        return .single(text.isEmpty ? nil : makeMessage(nil))
    }
    if let image = media as? TelegramMediaImage, let largest = largestImageRepresentation(image.representations) {
        return ilvLocalCopy(account: account, source: source, media: image, resource: largest.resource, size: nil)
        |> map { resource -> (Bool, EnqueueMessage)? in
            guard let resource = resource else {
                return nil
            }
            let copy = TelegramMediaImage(imageId: MediaId(namespace: Namespaces.Media.LocalImage, id: Int64.random(in: Int64.min ... Int64.max)), representations: [TelegramMediaImageRepresentation(dimensions: largest.dimensions, resource: resource, progressiveSizes: [], immediateThumbnailData: nil)], immediateThumbnailData: image.immediateThumbnailData, reference: nil, partialReference: nil, flags: [])
            return makeMessage(.standalone(media: copy))
        }
    } else if let file = media as? TelegramMediaFile {
        if file.isSticker || file.isAnimatedSticker || file.isVideoSticker || file.isCustomEmoji {
            // Stickers from packs are public documents and can be reused as they are.
            return .single(makeMessage(.standalone(media: file)))
        }
        return ilvLocalCopy(account: account, source: source, media: file, resource: file.resource, size: file.size)
        |> map { resource -> (Bool, EnqueueMessage)? in
            guard let resource = resource else {
                return nil
            }
            let copy = TelegramMediaFile(fileId: MediaId(namespace: Namespaces.Media.LocalFile, id: Int64.random(in: Int64.min ... Int64.max)), partialReference: nil, resource: resource, previewRepresentations: [], videoThumbnails: [], immediateThumbnailData: file.immediateThumbnailData, mimeType: file.mimeType, size: file.size, attributes: file.attributes, alternativeRepresentations: [])
            return makeMessage(.standalone(media: copy))
        }
    } else if media is TelegramMediaContact {
        return .single(makeMessage(.standalone(media: media)))
    } else if let map = media as? TelegramMediaMap, map.liveBroadcastingTimeout == nil {
        return .single(makeMessage(.standalone(media: map)))
    } else {
        return .single(nil)
    }
}

/// Downloads the resource if needed and copies it into a new local resource, which the pending
/// message manager uploads as a new file. nil if the download fails.
private func ilvLocalCopy(account: Account, source: Message, media: Media, resource: MediaResource, size: Int64?) -> Signal<TelegramMediaResource?, NoError> {
    let mediaBox = account.postbox.mediaBox
    let fetch = fetchedMediaResource(mediaBox: mediaBox, userLocation: .peer(source.id.peerId), userContentType: .other, reference: .media(media: .message(message: MessageReference(source), media: media), resource: resource))
    let completeData = mediaBox.resourceData(resource)
    |> filter { $0.complete }
    |> take(1)
    return Signal { subscriber in
        let fetchDisposable = fetch.start(error: { _ in
            subscriber.putNext(nil)
            subscriber.putCompletion()
        })
        let dataDisposable = completeData.start(next: { _ in
            let localResource = LocalFileMediaResource(fileId: Int64.random(in: Int64.min ... Int64.max), size: size)
            mediaBox.copyResourceData(from: resource.id, to: localResource.id, synchronous: true)
            subscriber.putNext(localResource)
            subscriber.putCompletion()
        })
        return ActionDisposable {
            fetchDisposable.dispose()
            dataDisposable.dispose()
        }
    }
}

// MARK: - Reading a chat on demand

/// Sends the read receipt for the whole chat now, ghost mode or not. Returns whether the server
/// accepted it.
public func ilvMarkChatReadOnServer(account: Account, peerId: PeerId) -> Signal<Bool, NoError> {
    return ilvReadChatOnServer(postbox: account.postbox, network: account.network, stateManager: account.stateManager, peerId: peerId)
}

/// The one way ilvtg reads a chat on the server while ghost mode is on (read after sending, after
/// a reaction, "Mark chat as read"):
/// - up to the chat's last cloud message, so everything you were shown counts as read;
/// - straight to the server, past the ghost-mode block, and only this one chat;
/// - the chat is marked read here only once the server accepted it, so a failure leaves both
///   sides as they were;
/// - not for secret chats (reading starts their self-destruct timers), forums and channel direct
///   messages (they are read per topic) or channels you are not in (they have no read state).
/// Going online is not a side effect: when ghost mode hides it, the offline status goes out again
/// after the request (ilvNoteRequest).
func ilvReadChatOnServer(postbox: Postbox, network: Network, stateManager: AccountStateManager?, peerId: PeerId) -> Signal<Bool, NoError> {
    guard peerId.namespace == Namespaces.Peer.CloudUser || peerId.namespace == Namespaces.Peer.CloudGroup || peerId.namespace == Namespaces.Peer.CloudChannel else {
        return .single(false)
    }
    return postbox.transaction { transaction -> (Peer, MessageIndex)? in
        guard let peer = transaction.getPeer(peerId), !peer.isForumOrMonoForum, peerKeepsReadState(peer), let index = transaction.getTopPeerMessageIndex(peerId: peerId, namespace: Namespaces.Message.Cloud) else {
            return nil
        }
        return (peer, index)
    }
    |> mapToSignal { value -> Signal<Bool, NoError> in
        guard let (peer, index) = value else {
            return .single(false)
        }
        let receipt: Signal<Bool, NoError>
        if peerId.namespace == Namespaces.Peer.CloudChannel {
            guard let inputChannel = apiInputChannel(peer) else {
                return .single(false)
            }
            receipt = network.request(Api.functions.channels.readHistory(channel: inputChannel, maxId: index.id.id), automaticFloodWait: false)
            |> map { _ -> Bool in
                return true
            }
            |> `catch` { _ -> Signal<Bool, NoError> in
                return .single(false)
            }
        } else {
            guard let inputPeer = apiInputPeer(peer) else {
                return .single(false)
            }
            receipt = network.request(Api.functions.messages.readHistory(peer: inputPeer, maxId: index.id.id), automaticFloodWait: false)
            |> map { result -> Bool in
                switch result {
                case let .affectedMessages(affectedMessagesData):
                    stateManager?.addUpdateGroups([.updatePts(pts: affectedMessagesData.pts, ptsCount: affectedMessagesData.ptsCount)])
                }
                return true
            }
            |> `catch` { _ -> Signal<Bool, NoError> in
                return .single(false)
            }
        }
        return receipt
        |> mapToSignal { accepted -> Signal<Bool, NoError> in
            guard accepted, let stateManager = stateManager else {
                return .single(accepted)
            }
            // The server has it now: read here too, the same way opening the chat would.
            return _internal_applyMaxReadIndexInteractively(postbox: postbox, stateManager: stateManager, index: index)
            |> map { _ -> Bool in
                return true
            }
        }
    }
}

// MARK: - Edit history

public struct IlvEditVersion: Codable, Equatable {
    public let text: String
    /// When this version was posted or last edited.
    public let date: Int32
}

/// Earlier versions of messages edited by their authors, kept on this device in a file that is
/// excluded from backups. Edit "edit-history" records them.
public enum IlvEditHistory {
    private final class Store {
        let lock = NSLock()
        var loaded = false
        var versions: [String: [IlvEditVersion]] = [:]
        var order: [String] = []
    }

    private struct Snapshot: Codable {
        var versions: [String: [IlvEditVersion]]
        var order: [String]
    }

    private static let store = Store()
    private static let messageLimit = 5000
    private static let versionLimit = 20
    /// In IlvStore's directory: excluded from backups, protected by iOS data protection.
    private static let file = IlvFileWriter(fileName: "edit-history.json")

    private static func key(_ id: MessageId) -> String {
        return "\(id.peerId.toInt64()):\(id.namespace):\(id.id)"
    }

    /// Stays unloaded while the file cannot be read yet (before the first unlock after a restart).
    private static func loadIfNeeded() {
        if store.loaded {
            return
        }
        guard let data = IlvStore.readFile(file.url) else {
            return
        }
        store.loaded = true
        if let snapshot = try? JSONDecoder().decode(Snapshot.self, from: data) {
            store.versions = snapshot.versions
            store.order = snapshot.order
        }
    }

    /// Encoded when the write happens, from the latest contents: a busy channel editing its posts
    /// is written once a second at most, not on every edit.
    private static func save() {
        file.schedule {
            store.lock.lock()
            let snapshot = Snapshot(versions: store.versions, order: store.order)
            store.lock.unlock()
            return try? JSONEncoder().encode(snapshot)
        }
    }

    static func record(_ id: MessageId, previousText: String, date: Int32) {
        store.lock.lock()
        loadIfNeeded()
        if !store.loaded {
            // Recording now would replace the file with this one edit.
            store.lock.unlock()
            return
        }
        let messageKey = key(id)
        var list = store.versions[messageKey] ?? []
        if list.last?.text == previousText {
            store.lock.unlock()
            return
        }
        if list.isEmpty {
            store.order.append(messageKey)
        }
        list.append(IlvEditVersion(text: previousText, date: date))
        if list.count > versionLimit {
            list.removeFirst(list.count - versionLimit)
        }
        store.versions[messageKey] = list
        if store.order.count > messageLimit {
            let removed = store.order.prefix(store.order.count - messageLimit)
            for value in removed {
                store.versions.removeValue(forKey: value)
            }
            store.order.removeFirst(removed.count)
        }
        store.lock.unlock()
        save()
    }

    /// Earlier versions, oldest first. Empty if the message was never edited while recording.
    public static func versions(_ id: MessageId) -> [IlvEditVersion] {
        store.lock.lock()
        defer { store.lock.unlock() }
        loadIfNeeded()
        return store.versions[key(id)] ?? []
    }

    public static var count: Int {
        store.lock.lock()
        defer { store.lock.unlock() }
        loadIfNeeded()
        return store.order.count
    }

    public static func clear() {
        store.lock.lock()
        store.loaded = true
        store.versions = [:]
        store.order = []
        store.lock.unlock()
        file.remove()
    }
}

/// Called with the stored message before an edit from the server replaces it.
func ilvRecordEdit(previous: Message, updatedText: String) {
    guard IlvPrivacy.isEnabled(.keepEditHistory), previous.flags.contains(.Incoming), !previous.text.isEmpty, previous.text != updatedText else {
        return
    }
    var date = previous.timestamp
    for attribute in previous.attributes {
        if let edited = attribute as? EditedMessageAttribute {
            date = edited.date
        }
    }
    IlvEditHistory.record(previous.id, previousText: previous.text, date: date)
}
