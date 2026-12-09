// ilvtg — privacy tools that work below the UI: tracking parameters removed from links, metadata
// removed from photos and videos sent as files, the approximate registration date of an
// account, the local message filter, cache cleanup at launch and auto-archiving of chats from
// people who are not in the contacts.
// Copied into submodules/TelegramCore/Sources/Ilv/ by ci/prepare.py.

import Foundation
import Postbox
import SwiftSignalKit
import ImageIO
import AVFoundation

// MARK: - Links

/// Query parameters that only tell a site where a click came from.
public enum IlvLinks {
    private static let trackingNames: Set<String> = [
        "fbclid", "gclid", "dclid", "gbraid", "wbraid", "msclkid", "yclid", "ysclid", "twclid", "ttclid",
        "igshid", "igsh", "mc_cid", "mc_eid", "_hsenc", "_hsmi", "mkt_tok", "oly_anon_id", "oly_enc_id",
        "rb_clickid", "s_cid", "vero_id", "vero_conv", "wickedid", "srsltid", "ref_src", "ref_url",
        "_openstat", "__s", "trk", "trkcampaign", "sc_cid", "spm", "scm", "share_from", "xmt"
    ]

    private static func hostMatches(_ host: String, _ domains: [String]) -> Bool {
        return domains.contains(where: { host == $0 || host.hasSuffix("." + $0) })
    }

    private static func isTracking(_ name: String, host: String) -> Bool {
        let name = name.lowercased()
        if name.hasPrefix("utm_") || trackingNames.contains(name) {
            return true
        }
        if hostMatches(host, ["youtube.com", "youtu.be"]) {
            return name == "si" || name == "feature" || name == "pp"
        }
        if hostMatches(host, ["spotify.com", "spotify.link"]) {
            return name == "si" || name == "context" || name == "nd"
        }
        if hostMatches(host, ["twitter.com", "x.com"]) {
            return name == "s" || name == "t"
        }
        if hostMatches(host, ["instagram.com", "threads.net"]) {
            return name == "ig_rid"
        }
        if hostMatches(host, ["tiktok.com"]) {
            return name == "_r" || name == "_t" || name == "is_from_webapp" || name == "sender_device" || name == "is_copy_url"
        }
        return false
    }

    /// The link without tracking parameters. Everything else, including the encoding of the
    /// remaining parameters, stays as it was.
    public static func cleaned(_ string: String) -> String {
        guard string.contains("?"), var components = URLComponents(string: string), let items = components.percentEncodedQueryItems, !items.isEmpty else {
            return string
        }
        let host = (components.host ?? "").lowercased()
        let kept = items.filter { !isTracking($0.name, host: host) }
        if kept.count == items.count {
            return string
        }
        components.percentEncodedQueryItems = kept.isEmpty ? nil : kept
        return components.string ?? string
    }

    /// Links opened in the app (edit "clean-links-open").
    public static func cleanedForOpening(_ string: String) -> String {
        guard IlvPrivacy.isEnabled(.cleanLinks) else {
            return string
        }
        return cleaned(string)
    }

    private static let detector: NSDataDetector? = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// Cleans every link in a message text and moves the formatting ranges after it. A link that
    /// a formatting range starts or ends inside of is left as it is. nil if nothing changed.
    static func cleaned(text: String, entities: [MessageTextEntity]) -> (String, [MessageTextEntity])? {
        guard text.contains("?"), let detector = detector else {
            return nil
        }
        let result = NSMutableString(string: text)
        var entities = entities
        var changed = false
        let matches = detector.matches(in: text, options: [], range: NSRange(location: 0, length: result.length))
        for match in matches.reversed() {
            let start = match.range.location
            let end = match.range.location + match.range.length
            let original = result.substring(with: match.range)
            let replacement = cleaned(original)
            if replacement == original {
                continue
            }
            let splitsEntity = entities.contains(where: { entity in
                let lower = entity.range.lowerBound
                let upper = entity.range.upperBound
                return (lower > start && lower < end) || (upper > start && upper < end)
            })
            if splitsEntity {
                continue
            }
            let delta = (replacement as NSString).length - match.range.length
            result.replaceCharacters(in: match.range, with: replacement)
            entities = entities.map { entity in
                var entity = entity
                let lower = entity.range.lowerBound
                let upper = entity.range.upperBound
                if lower >= end {
                    entity.range = (lower + delta) ..< (upper + delta)
                } else if upper >= end && lower <= start {
                    entity.range = lower ..< max(lower, upper + delta)
                }
                return entity
            }
            changed = true
        }
        entities = entities.map { entity in
            var entity = entity
            if case let .TextUrl(url) = entity.type {
                let replacement = cleaned(url)
                if replacement != url {
                    entity.type = .TextUrl(url: replacement)
                    changed = true
                }
            }
            return entity
        }
        return changed ? (result as String, entities) : nil
    }
}

/// Tracking parameters are removed from the links in outgoing messages. Edit "clean-links-send"
/// runs this in enqueueMessages.
func ilvPrepareOutgoingPrivacy(_ messages: [(Bool, EnqueueMessage)]) -> [(Bool, EnqueueMessage)] {
    return messages.map { transformed, message -> (Bool, EnqueueMessage) in
        guard case let .message(originalText, originalAttributes, inlineStickers, mediaReference, threadId, replyToMessageId, replyToStoryId, localGroupingKey, correlationId, bubbleUpEmojiOrStickersets) = message else {
            return (transformed, message)
        }
        var text = originalText
        var attributes = originalAttributes
        var changed = false
        // "/name" of a saved template becomes its text.
        if mediaReference == nil, let expanded = IlvTemplates.expand(text) {
            text = expanded
            attributes = attributes.filter { !($0 is TextEntitiesMessageAttribute) }
            changed = true
        }
        let entities = (attributes.first(where: { $0 is TextEntitiesMessageAttribute }) as? TextEntitiesMessageAttribute)?.entities ?? []
        guard IlvPrivacy.isEnabled(.cleanLinks), let cleaned = IlvLinks.cleaned(text: text, entities: entities) else {
            if !changed {
                return (transformed, message)
            }
            return (transformed, .message(text: text, attributes: attributes, inlineStickers: inlineStickers, mediaReference: mediaReference, threadId: threadId, replyToMessageId: replyToMessageId, replyToStoryId: replyToStoryId, localGroupingKey: localGroupingKey, correlationId: correlationId, bubbleUpEmojiOrStickersets: bubbleUpEmojiOrStickersets))
        }
        var updatedAttributes = attributes.filter { !($0 is TextEntitiesMessageAttribute) }
        if !cleaned.1.isEmpty {
            updatedAttributes.append(TextEntitiesMessageAttribute(entities: cleaned.1))
        }
        return (transformed, .message(text: cleaned.0, attributes: updatedAttributes, inlineStickers: inlineStickers, mediaReference: mediaReference, threadId: threadId, replyToMessageId: replyToMessageId, replyToStoryId: replyToStoryId, localGroupingKey: localGroupingKey, correlationId: correlationId, bubbleUpEmojiOrStickersets: bubbleUpEmojiOrStickersets))
    }
}

// MARK: - Metadata

/// Photos and videos sent as files keep what the camera wrote into them: the place they were
/// taken, the phone, the time. These are removed before the file is uploaded; the picture and the
/// sound are copied as they are.
public enum IlvMetadata {
    private static let imageExtensions: Set<String> = ["jpg", "jpeg", "heic", "heif", "png", "tif", "tiff"]
    private static let videoExtensions: Set<String> = ["mov", "mp4", "m4v"]

    /// A copy of the file without metadata, or nil to send the original (the option is off, the
    /// file is not a photo or video, or the copy failed). Edits "strip-metadata-*".
    public static func strippedCopy(of url: URL) -> EngineTempBoxFile? {
        guard IlvPrivacy.isEnabled(.stripMetadata) else {
            return nil
        }
        let ext = url.pathExtension.lowercased()
        let isImage = imageExtensions.contains(ext)
        let isVideo = videoExtensions.contains(ext)
        if !isImage && !isVideo {
            return nil
        }
        let name = url.lastPathComponent.isEmpty ? "file.\(ext)" : url.lastPathComponent
        let file = EngineTempBox.shared.tempFile(fileName: name)
        let target = URL(fileURLWithPath: file.path)
        try? FileManager.default.removeItem(at: target)
        let success = isImage ? stripImage(from: url, to: target) : stripVideo(from: url, to: target)
        if !success {
            EngineTempBox.shared.dispose(file)
            return nil
        }
        return file
    }

    private static func stripImage(from source: URL, to target: URL) -> Bool {
        guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil), let type = CGImageSourceGetType(imageSource) else {
            return false
        }
        let count = CGImageSourceGetCount(imageSource)
        if count == 0 {
            return false
        }
        var orientation: NSNumber?
        if let properties = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [String: Any] {
            orientation = properties[kCGImagePropertyOrientation as String] as? NSNumber
        }

        // Lossless: the image data is copied, the metadata replaced by the orientation alone.
        if let destination = CGImageDestinationCreateWithURL(target as CFURL, type, count, nil) {
            let metadata = CGImageMetadataCreateMutable()
            if let orientation = orientation {
                let _ = CGImageMetadataSetValueMatchingImageProperty(metadata, kCGImagePropertyTIFFDictionary, kCGImagePropertyTIFFOrientation, orientation)
            }
            let options: [String: Any] = [
                kCGImageDestinationMetadata as String: metadata,
                kCGImageDestinationMergeMetadata as String: false,
                kCGImageMetadataShouldExcludeGPS as String: true,
                kCGImageMetadataShouldExcludeXMP as String: true
            ]
            if CGImageDestinationCopyImageSource(destination, imageSource, options as CFDictionary, nil) {
                return true
            }
        }

        // Formats that cannot be copied that way are encoded again at full quality.
        try? FileManager.default.removeItem(at: target)
        guard let destination = CGImageDestinationCreateWithURL(target as CFURL, type, count, nil) else {
            return false
        }
        for index in 0 ..< count {
            var properties: [String: Any] = [
                kCGImageDestinationLossyCompressionQuality as String: 1.0,
                kCGImagePropertyGPSDictionary as String: NSNull(),
                kCGImagePropertyExifDictionary as String: NSNull(),
                kCGImagePropertyExifAuxDictionary as String: NSNull(),
                kCGImagePropertyTIFFDictionary as String: NSNull(),
                kCGImagePropertyIPTCDictionary as String: NSNull(),
                kCGImagePropertyMakerAppleDictionary as String: NSNull()
            ]
            if index == 0, let orientation = orientation {
                properties[kCGImagePropertyOrientation as String] = orientation
            }
            CGImageDestinationAddImageFromSource(destination, imageSource, index, properties as CFDictionary)
        }
        return CGImageDestinationFinalize(destination)
    }

    private static func stripVideo(from source: URL, to target: URL) -> Bool {
        let asset = AVURLAsset(url: source)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            return false
        }
        switch source.pathExtension.lowercased() {
        case "mov":
            session.outputFileType = .mov
        case "m4v":
            session.outputFileType = .m4v
        default:
            session.outputFileType = .mp4
        }
        session.outputURL = target
        session.metadata = []
        session.metadataItemFilter = AVMetadataItemFilter.forSharing()
        let semaphore = DispatchSemaphore(value: 0)
        session.exportAsynchronously {
            semaphore.signal()
        }
        if semaphore.wait(timeout: .now() + 600.0) == .timedOut {
            session.cancelExport()
            return false
        }
        return session.status == .completed
    }
}

// MARK: - Registration date

/// Telegram gives user ids out in increasing order, so a few accounts with a known registration
/// date are enough to estimate any other. Counted on the device; the result is approximate.
public enum IlvRegistration {
    private static let points: [(Int64, Double)] = [
        (2_768_409, 1383264000), (7_679_610, 1388448000), (11_538_514, 1391212000),
        (15_835_244, 1392940000), (23_646_077, 1393459000), (38_015_510, 1393632000),
        (44_634_663, 1399334000), (46_145_305, 1400198000), (54_845_238, 1411257000),
        (63_263_518, 1414454000), (101_260_938, 1425600000), (111_220_210, 1429574000),
        (116_812_045, 1437696000), (124_872_445, 1439856000), (130_029_930, 1441324000),
        (133_909_606, 1444176000), (143_445_125, 1448928000), (148_670_295, 1452211000),
        (152_079_341, 1453420000), (171_295_414, 1457481000), (181_783_990, 1460246000),
        (222_021_233, 1465344000), (225_034_354, 1466208000), (278_941_742, 1473465000),
        (285_253_072, 1476835000), (294_851_037, 1479600000), (297_621_225, 1481846000),
        (328_594_461, 1482969000), (337_808_429, 1487707000), (352_940_995, 1487894000),
        (369_669_043, 1490918000), (400_169_472, 1501459000), (805_158_066, 1563208000),
        (1_974_255_900, 1634000000), (2_200_000_000, 1643000000), (5_000_000_000, 1645000000),
        (5_900_000_000, 1675000000), (6_000_000_000, 1683000000), (6_500_000_000, 1700000000),
        (7_000_000_000, 1715000000), (7_500_000_000, 1730000000), (8_000_000_000, 1748000000)
    ]

    /// The approximate registration date of a user, nil for ids outside the known range.
    public static func estimate(userId: Int64) -> Date? {
        guard let first = points.first, let last = points.last, userId > 0 else {
            return nil
        }
        if userId <= first.0 {
            return Date(timeIntervalSince1970: first.1)
        }
        if userId >= last.0 {
            // Past the last known point: about 1 000 000 ids a day, never later than now.
            let extra = Double(userId - last.0) / 1_000_000.0 * 86400.0
            return Date(timeIntervalSince1970: min(last.1 + extra, Date().timeIntervalSince1970))
        }
        for index in 1 ..< points.count {
            let (upperId, upperDate) = points[index]
            if userId <= upperId {
                let (lowerId, lowerDate) = points[index - 1]
                let fraction = Double(userId - lowerId) / Double(max(1, upperId - lowerId))
                return Date(timeIntervalSince1970: lowerDate + (upperDate - lowerDate) * fraction)
            }
        }
        return nil
    }
}

// MARK: - Message filter

/// Messages in groups and channels hidden on this device: by words in the text, or by author.
public enum IlvFilter {
    private static let wordsKey = "ilvtg.filter.words"
    private static let usersKey = "ilvtg.filter.users"

    private final class Cache: @unchecked Sendable {
        let lock = NSLock()
        var words: [String]?
        var users: Set<Int64>?
    }
    private static let cache = Cache()

    public static var words: [String] {
        cache.lock.lock()
        defer { cache.lock.unlock() }
        if let words = cache.words {
            return words
        }
        let words = IlvStore.shared.stringArray(forKey: wordsKey) ?? []
        if IlvStore.shared.isReady {
            cache.words = words
        }
        return words
    }

    public static var userIds: Set<Int64> {
        cache.lock.lock()
        defer { cache.lock.unlock() }
        if let users = cache.users {
            return users
        }
        let users = Set((IlvStore.shared.stringArray(forKey: usersKey) ?? []).compactMap { Int64($0) })
        if IlvStore.shared.isReady {
            cache.users = users
        }
        return users
    }

    public static func addWord(_ word: String) {
        let word = word.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if word.isEmpty {
            return
        }
        var current = words
        if !current.contains(word) {
            current.append(word)
        }
        IlvStore.shared.set(current, forKey: wordsKey)
        cache.lock.lock()
        cache.words = current
        cache.lock.unlock()
    }

    public static func removeWord(_ word: String) {
        let current = words.filter { $0 != word }
        IlvStore.shared.set(current, forKey: wordsKey)
        cache.lock.lock()
        cache.words = current
        cache.lock.unlock()
    }

    static func resetCache() {
        cache.lock.lock()
        cache.words = nil
        cache.users = nil
        cache.lock.unlock()
    }

    public static func isHidden(userId: PeerId) -> Bool {
        return userIds.contains(userId.toInt64())
    }

    public static func setHidden(userId: PeerId, _ hidden: Bool) {
        var current = userIds
        if hidden {
            current.insert(userId.toInt64())
        } else {
            current.remove(userId.toInt64())
        }
        IlvStore.shared.set(current.map { String($0) }, forKey: usersKey)
        cache.lock.lock()
        cache.users = current
        cache.lock.unlock()
    }

    /// Edit "message-filter": whether a message is left out of the chat history.
    public static func hides(_ message: Message) -> Bool {
        if !message.flags.contains(.Incoming) {
            return false
        }
        let namespace = message.id.peerId.namespace
        if namespace != Namespaces.Peer.CloudGroup && namespace != Namespaces.Peer.CloudChannel {
            return false
        }
        if let authorId = message.author?.id, authorId != message.id.peerId, isHidden(userId: authorId) {
            return true
        }
        let words = self.words
        if words.isEmpty || message.text.isEmpty {
            return false
        }
        let text = message.text.lowercased()
        return words.contains(where: { text.contains($0) })
    }
}

// MARK: - Kept deleted messages

/// The kept deleted messages of this account, newest first (Settings → ilvtg → Spy → journal).
public func ilvDeletedMessagesJournal(account: Account) -> Signal<[EngineMessage], NoError> {
    let ids = IlvDeletedMessages.allIds
    return account.postbox.transaction { transaction -> [EngineMessage] in
        var result: [EngineMessage] = []
        for id in ids.reversed() {
            if let message = transaction.getMessage(id) {
                result.append(EngineMessage(message))
            }
        }
        return result
    }
}

// MARK: - Account start

private final class IlvAccountWatchers: @unchecked Sendable {
    let lock = NSLock()
    var started = Set<PeerId>()
    var disposables: [PeerId: Disposable] = [:]
}
private let ilvAccountWatchers = IlvAccountWatchers()

/// Edit "account-started": runs once per account and launch.
public func ilvAccountStarted(account: Account) {
    ilvAccountWatchers.lock.lock()
    let isNew = ilvAccountWatchers.started.insert(account.peerId).inserted
    ilvAccountWatchers.lock.unlock()
    if !isNew {
        return
    }
    IlvGhostRead.install()
    ilvRemoveChatExports()
    // Call logs are no longer written (edits "logs-no-call-log", "logs-no-group-call-log"); the ones
    // earlier versions left are removed.
    let basePath = account.basePath
    Queue.concurrentBackgroundQueue().async {
        for folder in ["calls", "group-calls"] {
            let _ = try? FileManager.default.removeItem(atPath: basePath + "/" + folder)
        }
    }
    if IlvPrivacy.isEnabled(.clearCacheOnLaunch) {
        // A few seconds after launch, so the first screens load first.
        let _ = (Signal<Void, NoError>.single(Void())
        |> delay(8.0, queue: Queue.concurrentDefaultQueue())
        |> mapToSignal { _ -> Signal<Float, NoError> in
            return ilvClearCache(account: account)
        }).start()
    }
    let disposable = DisposableSet()
    disposable.add(ilvWatchStrangerChats(account: account))
    disposable.add(IlvTracking.start(account: account))
    disposable.add(IlvGhostFolders.watch(account: account))
    ilvAccountWatchers.lock.lock()
    ilvAccountWatchers.disposables[account.peerId] = disposable
    ilvAccountWatchers.lock.unlock()
}

/// Downloaded media is removed: photos, videos, files, music, voice and video messages, stories
/// and other cache. Stickers and avatars stay, and so does the media of kept deleted messages,
/// which could not be downloaded again.
private func ilvClearCache(account: Account) -> Signal<Float, NoError> {
    let ids = IlvDeletedMessages.allIds
    return account.postbox.transaction { transaction -> [Message] in
        return ids.compactMap { transaction.getMessage($0) }
    }
    |> mapToSignal { kept -> Signal<Float, NoError> in
        return _internal_clearStorage(account: account, peerId: nil, categories: [.photos, .videos, .files, .music, .misc, .stories], includeMessages: [], excludeMessages: kept)
    }
}

// MARK: - Chats from strangers

/// Emits once IlvStore can be read (at once, except before the first unlock after a restart,
/// when it checks again every few seconds).
func ilvWhenStoreReady() -> Signal<Void, NoError> {
    return Signal { subscriber in
        let disposable = MetaDisposable()
        func check(after seconds: Double) {
            disposable.set((Signal<Void, NoError>.single(Void())
            |> delay(seconds, queue: Queue.concurrentDefaultQueue())).start(next: { _ in
                if IlvStore.shared.isReady {
                    subscriber.putNext(Void())
                    subscriber.putCompletion()
                } else {
                    check(after: 5.0)
                }
            }))
        }
        check(after: 0.0)
        return disposable
    }
}

/// The value of a global option, again whenever the ilvtg settings change it.
func ilvSettingSignal(_ option: IlvPrivacyOption) -> Signal<Bool, NoError> {
    return Signal<Bool, NoError> { subscriber in
        subscriber.putNext(IlvPrivacy.isEnabled(option))
        let observer = NotificationCenter.default.addObserver(forName: Notification.Name("ilvtg.settingsChanged"), object: nil, queue: nil, using: { _ in
            subscriber.putNext(IlvPrivacy.isEnabled(option))
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
    |> distinctUntilChanged
}

private func ilvSeenChatsKey(_ account: Account) -> String {
    return "ilvtg.autoArchive.seen.\(account.peerId.toInt64())"
}

/// New private chats from people who are not in the contacts go to the archive, muted. Only chats
/// that appear after the option is on: a chat moved back out of the archive stays where it is.
/// Bots, Telegram's service notifications and support are never archived.
private func ilvWatchStrangerChats(account: Account) -> Disposable {
    let key = ilvSeenChatsKey(account)
    let accountPeerId = account.peerId
    // Oldest first, so the oldest are dropped past the limit: a Set has no order, and dropping
    // arbitrary chats made them "new" again, archiving chats the user had taken out of the archive.
    var seenOrder: [Int64] = []
    var seen = Set<Int64>()
    var initialized = false
    var loaded = false

    // One serial queue: `seen` is only touched from here.
    let queue = Queue()
    // The chat list is only watched while the option is on: a second view of it costs work on
    // every new message. Off, the list of seen chats is dropped, so turning the option on starts
    // from the chats there are then.
    let chatList = ilvWhenStoreReady()
    |> mapToSignal { _ -> Signal<Bool, NoError> in
        return ilvSettingSignal(.autoArchiveStrangers)
    }
    |> mapToSignal { enabled -> Signal<ChatListView?, NoError> in
        if !enabled {
            return .single(nil)
        }
        return account.postbox.tailChatListView(groupId: .root, count: 50, summaryComponents: ChatListEntrySummaryComponents())
        |> map { next -> ChatListView? in
            return next.0
        }
    }
    return (chatList
    |> deliverOn(queue)).start(next: { view in
        guard let view = view else {
            loaded = false
            seen = []
            seenOrder = []
            IlvStore.shared.removeObject(forKey: key)
            return
        }
        if !loaded {
            loaded = true
            seenOrder = (IlvStore.shared.stringArray(forKey: key) ?? []).compactMap { Int64($0) }
            seen = Set(seenOrder)
            initialized = IlvStore.shared.object(forKey: key) != nil
        }
        var strangers: [PeerId] = []
        var changed = false
        for entry in view.entries {
            guard case let .MessageEntry(data) = entry else {
                continue
            }
            let peerId = data.index.messageIndex.id.peerId
            if seen.contains(peerId.toInt64()) {
                continue
            }
            seen.insert(peerId.toInt64())
            seenOrder.append(peerId.toInt64())
            changed = true
            if !initialized || !IlvPrivacy.isEnabled(.autoArchiveStrangers) {
                continue
            }
            guard peerId.namespace == Namespaces.Peer.CloudUser, peerId != accountPeerId, !data.isContact, data.index.pinningIndex == nil else {
                continue
            }
            let rawId = peerId.id._internalGetInt64Value()
            if rawId == 777000 || rawId == 42777 || rawId == 333000 {
                continue
            }
            guard let user = data.renderedPeer.peer as? TelegramUser, user.botInfo == nil, !user.flags.contains(.isSupport) else {
                continue
            }
            guard let topMessage = data.messages.last ?? data.messages.first, topMessage.flags.contains(.Incoming) else {
                continue
            }
            strangers.append(peerId)
        }
        if changed || !initialized {
            // The first list seen is only remembered (even an empty one): chats that appear after it are new.
            initialized = true
            if seenOrder.count > 3000 {
                // The oldest go first, but never a chat on screen now: it would come back as new.
                var inView = Set<Int64>()
                for entry in view.entries {
                    if case let .MessageEntry(data) = entry {
                        inView.insert(data.index.messageIndex.id.peerId.toInt64())
                    }
                }
                var excess = seenOrder.count - 3000
                seenOrder.removeAll(where: { value in
                    if excess > 0 && !inView.contains(value) {
                        excess -= 1
                        seen.remove(value)
                        return true
                    }
                    return false
                })
            }
            IlvStore.shared.set(seenOrder.map { String($0) }, forKey: key)
        }
        if !strangers.isEmpty {
            let _ = (account.postbox.transaction { transaction -> Void in
                for peerId in strangers {
                    _internal_updatePeerGroupIdInteractively(transaction: transaction, peerId: peerId, groupId: Namespaces.PeerGroup.archive)
                    _internal_updatePeerMuteSetting(account: account, transaction: transaction, peerId: peerId, threadId: nil, muteInterval: Int32.max)
                }
            }).start()
        }
    })
}

/// ilvtg keeps Telegram's long-standing sync path (edit "lean-sync-core-off"): ghost mode's read
/// protection is built and checked against it.
let ilvAllowsLeanSyncCore = false
