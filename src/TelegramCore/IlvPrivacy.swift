// ilvtg — privacy layer for TelegramCore.
// Copied into submodules/TelegramCore/Sources/Ilv/ by ci/prepare.py.
//
// Two mechanisms:
// 1. Network.request / requestWithAdditionalInfo call ilvShouldBlockRequest() first (edit
//    "network-guard"): telemetry and sponsored content never leave the device.
// 2. Ghost mode works per chat, so it cannot be decided from the method name alone. Every call
//    site that sends a read receipt, a typing indicator or a story view goes through
//    Network.ilvGhostRequest(_:_:_:) instead (edits "ghost-*"). A blocked request fails with an
//    RPC error, which all of those call sites already swallow without retrying.

import Foundation
import Postbox
import SwiftSignalKit
import MtProtoKit
import UserNotifications
internal import TelegramApi

public enum IlvPrivacyOption: String, CaseIterable {
    /// messages.readHistory and friends: the sender never sees the double check.
    case hideReadReceipts
    /// stories.readStories / incrementStoryViews: you are not listed among story viewers.
    case hideStoryViews
    /// account.updateStatus: the app reports "offline" instead of "online".
    case hideOnlineStatus
    /// messages.setTyping: no "typing…", "recording…", "uploading…" indicators.
    case hideTyping
    /// Ghost button next to the avatar in the chat header.
    case showChatGhostButton
    /// Sponsored messages in channels and the proxy promo channel are never requested.
    case blockSponsored
    /// Messages deleted by the other side stay in the chat, marked as deleted.
    case keepDeletedMessages
    /// Self-destruct timers do not delete messages or expire media on this device.
    case keepSelfDestructing
    /// View-once media is not marked as viewed, so it can be opened again.
    case replayViewOnce
    /// Faces in recorded video messages are pixelated before sending.
    case blurFacesInVideoMessages
    /// Phone numbers, usernames and ids are hidden until tapped.
    case streamerMode
    /// An "ID" row in every profile.
    case showPeerId
    /// Cherry instead of blue as the default accent color of the built-in themes.
    case cherryAccent
    /// No longer used (sending as scheduled was removed); kept so stored values stay valid.
    case ghostSending
    /// "Restrict saving content" is ignored on this device: copy, save, screenshots.
    case ignoreCopyProtection
    /// Screenshots of secret chats and view-once media are not reported to the sender.
    case hideScreenshots
    /// Earlier versions of edited messages are kept.
    case keepEditHistory
    /// A confirmation before every outgoing call.
    case confirmCalls
    /// Premium, Stars and gift rows are hidden in Settings.
    case hidePremiumPromos
    /// The stories bar is hidden and stories are not preloaded.
    case hideStories
    /// "Save to Gallery" for anyone's stories, without Premium.
    case downloadStories
    /// Tracking parameters (utm_*, fbclid, si=…) are removed from links you send and open.
    case cleanLinks
    /// Location, camera and time are removed from photos and videos sent as files.
    case stripMetadata
    /// Shaking the phone locks the app and closes the open chat.
    case panicShake
    /// Downloaded media is removed at every launch.
    case clearCacheOnLaunch
    /// The approximate registration date in profiles.
    case showRegistrationDate
    /// Message times with seconds.
    case secondsInTimestamps
    /// "last seen at 14:32" instead of "5 minutes ago", with the time for older dates too.
    case exactLastSeen
    /// A confirmation before a voice message, sticker or GIF is sent.
    case confirmMediaSend
    /// New private chats from people not in the contacts go to the archive, muted.
    case autoArchiveStrangers
    /// "Translate on device" in the message menu.
    case translateOnDevice
    /// The app switcher shows the logo instead of the open chat.
    case appSwitcherShield
    /// Voice messages are transcribed by iOS on the device, without Premium.
    case localTranscription
    /// An alert when a tracked person comes online.
    case notifyTrackedOnline
    /// Streamer mode turns on by itself while the screen is recorded, broadcast or mirrored.
    case streamerWhileRecording
    /// Opaque bars and buttons instead of the glass design (read from UserDefaults by
    /// GlassBackgroundComponent, mirrored key).
    case classicDesign
    /// A floating panel with memory, CPU, FPS, thermal state and battery.
    case developerStats
    /// Ghost mode applies in private chats (with people, bots and secret chats).
    case ghostInPrivateChats
    /// Ghost mode applies in groups and channels.
    case ghostInGroups
    /// After you send a message in a chat where ghost mode hides reading, the chat is marked read.
    case ghostReadAfterSend
    /// After you react to a message in such a chat, the chat is marked read.
    case ghostReadAfterReaction
    /// Messages are sent without a notification sound while ghost mode is on for the chat.
    case ghostSilentSend
    /// A question before a story opens from the stories bar when the author would see the view.
    case ghostStoryWarning
    /// Private calls go through Telegram's relays, never peer-to-peer: the other side never
    /// learns your IP address.
    case callsViaServer
    /// Drafts stay on this phone: messages.saveDraft is never sent.
    case localDrafts
    /// Reactions are not shown under messages (reaction tags in Saved Messages stay).
    case hideReactions
    /// Video messages start with the rear camera.
    case rearCameraVideoMessages
    /// The camera cell in the attach menu stays off until you tap it: the camera is not started
    /// just because the menu was opened.
    case attachCameraOnTap
    /// Links you type are not sent to Telegram for a preview, and text messages go out with
    /// no_webpage, so Telegram does not build a preview for them either.
    case noLinkPreviews
    /// New messages that arrive while the app is closed are shown as notifications by the app
    /// itself: a sideloaded build gets no push.
    case localNotifications
    /// Those notifications show the sender and the text, not only "New message".
    case localNotificationPreviews
    /// Photos go out in HD (2560 px) and videos in the best quality by default.
    case highQualityMedia
    /// Once a day the app asks GitHub whether a newer ilvtg is out.
    case checkUpdates
    /// Channels, bots and messages that Telegram hides only in its iOS app (App Store rules) open
    /// as they do in Telegram Desktop and on the web. Restrictions for every platform still apply.
    case ignoreIosRestrictions
    /// Channels, bots and messages Telegram blocks on every platform (terms of service, local laws
    /// of a country, copyright) open anyway, as far as the server still sends their content.
    case ignoreAllRestrictions
    /// Media marked 18+ is shown without the blur, and the age check before such chats is skipped.
    case showSensitiveContent
    /// A flame and the number of days in a row on which both of you wrote, next to the name.
    case showStreaks
    /// A notification at 20:00 when a streak would end at midnight.
    case streakReminders
    /// Every call (1:1 and group) is recorded into an audio file on this phone.
    case recordCalls
    /// Two short beeps tell the other side that the call is recorded.
    case recordCallsBeep

    public var defaultValue: Bool {
        switch self {
        case .blockSponsored, .showChatGhostButton, .keepDeletedMessages, .keepSelfDestructing, .replayViewOnce, .showPeerId, .cherryAccent, .ghostSending, .ignoreCopyProtection, .hideScreenshots, .keepEditHistory, .confirmCalls, .downloadStories, .cleanLinks, .stripMetadata, .showRegistrationDate, .translateOnDevice, .appSwitcherShield, .localTranscription, .notifyTrackedOnline, .streamerWhileRecording, .callsViaServer, .localNotifications, .localNotificationPreviews, .highQualityMedia, .ignoreIosRestrictions, .ignoreAllRestrictions, .showStreaks, .streakReminders, .recordCallsBeep:
            return true
        case .ghostInPrivateChats, .ghostInGroups:
            return true
        case .hideReadReceipts, .hideStoryViews, .hideOnlineStatus, .hideTyping, .ghostReadAfterSend, .ghostReadAfterReaction, .ghostSilentSend, .ghostStoryWarning, .blurFacesInVideoMessages, .streamerMode, .hidePremiumPromos, .hideStories, .classicDesign, .developerStats, .panicShake, .clearCacheOnLaunch, .secondsInTimestamps, .exactLastSeen, .confirmMediaSend, .autoArchiveStrangers, .localDrafts, .hideReactions, .rearCameraVideoMessages, .attachCameraOnTap, .noLinkPreviews, .checkUpdates, .showSensitiveContent, .recordCalls:
            return false
        }
    }

    var defaultsKey: String {
        return "ilvtg.privacy." + self.rawValue
    }

    public static let ghostOptions: [IlvPrivacyOption] = [.hideReadReceipts, .hideStoryViews, .hideOnlineStatus, .hideTyping]

    /// Kept separately for every account: ghost mode and everything around it.
    public var isPerAccount: Bool {
        switch self {
        case .hideReadReceipts, .hideStoryViews, .hideOnlineStatus, .hideTyping, .ghostInPrivateChats, .ghostInGroups, .ghostReadAfterSend, .ghostReadAfterReaction, .ghostSilentSend, .ghostStoryWarning:
            return true
        default:
            return false
        }
    }
}

// MARK: - Accounts

/// Ghost mode is kept per account. An account is named by the folder Telegram keeps it in
/// ("account-…"), which Account and its Network share. Values written before ghost mode was
/// per account stay as the starting value of every account.
public enum IlvGhostScope {
    private final class Box: @unchecked Sendable {
        let lock = NSLock()
        var current: String?
    }
    private static let box = Box()

    /// The account the ilvtg settings show (set when they open).
    public static var current: String? {
        get {
            box.lock.lock()
            defer { box.lock.unlock() }
            return box.current
        }
        set {
            box.lock.lock()
            box.current = newValue
            box.lock.unlock()
        }
    }

    public static func id(basePath: String) -> String {
        return (basePath as NSString).lastPathComponent
    }

    static func key(_ base: String, _ scope: String?) -> String {
        guard let scope = scope, !scope.isEmpty else {
            return base
        }
        return base + "@" + scope
    }
}

public extension Account {
    var ilvGhostScope: String {
        return IlvGhostScope.id(basePath: self.basePath)
    }
}

extension Network {
    var ilvGhostScope: String {
        return IlvGhostScope.id(basePath: self.basePath)
    }
}

public enum IlvPrivacy {
    /// Per-account options read the account the settings show (IlvGhostScope.current).
    public static func isEnabled(_ option: IlvPrivacyOption) -> Bool {
        return isEnabled(option, scope: option.isPerAccount ? IlvGhostScope.current : nil)
    }

    public static func isEnabled(_ option: IlvPrivacyOption, scope: String?) -> Bool {
        if option.isPerAccount, let scope = scope, let value = IlvStore.shared.object(forKey: IlvGhostScope.key(option.defaultsKey, scope)) as? Bool {
            return value
        }
        if let value = IlvStore.shared.object(forKey: option.defaultsKey) as? Bool {
            return value
        }
        return option.defaultValue
    }

    public static func setEnabled(_ option: IlvPrivacyOption, _ value: Bool) {
        setEnabled(option, value, scope: option.isPerAccount ? IlvGhostScope.current : nil)
    }

    public static func setEnabled(_ option: IlvPrivacyOption, _ value: Bool, scope: String?) {
        if option.isPerAccount, let scope = scope {
            IlvStore.shared.set(value, forKey: IlvGhostScope.key(option.defaultsKey, scope))
        } else {
            IlvStore.shared.set(value, forKey: option.defaultsKey)
        }
    }

    /// Master switch on the settings tab: on when every ghost option is on.
    public static var isGhostModeEnabled: Bool {
        return IlvPrivacyOption.ghostOptions.allSatisfy { IlvPrivacy.isEnabled($0) }
    }

    public static func setGhostModeEnabled(_ value: Bool) {
        for option in IlvPrivacyOption.ghostOptions {
            IlvPrivacy.setEnabled(option, value)
        }
    }
}

// MARK: - Per-chat ghost mode

public enum IlvGhostFeature {
    case readReceipts
    case storyViews
    /// Typing in general (the "stop draft" action).
    case typing
    /// One activity status; nil cancels the current one.
    case activity(PeerInputActivity?)

    var option: IlvPrivacyOption {
        switch self {
        case .readReceipts:
            return .hideReadReceipts
        case .storyViews:
            return .hideStoryViews
        case .typing, .activity:
            return .hideTyping
        }
    }
}

public enum IlvGhost {
    private static let overridesKey = "ilvtg.ghost.peers"

    private static func key(_ peerId: PeerId) -> String {
        return String(peerId.toInt64())
    }

    private static func overrides(_ scope: String?) -> [String: Bool] {
        if let scoped = IlvStore.shared.dictionary(forKey: IlvGhostScope.key(overridesKey, scope)) as? [String: Bool] {
            return scoped
        }
        // Chats chosen before ghost mode was per account.
        return (IlvStore.shared.dictionary(forKey: overridesKey) as? [String: Bool]) ?? [:]
    }

    /// true: ghost forced on for this chat, false: forced off, nil: the account's settings apply.
    public static func peerOverride(_ peerId: PeerId, scope: String? = IlvGhostScope.current) -> Bool? {
        return overrides(scope)[key(peerId)]
    }

    public static func setPeerOverride(_ peerId: PeerId, _ value: Bool?, scope: String? = IlvGhostScope.current) {
        var current = overrides(scope)
        current[key(peerId)] = value
        IlvStore.shared.set(current, forKey: IlvGhostScope.key(overridesKey, scope))
    }

    /// Whether the account's settings cover this chat: its type is on and it is in no excepted folder.
    static func coversByDefault(_ peerId: PeerId?, scope: String?) -> Bool {
        guard let peerId = peerId else {
            return true
        }
        switch peerId.namespace {
        case Namespaces.Peer.CloudUser, Namespaces.Peer.SecretChat:
            if !IlvPrivacy.isEnabled(.ghostInPrivateChats, scope: scope) {
                return false
            }
        case Namespaces.Peer.CloudGroup, Namespaces.Peer.CloudChannel:
            if !IlvPrivacy.isEnabled(.ghostInGroups, scope: scope) {
                return false
            }
        default:
            break
        }
        return !IlvGhostFolders.contains(peerId, scope: scope)
    }

    /// What the ghost button in the chat header shows.
    public static func isEnabled(for peerId: PeerId, scope: String? = IlvGhostScope.current) -> Bool {
        if let value = peerOverride(peerId, scope: scope) {
            return value
        }
        return IlvPrivacy.isEnabled(.hideReadReceipts, scope: scope) && coversByDefault(peerId, scope: scope)
    }

    /// Flips ghost mode for one chat and returns the new state.
    @discardableResult
    public static func toggle(_ peerId: PeerId, scope: String? = IlvGhostScope.current) -> Bool {
        let updated = !isEnabled(for: peerId, scope: scope)
        setPeerOverride(peerId, updated, scope: scope)
        return updated
    }

    public static func overriddenChatCount(scope: String? = IlvGhostScope.current) -> Int {
        return overrides(scope).count
    }

    public static func resetPeerOverrides(scope: String? = IlvGhostScope.current) {
        IlvStore.shared.set([String: Bool](), forKey: IlvGhostScope.key(overridesKey, scope))
    }

    /// Every account's per-chat choices (fake passcode).
    static func resetAllPeerOverrides() {
        IlvStore.shared.removeObject(forKey: overridesKey)
        for key in IlvStore.shared.keys(withPrefix: overridesKey + "@") {
            IlvStore.shared.removeObject(forKey: key)
        }
    }

    /// Whether ghost mode keeps this request from being sent.
    public static func isActive(_ feature: IlvGhostFeature, peerId: PeerId?, scope: String?) -> Bool {
        let active: Bool
        if let peerId = peerId, let value = peerOverride(peerId, scope: scope) {
            active = value
        } else {
            active = IlvPrivacy.isEnabled(feature.option, scope: scope) && coversByDefault(peerId, scope: scope)
        }
        if !active {
            return false
        }
        switch feature {
        case .typing:
            return IlvActivityFilter.hides(.typingText, scope: scope)
        case let .activity(activity):
            return IlvActivityFilter.hides(activity, scope: scope)
        case .readReceipts, .storyViews:
            return true
        }
    }

    /// Presence ping: "offline" instead of "online" while ghost mode hides the online status.
    static func reportsOffline(scope: String?) -> Bool {
        return IlvPrivacy.isEnabled(.hideOnlineStatus, scope: scope)
    }
}

// MARK: - Activity statuses

/// The statuses "hide typing" covers. Each can be let through on its own.
public enum IlvActivityKind: String, CaseIterable {
    case typing
    case recordingVoice
    case recordingVideoMessage
    case uploadingPhoto
    case uploadingVideo
    case uploadingFile
    case uploadingVideoMessage
    case choosingSticker
    case emoji
    case playingGame
    case speakingInCall

    static func of(_ activity: PeerInputActivity) -> IlvActivityKind {
        switch activity {
        case .typingText:
            return .typing
        case .recordingVoice:
            return .recordingVoice
        case .recordingInstantVideo:
            return .recordingVideoMessage
        case .uploadingPhoto:
            return .uploadingPhoto
        case .uploadingVideo:
            return .uploadingVideo
        case .uploadingFile:
            return .uploadingFile
        case .uploadingInstantVideo:
            return .uploadingVideoMessage
        case .choosingSticker:
            return .choosingSticker
        case .interactingWithEmoji, .seeingEmojiInteraction:
            return .emoji
        case .playingGame:
            return .playingGame
        case .speakingInGroupCall:
            return .speakingInCall
        }
    }
}

public enum IlvActivityFilter {
    private static let key = "ilvtg.ghost.shownActivities"

    /// Statuses sent even while "hide typing" is on (none by default).
    public static func shownKinds(scope: String? = IlvGhostScope.current) -> Set<IlvActivityKind> {
        let raw = (IlvStore.shared.array(forKey: IlvGhostScope.key(key, scope)) as? [String]) ?? []
        return Set(raw.compactMap(IlvActivityKind.init(rawValue:)))
    }

    public static func setShown(_ kind: IlvActivityKind, _ shown: Bool, scope: String? = IlvGhostScope.current) {
        var kinds = shownKinds(scope: scope)
        if shown {
            kinds.insert(kind)
        } else {
            kinds.remove(kind)
        }
        IlvStore.shared.set(kinds.map { $0.rawValue }.sorted(), forKey: IlvGhostScope.key(key, scope))
    }

    /// Whether a status is kept back. "Cancel" goes out only when some status can be shown.
    static func hides(_ activity: PeerInputActivity?, scope: String?) -> Bool {
        let shown = shownKinds(scope: scope)
        guard let activity = activity else {
            return shown.isEmpty
        }
        return !shown.contains(IlvActivityKind.of(activity))
    }
}

// MARK: - Folders where ghost mode is off

/// Folders picked in the ghost settings. The chats in them are worked out from the folder's
/// rules on this device (when the folders change, when the settings change and every ten
/// minutes) and kept as a list of ids, so a request never has to look at the folders.
public enum IlvGhostFolders {
    private static let foldersKey = "ilvtg.ghost.exceptFolders"
    private static let peersKey = "ilvtg.ghost.exceptFolderPeers"

    /// The chats of the picked folders per account, as asked for by every ghost check (each
    /// "typing…" and read receipt).
    private final class Cache: @unchecked Sendable {
        let lock = NSLock()
        var peers: [String: Set<Int64>] = [:]
    }
    private static let cache = Cache()

    static func resetCache() {
        cache.lock.lock()
        cache.peers = [:]
        cache.lock.unlock()
    }

    private static func setPeers(_ peers: [Int64]?, storeKey: String) {
        if let peers = peers {
            IlvStore.shared.set(peers.sorted().map { NSNumber(value: $0) }, forKey: storeKey)
        } else {
            IlvStore.shared.removeObject(forKey: storeKey)
        }
        cache.lock.lock()
        cache.peers[storeKey] = nil
        cache.lock.unlock()
    }

    public static func folderIds(scope: String? = IlvGhostScope.current) -> [Int32] {
        return ((IlvStore.shared.array(forKey: IlvGhostScope.key(foldersKey, scope)) as? [NSNumber]) ?? []).map { $0.int32Value }
    }

    public static func setExcepted(_ folderId: Int32, _ excepted: Bool, account: Account) {
        let scope = account.ilvGhostScope
        var ids = folderIds(scope: scope).filter { $0 != folderId }
        if excepted {
            ids.append(folderId)
        }
        IlvStore.shared.set(ids.sorted().map { NSNumber(value: $0) }, forKey: IlvGhostScope.key(foldersKey, scope))
        let _ = refresh(account: account).start()
    }

    static func contains(_ peerId: PeerId, scope: String?) -> Bool {
        let storeKey = IlvGhostScope.key(peersKey, scope)
        cache.lock.lock()
        defer { cache.lock.unlock() }
        if let peers = cache.peers[storeKey] {
            return peers.contains(peerId.toInt64())
        }
        let peers = Set(((IlvStore.shared.array(forKey: storeKey) as? [NSNumber]) ?? []).map { $0.int64Value })
        if IlvStore.shared.isReady {
            cache.peers[storeKey] = peers
        }
        return peers.contains(peerId.toInt64())
    }

    /// Works out the chats of the picked folders again.
    public static func refresh(account: Account) -> Signal<Void, NoError> {
        let scope = account.ilvGhostScope
        let ids = Set(folderIds(scope: scope))
        if ids.isEmpty {
            if IlvStore.shared.object(forKey: IlvGhostScope.key(peersKey, scope)) != nil {
                setPeers(nil, storeKey: IlvGhostScope.key(peersKey, scope))
            }
            return .single(Void())
        }
        let accountPeerId = account.peerId
        return account.postbox.transaction { transaction -> [Int64] in
            var result = Set<Int64>()
            for filter in _internal_currentChatListFilters(transaction: transaction) {
                guard case let .filter(id, _, _, data) = filter, ids.contains(id) else {
                    continue
                }
                for peerId in data.includePeers.peers + data.includePeers.pinnedPeers {
                    result.insert(peerId.toInt64())
                }
                var groupIds: [PeerGroupId] = [.root]
                if !data.excludeArchived {
                    groupIds.append(Namespaces.PeerGroup.archive)
                }
                for groupId in groupIds {
                    for peer in transaction.getChatListPeers(groupId: groupId, filterPredicate: nil, additionalFilter: nil) {
                        var contactPeerId = peer.id
                        if let secretChat = peer as? TelegramSecretChat {
                            contactPeerId = secretChat.regularPeerId
                        }
                        if ilvFolderIncludes(data, peer: peer, isContact: transaction.isPeerContact(peerId: contactPeerId), accountPeerId: accountPeerId) {
                            result.insert(peer.id.toInt64())
                        }
                    }
                }
            }
            return Array(result)
        }
        |> map { peers -> Void in
            setPeers(peers, storeKey: IlvGhostScope.key(peersKey, scope))
            return Void()
        }
    }

    /// Keeps the list up to date while the account runs.
    static func watch(account: Account) -> Disposable {
        let ticks: Signal<Void, NoError> = Signal { subscriber in
            let timer = SwiftSignalKit.Timer(timeout: 600.0, repeat: true, completion: {
                subscriber.putNext(Void())
            }, queue: Queue.concurrentDefaultQueue())
            subscriber.putNext(Void())
            timer.start()
            return ActionDisposable {
                timer.invalidate()
            }
        }
        return (combineLatest(account.postbox.preferencesView(keys: [PreferencesKeys.chatListFilters]), ticks)
        |> mapToSignal { _ -> Signal<Void, NoError> in
            return refresh(account: account)
        }).start()
    }
}

/// The folder rules of Telegram (ChatListUI's chatListFilterPredicate) without "exclude read" and
/// "exclude muted", which change all the time: a folder of unread chats covers all its chats.
private func ilvFolderIncludes(_ data: ChatListFilterData, peer: Peer, isContact: Bool, accountPeerId: PeerId) -> Bool {
    if data.excludePeers.contains(peer.id) {
        return false
    }
    if data.includePeers.peers.contains(peer.id) || data.includePeers.pinnedPeers.contains(peer.id) {
        return true
    }
    let categories = data.categories
    if let user = peer as? TelegramUser {
        if user.botInfo != nil || user.flags.contains(.isSupport) {
            return categories.contains(.bots)
        }
        if user.id == accountPeerId {
            return false
        }
        return isContact ? categories.contains(.contacts) : categories.contains(.nonContacts)
    }
    if peer is TelegramSecretChat {
        return isContact ? categories.contains(.contacts) : categories.contains(.nonContacts)
    }
    if let channel = peer as? TelegramChannel {
        if case .broadcast = channel.info {
            return categories.contains(.channels)
        }
        return categories.contains(.groups)
    }
    if peer is TelegramGroup || peer is TelegramCommunity {
        return categories.contains(.groups)
    }
    return false
}

/// Methods after which the server marks the account online by itself.
private let ilvOnlineMarkingMethods: Set<String> = [
    "messagessendmessage",
    "messagessendmedia",
    "messagessendmultimedia",
    "messagesforwardmessages",
    "messagessendinlinebotresult",
    "messagessendreaction",
    "messagessendvote",
    "messageseditmessage",
    "messagessendscreenshotnotification",
    "storiessendstory"
]

/// Called for every outgoing request (edit "network-guard"). After sending a message the server
/// shows the account as online; while "hide online" is on, an offline status follows right after
/// the message so the online mark lasts a moment instead of minutes.
func ilvNoteRequest(_ name: String, network: Network) {
    if !IlvGhost.reportsOffline(scope: network.ilvGhostScope) || !ilvOnlineMarkingMethods.contains(ilvNormalizeMethodName(name)) {
        return
    }
    for delay in [0.4, 1.5, 4.0] {
        Queue.concurrentDefaultQueue().after(delay, { [weak network] in
            guard let network = network else {
                return
            }
            let _ = network.request(Api.functions.account.updateStatus(offline: .boolTrue)).start()
        })
    }
}

extension Network {
    func ilvGhostRequest<T>(_ feature: IlvGhostFeature, _ peerId: PeerId?, _ data: (FunctionDescription, Buffer, DeserializeFunctionResponse<T>)) -> Signal<T, MTRpcError> {
        if IlvGhost.isActive(feature, peerId: peerId, scope: self.ilvGhostScope) {
            return .fail(MTRpcError(errorCode: 400, errorDescription: "ILVTG_PRIVACY_BLOCKED"))
        }
        return self.request(data)
    }
}

// MARK: - Method-name guard (telemetry, sponsored content)

/// Telemetry that is never sent, regardless of settings: app event logs and call debug logs.
private let ilvAlwaysBlockedMethods: Set<String> = [
    "helpsaveapplog",
    "phonesavecalldebug",
    "phonesavecalllog"
]

private let ilvSponsoredMethods: Set<String> = [
    "messagesgetsponsoredmessages",
    "messagesviewsponsoredmessage",
    "messagesclicksponsoredmessage",
    "helpgetpromodata"
]

/// "messages.readHistory" -> "messagesreadhistory". Robust against however the generated API
/// spells the qualified name (dot, underscore, case).
/// Runs for every request, so it works on the ASCII bytes the generated names are made of.
func ilvNormalizeMethodName(_ name: String) -> String {
    var bytes: [UInt8] = []
    bytes.reserveCapacity(name.utf8.count)
    for byte in name.utf8 {
        switch byte {
        case UInt8(ascii: "a") ... UInt8(ascii: "z"), UInt8(ascii: "0") ... UInt8(ascii: "9"):
            bytes.append(byte)
        case UInt8(ascii: "A") ... UInt8(ascii: "Z"):
            bytes.append(byte + 32)
        default:
            break
        }
    }
    return String(decoding: bytes, as: UTF8.self)
}

func ilvShouldBlockRequest(_ name: String) -> Bool {
    let method = ilvNormalizeMethodName(name)
    if ilvAlwaysBlockedMethods.contains(method) {
        return true
    }
    if ilvSponsoredMethods.contains(method) && IlvPrivacy.isEnabled(.blockSponsored) {
        return true
    }
    return false
}

// MARK: - Deleted messages

/// Ids of messages the server deleted while "keep deleted messages" was on. They stay in the
/// local database; the chat shows "deleted" next to their time.
///
/// The marks have their own file, deleted.bin in IlvStore's directory: 16 bytes a mark, written at
/// most once a second on the file's own queue. They used to be a list of strings in store.plist,
/// so every deleted message built all 20 000 strings inside Telegram's database transaction and
/// wrote the whole settings file again; and every settings change wrote the marks too.
public enum IlvDeletedMessages {
    private final class Store: @unchecked Sendable {
        let lock = NSLock()
        var loaded = false
        /// Oldest first, as stored. `set` holds the same ids for lookups: asked for every message
        /// bubble, so no string is built per lookup.
        var ids: [MessageId] = []
        var set = Set<MessageId>()
        /// Marked before the store could be read (before the first unlock after a restart).
        var pending: [MessageId] = []
    }

    private static let store = Store()
    /// Where versions up to 1.3 kept the marks, as "peer:namespace:id" strings. Moved to the file
    /// on first use.
    private static let legacyKey = "ilvtg.deleted.v1"
    private static let limit = 20000
    private static let file = IlvFileWriter(fileName: "deleted.bin")
    /// "ILD1", then for every mark, oldest first: the peer id (8 bytes), the namespace and the
    /// message id (4 bytes each), little-endian.
    private static let magic: [UInt8] = [0x49, 0x4C, 0x44, 0x31]
    private static let recordSize = 16

    private static func parse(_ value: String) -> MessageId? {
        let parts = value.split(separator: ":")
        guard parts.count == 3, let peer = Int64(parts[0]), let namespace = Int32(parts[1]), let id = Int32(parts[2]) else {
            return nil
        }
        return MessageId(peerId: PeerId(peer), namespace: namespace, id: id)
    }

    private static func appendBytes(_ value: UInt64, count: Int, to bytes: inout [UInt8]) {
        var rest = value
        for _ in 0 ..< count {
            bytes.append(UInt8(truncatingIfNeeded: rest))
            rest = rest >> 8
        }
    }

    private static func readBytes(_ bytes: [UInt8], at offset: Int, count: Int) -> UInt64 {
        var value: UInt64 = 0
        var index = offset + count - 1
        while index >= offset {
            value = (value << 8) | UInt64(bytes[index])
            index -= 1
        }
        return value
    }

    private static func encode(_ ids: [MessageId]) -> Data {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(magic.count + ids.count * recordSize)
        bytes.append(contentsOf: magic)
        for id in ids {
            appendBytes(UInt64(bitPattern: id.peerId.toInt64()), count: 8, to: &bytes)
            appendBytes(UInt64(UInt32(bitPattern: id.namespace)), count: 4, to: &bytes)
            appendBytes(UInt64(UInt32(bitPattern: id.id)), count: 4, to: &bytes)
        }
        return Data(bytes)
    }

    /// Empty for a file that is not ours.
    private static func decode(_ data: Data) -> [MessageId] {
        let bytes = [UInt8](data)
        guard bytes.count >= magic.count, Array(bytes[0 ..< magic.count]) == magic else {
            return []
        }
        let count = (bytes.count - magic.count) / recordSize
        var result: [MessageId] = []
        result.reserveCapacity(count)
        var offset = magic.count
        for _ in 0 ..< count {
            let peer = Int64(bitPattern: readBytes(bytes, at: offset, count: 8))
            let namespace = Int32(bitPattern: UInt32(truncatingIfNeeded: readBytes(bytes, at: offset + 8, count: 4)))
            let id = Int32(bitPattern: UInt32(truncatingIfNeeded: readBytes(bytes, at: offset + 12, count: 4)))
            result.append(MessageId(peerId: PeerId(peer), namespace: namespace, id: id))
            offset += recordSize
        }
        return result
    }

    /// Encoded when the write happens, from the latest marks: a burst of deletions is written once.
    private static func save() {
        file.schedule {
            store.lock.lock()
            let ids = store.ids
            store.lock.unlock()
            return encode(ids)
        }
    }

    /// Stays unloaded while iOS keeps the files encrypted (before the first unlock after a
    /// restart); IlvStore tries that at most once a second.
    private static func loadIfNeeded() {
        if store.loaded || !IlvStore.shared.isReady {
            return
        }
        guard let data = IlvStore.readFile(file.url) else {
            return
        }
        store.loaded = true
        if data.isEmpty, let legacy = IlvStore.shared.stringArray(forKey: legacyKey) {
            // Once, from store.plist: the strings go only after the file is written, so an app
            // closed meanwhile keeps them.
            store.ids = legacy.compactMap(parse)
            if let url = file.url, (try? encode(store.ids).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])) != nil {
                IlvStore.shared.removeObject(forKey: legacyKey)
            }
        } else {
            store.ids = decode(data)
            if IlvStore.shared.object(forKey: legacyKey) != nil {
                IlvStore.shared.removeObject(forKey: legacyKey)
            }
        }
        store.set = Set(store.ids)
        if !store.pending.isEmpty {
            let pending = store.pending
            store.pending = []
            insertLocked(pending)
        }
    }

    private static func insertLocked(_ ids: [MessageId]) {
        var changed = false
        for id in ids {
            if store.set.insert(id).inserted {
                store.ids.append(id)
                changed = true
            }
        }
        if !changed {
            return
        }
        if store.ids.count > limit {
            let removed = store.ids.prefix(store.ids.count - limit)
            for value in removed {
                store.set.remove(value)
            }
            store.ids.removeFirst(removed.count)
        }
        save()
    }

    /// The chat of the sample messages in the ilvtg settings preview: always shown as deleted.
    public static let previewPeerId = PeerId(namespace: Namespaces.Peer.CloudUser, id: PeerId.Id._internalFromInt64Value(0x7FFFFFF0))

    public static func contains(_ id: MessageId) -> Bool {
        if id.peerId == previewPeerId {
            return true
        }
        store.lock.lock()
        defer { store.lock.unlock() }
        loadIfNeeded()
        return store.set.contains(id) || store.pending.contains(id)
    }

    public static var count: Int {
        store.lock.lock()
        defer { store.lock.unlock() }
        loadIfNeeded()
        return store.ids.count + store.pending.count
    }

    static func add(_ ids: [MessageId]) {
        if ids.isEmpty {
            return
        }
        store.lock.lock()
        defer { store.lock.unlock() }
        loadIfNeeded()
        if !store.loaded {
            // Saving now would replace the stored marks with these.
            store.pending.append(contentsOf: ids)
            return
        }
        insertLocked(ids)
    }

    /// Every marked message, oldest first.
    public static var allIds: [MessageId] {
        store.lock.lock()
        defer { store.lock.unlock() }
        loadIfNeeded()
        return store.ids + store.pending
    }

    /// Forgets the "deleted" marks. The messages themselves stay until the chat is cleared.
    public static func clearMarks() {
        store.lock.lock()
        store.loaded = true
        store.ids = []
        store.set = []
        store.pending = []
        store.lock.unlock()
        file.remove()
        IlvStore.shared.removeObject(forKey: legacyKey)
    }
}

/// Called instead of deleting messages when the server reports them deleted.
func ilvKeepDeletedMessages(transaction: Transaction, ids: [MessageId]) {
    let existing = ids.filter { transaction.getMessage($0) != nil }
    IlvDeletedMessages.add(existing)
    for id in existing {
        // Rewrite the message unchanged so open chats re-render it with the "deleted" mark.
        transaction.updateMessage(id, update: { currentMessage in
            var storeForwardInfo: StoreMessageForwardInfo?
            if let forwardInfo = currentMessage.forwardInfo {
                storeForwardInfo = StoreMessageForwardInfo(authorId: forwardInfo.author?.id, sourceId: forwardInfo.source?.id, sourceMessageId: forwardInfo.sourceMessageId, date: forwardInfo.date, authorSignature: forwardInfo.authorSignature, psaType: forwardInfo.psaType, flags: forwardInfo.flags)
            }
            return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: storeForwardInfo, authorId: currentMessage.author?.id, text: currentMessage.text, attributes: currentMessage.attributes, media: currentMessage.media))
        })
    }
}

func ilvKeepDeletedMessages(transaction: Transaction, globalIds: [Int32]) {
    ilvKeepDeletedMessages(transaction: transaction, ids: transaction.messageIdsForGlobalIds(globalIds))
}

// MARK: - Replies to deleted messages

/// Telegram no longer knows a message it deleted, so a reply to a kept deleted message cannot be
/// sent as a reply. It goes out as a quote instead: the author and the text (or what the message
/// was), in a blockquote above your text. Media that cannot carry text (stickers, round videos,
/// dice, polls...) and texts with no room left are sent without the reply. In an album, only the
/// first item gets the quote. Called by EnqueueMessage.swift (edit "deleted-reply-quote").
func ilvQuoteDeletedReplies(transaction: Transaction, messages: [(Bool, EnqueueMessage)]) -> [(Bool, EnqueueMessage)] {
    var quotedGroups = Set<Int64>()
    return messages.map { item -> (Bool, EnqueueMessage) in
        let (transformedMedia, message) = item
        guard case let .message(text, attributes, inlineStickers, mediaReference, threadId, replyToMessageId, replyToStoryId, localGroupingKey, correlationId, bubbleUpEmojiOrStickersets) = message, let reply = replyToMessageId else {
            return item
        }
        if reply.messageId.namespace != Namespaces.Message.Cloud || reply.messageId.peerId == IlvDeletedMessages.previewPeerId || !IlvDeletedMessages.contains(reply.messageId) {
            return item
        }

        var newText = text
        var newAttributes = attributes
        var addsQuote = ilvCanCarryText(mediaReference?.media)
        if let localGroupingKey = localGroupingKey {
            if quotedGroups.contains(localGroupingKey) {
                addsQuote = false
            } else {
                quotedGroups.insert(localGroupingKey)
            }
        }
        if addsQuote {
            let limit = mediaReference == nil ? 4096 : 1024
            let header = ilvQuoteAuthorName(transaction.getMessage(reply.messageId)?.author) ?? ""
            let room = limit - text.utf16.count - header.utf16.count - 4
            if var body = ilvQuotedText(transaction: transaction, reply: reply), room >= 24 {
                let maxBody = min(room, 400)
                if body.utf16.count > maxBody {
                    var truncated = ""
                    var used = 0
                    for character in body {
                        let length = String(character).utf16.count
                        if used + length > maxBody - 1 {
                            break
                        }
                        truncated.append(character)
                        used += length
                    }
                    body = truncated + "…"
                }
                let quote = header.isEmpty ? body : header + "\n" + body
                let quoteLength = quote.utf16.count
                newText = text.isEmpty ? quote : quote + "\n" + text
                let shift = newText.utf16.count - text.utf16.count

                var entities: [MessageTextEntity] = [MessageTextEntity(range: 0 ..< quoteLength, type: .BlockQuote(isCollapsed: false))]
                if !header.isEmpty {
                    entities.append(MessageTextEntity(range: 0 ..< header.utf16.count, type: .Bold))
                }
                newAttributes = []
                for attribute in attributes {
                    if let textEntities = attribute as? TextEntitiesMessageAttribute {
                        for entity in textEntities.entities {
                            entities.append(MessageTextEntity(range: (entity.range.lowerBound + shift) ..< (entity.range.upperBound + shift), type: entity.type))
                        }
                    } else {
                        newAttributes.append(attribute)
                    }
                }
                newAttributes.append(TextEntitiesMessageAttribute(entities: entities))
            }
        }
        return (transformedMedia, .message(text: newText, attributes: newAttributes, inlineStickers: inlineStickers, mediaReference: mediaReference, threadId: threadId, replyToMessageId: nil, replyToStoryId: replyToStoryId, localGroupingKey: localGroupingKey, correlationId: correlationId, bubbleUpEmojiOrStickersets: bubbleUpEmojiOrStickersets))
    }
}

/// Whether a message with this media may also have text (a caption).
private func ilvCanCarryText(_ media: Media?) -> Bool {
    guard let media = media else {
        return true
    }
    if media is TelegramMediaImage {
        return true
    }
    if let file = media as? TelegramMediaFile {
        return !file.isSticker && !file.isAnimatedSticker && !file.isInstantVideo
    }
    return false
}

/// What to quote: the part you selected, the message's text or what kind of message it was.
private func ilvQuotedText(transaction: Transaction, reply: EngineMessageReplySubject) -> String? {
    if let quote = reply.quote, !quote.text.isEmpty {
        return quote.text
    }
    guard let message = transaction.getMessage(reply.messageId) else {
        return nil
    }
    if !message.text.isEmpty {
        return message.text
    }
    let ru = (Locale.preferredLanguages.first ?? "").hasPrefix("ru")
    for media in message.media {
        if media is TelegramMediaImage {
            return ru ? "Фото" : "Photo"
        }
        if let file = media as? TelegramMediaFile {
            if file.isVoice {
                return ru ? "Голосовое сообщение" : "Voice message"
            } else if file.isInstantVideo {
                return ru ? "Видеосообщение" : "Video message"
            } else if file.isSticker || file.isAnimatedSticker {
                return ru ? "Стикер" : "Sticker"
            } else if file.isAnimated {
                return "GIF"
            } else if file.isVideo {
                return ru ? "Видео" : "Video"
            } else if file.isMusic {
                return ru ? "Музыка" : "Music"
            } else {
                return ru ? "Файл" : "File"
            }
        }
    }
    return ru ? "Удалённое сообщение" : "Deleted message"
}

private func ilvQuoteAuthorName(_ peer: Peer?) -> String? {
    if let user = peer as? TelegramUser {
        let name = [user.firstName, user.lastName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        return name.isEmpty ? nil : name
    } else if let group = peer as? TelegramGroup {
        return group.title
    } else if let channel = peer as? TelegramChannel {
        return channel.title
    }
    return nil
}

// MARK: - Self-destructing and view-once messages

/// Whether opening this message must not mark it as viewed (view-once replay).
func ilvSkipsConsumption(_ message: Message) -> Bool {
    if !IlvPrivacy.isEnabled(.replayViewOnce) {
        return false
    }
    for attribute in message.attributes {
        if attribute is AutoclearTimeoutMessageAttribute {
            return true
        }
        if attribute is AutoremoveTimeoutMessageAttribute && message.id.peerId.namespace == Namespaces.Peer.SecretChat {
            return true
        }
    }
    return false
}

// MARK: - Location emulation

/// A fixed location reported instead of the device's GPS: in the location picker ("send my current
/// location"), for live locations and everywhere else the app asks DeviceLocationManager.
/// DeviceLocationManager reads the same UserDefaults keys directly (it does not link TelegramCore).
public enum IlvLocationEmulation {
    private static let enabledKey = "ilvtg.location.enabled"
    private static let latitudeKey = "ilvtg.location.lat"
    private static let longitudeKey = "ilvtg.location.lon"
    private static let versionPromise = ValuePromise<Int>(0, ignoreRepeated: false)
    private static let versionCounter = Atomic<Int>(value: 0)

    public static var isEnabled: Bool {
        return IlvStore.shared.bool(forKey: enabledKey)
    }

    /// (latitude, longitude) while emulation is on.
    public static var coordinate: (Double, Double)? {
        if !isEnabled {
            return nil
        }
        return (IlvStore.shared.double(forKey: latitudeKey), IlvStore.shared.double(forKey: longitudeKey))
    }

    public static func enable(latitude: Double, longitude: Double) {
        IlvStore.shared.set(latitude, forKey: latitudeKey)
        IlvStore.shared.set(longitude, forKey: longitudeKey)
        IlvStore.shared.set(true, forKey: enabledKey)
        notify()
    }

    public static func disable() {
        IlvStore.shared.set(false, forKey: enabledKey)
        notify()
    }

    private static func notify() {
        versionPromise.set(versionCounter.modify { $0 + 1 })
    }

    /// Fires on subscription and on every change.
    public static var updates: Signal<Void, NoError> {
        return versionPromise.get() |> map { _ in Void() }
    }
}

// MARK: - Fake passcode

/// A second app passcode. Entering it on the lock screen logs every account out on the server,
/// wipes all local data and, if chosen, deletes the Telegram accounts for good.
public enum IlvDuress {
    public enum Action: Int {
        case logout = 0
        case deleteAccounts = 1
    }

    private static let keychainAccount = "duress"
    private static let actionKey = "ilvtg.duress.action"
    private static let pendingDeletionKey = "ilvtg.duress.pendingDeletion"

    /// salt (16 bytes) + PBKDF2 hash (32 bytes), in the Keychain of this device only.
    public static var isSet: Bool {
        return IlvKeychain.data(keychainAccount) != nil
    }

    public static func set(code: String) {
        let salt = IlvKeychain.randomSalt()
        let derived = IlvKeychain.derive(code, salt: salt)
        if derived.isEmpty {
            return
        }
        IlvKeychain.set(salt + derived, keychainAccount)
    }

    public static func clear() {
        IlvKeychain.set(nil, keychainAccount)
    }

    public static var action: Action {
        get {
            return Action(rawValue: IlvStore.shared.integer(forKey: actionKey)) ?? .logout
        }
        set {
            IlvStore.shared.set(newValue.rawValue, forKey: actionKey)
        }
    }

    public static func matches(_ code: String) -> Bool {
        guard !code.isEmpty, let stored = IlvKeychain.data(keychainAccount), stored.count == 48 else {
            return false
        }
        let salt = stored.prefix(16)
        let expected = stored.suffix(32)
        let derived = IlvKeychain.derive(code, salt: Data(salt))
        return !derived.isEmpty && derived == Data(expected)
    }

    /// Marks every account as logged out. managedCleanupAccounts then logs each one out on the
    /// server and deletes its data; with .deleteAccounts it deletes the account first
    /// (edit "duress-delete").
    public static func trigger(accountManager: AccountManager<TelegramAccountManagerTypes>) {
        let deleteAccounts = action == .deleteAccounts
        ilvWipePersonalData()
        let _ = (accountManager.transaction { transaction -> [AccountRecordId] in
            return transaction.getRecords().map { $0.id }
        }
        |> mapToSignal { ids -> Signal<Void, NoError> in
            if deleteAccounts {
                IlvStore.shared.set(ids.map { NSNumber(value: $0.int64) }, forKey: pendingDeletionKey)
            }
            return combineLatest(ids.map { logoutFromAccount(id: $0, accountManager: accountManager, alreadyLoggedOutRemotely: false) })
            |> map { _ in Void() }
        }).start()
    }

    /// Whether this account must be deleted (not only logged out); forgets the mark.
    static func takePendingDeletion(_ id: AccountRecordId) -> Bool {
        var pending = (IlvStore.shared.array(forKey: pendingDeletionKey) as? [NSNumber]) ?? []
        guard let index = pending.firstIndex(where: { $0.int64Value == id.int64 }) else {
            return false
        }
        pending.remove(at: index)
        IlvStore.shared.set(pending, forKey: pendingDeletionKey)
        return true
    }
}

/// Everything ilvtg keeps about people and chats, for the fake passcode: kept deleted messages and
/// edits, per-chat ghost choices, read marks, locked and hidden chats, templates, filters, the
/// activity log and tracked people, profile history, the emulated location, chat exports,
/// "online" alerts, streaks and call recordings. Settings stay, so the app looks as it did.
func ilvWipePersonalData() {
    IlvDeletedMessages.clearMarks()
    IlvEditHistory.clear()
    IlvGhost.resetAllPeerOverrides()
    IlvLocationEmulation.disable()
    IlvStore.shared.removeObjects(withPrefixes: [
        "ilvtg.deleted.",
        "ilvtg.ghost.peers",
        "ilvtg.ghost.readFloor",
        "ilvtg.ghost.exceptFolder",
        "ilvtg.lockedChats",
        "ilvtg.hiddenChats",
        "ilvtg.templates",
        "ilvtg.filter.",
        "ilvtg.tracking.",
        "ilvtg.autoArchive.",
        "ilvtg.location.lat",
        "ilvtg.location.lon",
        "ilvtg.streaks"
    ])
    IlvFilter.resetCache()
    IlvHiddenChats.resetCache()
    IlvGhostRead.resetCache()
    IlvGhostFolders.resetCache()
    IlvTracking.wipe()
    IlvProfileHistory.wipe()
    IlvStreaks.wipe()
    IlvCallRecordings.wipe()
    ilvRemoveChatExports()
    UNUserNotificationCenter.current().removeAllDeliveredNotifications()
    UNUserNotificationCenter.current().removeAllPendingNotificationRequests()
}

/// Chat exports left in the temporary folder (the share sheet removes its file when it closes;
/// this catches one left by a crash or a killed app).
func ilvRemoveChatExports() {
    let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ilvtg-export", isDirectory: true)
    try? FileManager.default.removeItem(at: directory)
}

/// Runs before auth.logOut while an account is being cleaned up.
func ilvDuressBeforeLogout(id: AccountRecordId, network: Network) -> Signal<Void, NoError> {
    if !IlvDuress.takePendingDeletion(id) {
        return .single(Void())
    }
    return network.request(Api.functions.account.deleteAccount(flags: 0, reason: "", password: nil))
    |> map { _ in Void() }
    |> `catch` { _ -> Signal<Void, NoError> in
        return .single(Void())
    }
    |> take(1)
}

// MARK: - Appearance and tab bar

public enum IlvAppearance {
    /// Read directly (same key) by ChatMessageBackground, which does not link TelegramCore.
    private static let bubbleAlphaKey = "ilvtg.bubbleAlpha"

    public static let bubbleAlphaPresets: [Double] = [1.0, 0.85, 0.7, 0.5, 0.3]

    private static let deletedMessageAlphaKey = "ilvtg.deletedMessageAlpha"

    public static let deletedMessageAlphaPresets: [Double] = [1.0, 0.75, 0.5, 0.3]

    /// Opacity of messages kept after the other side deleted them. Half-transparent by default,
    /// so they stand out from the rest of the chat.
    public static var deletedMessageAlpha: Double {
        get {
            if IlvStore.shared.object(forKey: deletedMessageAlphaKey) == nil {
                return 0.5
            }
            let value = IlvStore.shared.double(forKey: deletedMessageAlphaKey)
            return value > 0.0 ? min(1.0, value) : 1.0
        }
        set {
            IlvStore.shared.set(newValue, forKey: deletedMessageAlphaKey)
        }
    }

    /// Accent colors offered in Settings → ilvtg → Appearance: id, day color, night color.
    public static let accentPresets: [(String, UInt32, UInt32)] = [
        ("blue", 0x007aff, 0x3e88f7),
        ("cherry", 0xb3133d, 0xe0446a),
        ("pink", 0xd6336c, 0xf06595),
        ("purple", 0x7048e8, 0x9775fa),
        ("orange", 0xe8590c, 0xff922b),
        ("green", 0x2b8a3e, 0x51cf66),
        ("teal", 0x0b7285, 0x22b8cf),
        ("red", 0xc92a2a, 0xff6b6b)
    ]

    /// The chosen accent preset. Cherry unless the user picked another one (or turned the old
    /// "cherry accent" switch off, which means Telegram's blue).
    public static var accentId: String {
        get {
            if let value = IlvStore.shared.string(forKey: "ilvtg.accent") {
                return value
            }
            return IlvPrivacy.isEnabled(.cherryAccent) ? "cherry" : "blue"
        }
        set {
            IlvStore.shared.set(newValue, forKey: "ilvtg.accent")
        }
    }

    /// Day and night colors of the chosen accent; nil for Telegram's own blue.
    public static var accentColors: (UInt32, UInt32)? {
        let id = accentId
        guard id != "blue", let preset = accentPresets.first(where: { $0.0 == id }) else {
            return nil
        }
        return (preset.1, preset.2)
    }

    /// Opacity of message bubbles, 1.0 = opaque.
    public static var bubbleAlpha: Double {
        get {
            let value = IlvStore.shared.double(forKey: bubbleAlphaKey)
            return value > 0.0 ? min(1.0, value) : 1.0
        }
        set {
            IlvStore.shared.set(newValue, forKey: bubbleAlphaKey)
        }
    }
}

public enum IlvTabs {
    /// Same keys are read directly by TabBarComponent, which does not link TelegramCore.
    private static let hideContactsKey = "ilvtg.tabs.hideContacts"
    private static let hideTitlesKey = "ilvtg.tabs.hideTitles"
    private static let versionPromise = ValuePromise<Int>(0, ignoreRepeated: false)
    private static let versionCounter = Atomic<Int>(value: 0)

    public static var hideContacts: Bool {
        get {
            return IlvStore.shared.bool(forKey: hideContactsKey)
        }
        set {
            IlvStore.shared.set(newValue, forKey: hideContactsKey)
            notify()
        }
    }

    public static var hideTitles: Bool {
        get {
            return IlvStore.shared.bool(forKey: hideTitlesKey)
        }
        set {
            IlvStore.shared.set(newValue, forKey: hideTitlesKey)
            notify()
        }
    }

    private static func notify() {
        versionPromise.set(versionCounter.modify { $0 + 1 })
    }

    /// Tab order: "standard" (Contacts, Calls, Chats, Settings), "chatsFirst" or "chatsLast".
    public static var order: String {
        get {
            return IlvStore.shared.string(forKey: "ilvtg.tabs.order") ?? "standard"
        }
        set {
            IlvStore.shared.set(newValue, forKey: "ilvtg.tabs.order")
            notify()
        }
    }

    /// Custom tab titles, by the title Telegram gives the tab. Read by TabBarComponent from
    /// UserDefaults (mirrored key).
    public static var titles: [String: String] {
        get {
            return (IlvStore.shared.dictionary(forKey: "ilvtg.tabs.titles") as? [String: String]) ?? [:]
        }
        set {
            IlvStore.shared.set(newValue, forKey: "ilvtg.tabs.titles")
            notify()
        }
    }

    /// Fires after the first change, then on every change.
    public static var changed: Signal<Void, NoError> {
        return versionPromise.get() |> filter { $0 > 0 } |> map { _ in Void() }
    }
}

// MARK: - Locked chats

/// Chats that open only after Face ID / Touch ID / the device passcode. The check itself is in
/// TelegramUI (IlvChatLockGate).
public enum IlvChatLock {
    private static let key = "ilvtg.lockedChats"

    public static var lockedPeerIds: [Int64] {
        return (IlvStore.shared.array(forKey: key) as? [NSNumber])?.map { $0.int64Value } ?? []
    }

    public static func isLocked(_ peerId: PeerId) -> Bool {
        return lockedPeerIds.contains(peerId.toInt64())
    }

    public static func setLocked(_ peerId: PeerId, _ value: Bool) {
        var ids = lockedPeerIds.filter { $0 != peerId.toInt64() }
        if value {
            ids.append(peerId.toInt64())
        }
        IlvStore.shared.set(ids.map { NSNumber(value: $0) }, forKey: key)
    }
}

// MARK: - Reading in ghost mode

/// Chats read on this device while ghost mode kept the read receipt from the server. The server
/// still reports them unread, and Telegram resets local read marks to the server's whenever it
/// reloads chats; the mark kept here is applied again after every such reset (edits
/// "ghost-read-*"), so the chat stays read here and unread for the sender.
public enum IlvGhostRead {
    private static let key = "ilvtg.ghost.readFloor"

    /// Postbox asks for every chat whose read state the server resends (a chat list reload asks
    /// for many), so the marks are parsed once and kept here.
    private final class Cache: @unchecked Sendable {
        let lock = NSLock()
        var floors: [Int64: Int32]?
    }
    private static let cache = Cache()

    private static func floorsLocked() -> [Int64: Int32] {
        if let floors = cache.floors {
            return floors
        }
        var floors: [Int64: Int32] = [:]
        for (peerKey, value) in IlvStore.shared.dictionary(forKey: key) ?? [:] {
            if let peerId = Int64(peerKey), let number = value as? NSNumber {
                floors[peerId] = number.int32Value
            }
        }
        if IlvStore.shared.isReady {
            cache.floors = floors
        }
        return floors
    }

    static func floor(_ peerId: PeerId) -> Int32? {
        cache.lock.lock()
        defer { cache.lock.unlock() }
        return floorsLocked()[peerId.toInt64()]
    }

    static func record(_ peerId: PeerId, maxIncomingReadId: Int32) {
        install()
        cache.lock.lock()
        defer { cache.lock.unlock() }
        guard IlvStore.shared.isReady else {
            // Saving now would replace the stored marks with this one.
            return
        }
        var floors = floorsLocked()
        let peerKey = peerId.toInt64()
        if let current = floors[peerKey], current >= maxIncomingReadId {
            return
        }
        floors[peerKey] = maxIncomingReadId
        if floors.count > 3000, let anyKey = floors.keys.first(where: { $0 != peerKey }) {
            floors.removeValue(forKey: anyKey)
        }
        cache.floors = floors
        var values: [String: NSNumber] = [:]
        for (id, floor) in floors {
            values[String(id)] = NSNumber(value: floor)
        }
        IlvStore.shared.set(values, forKey: key)
    }

    /// After the stored marks were removed (fake passcode).
    static func resetCache() {
        cache.lock.lock()
        cache.floors = nil
        cache.lock.unlock()
    }

    /// Lets Postbox ask for the kept mark (edit "ghost-read-floor-hook"). Postbox puts the mark back
    /// without asking the server again (edit "ghost-read-floor-apply"), so nothing loops.
    public static func install() {
        if postboxIncomingReadFloor == nil {
            postboxIncomingReadFloor = { peerId in
                return IlvGhostRead.floor(peerId)
            }
        }
    }
}


// MARK: - Reactions display

/// Reactions to draw under a message or next to its time (edits "hide-reactions-*"): none while
/// "Hide reactions" is on, except reaction tags in Saved Messages.
public func ilvDisplayedReactionsAndPeers(accountPeerId: EnginePeer.Id, accountPeer: EnginePeer?, message: Message) -> (reactions: [MessageReaction], peers: [(MessageReaction.Reaction, EnginePeer)]) {
    if IlvPrivacy.isEnabled(.hideReactions) && !message.areReactionsTags(accountPeerId: accountPeerId) {
        return ([], [])
    }
    return mergedMessageReactionsAndPeers(accountPeerId: accountPeerId, accountPeer: accountPeer, message: message)
}

public func ilvDisplayedReactions(attributes: [MessageAttribute], isTags: Bool) -> ReactionsMessageAttribute? {
    if IlvPrivacy.isEnabled(.hideReactions) && !isTags {
        return nil
    }
    return mergedMessageReactions(attributes: attributes, isTags: isTags)
}

// MARK: - Chat effects

/// Particles over the chat wallpaper, behind the messages, or over the whole app (Settings →
/// ilvtg → Appearance → Chat Effects). Drawn by IlvChatEffectNode and IlvAppEffectView in
/// TelegramUI, which follow `didChangeNotification`.
public enum IlvChatEffect: String, CaseIterable {
    case off
    case snow
    case rain
    case petals
    case leaves
    case hearts
    case stars
    case confetti
    case fireflies

    /// How many particles are on screen at once.
    public enum Amount: String, CaseIterable {
        case few
        case normal
        case many

        public var factor: Float {
            switch self {
            case .few:
                return 0.5
            case .normal:
                return 1.0
            case .many:
                return 2.0
            }
        }
    }

    /// How fast they move.
    public enum Speed: String, CaseIterable {
        case slow
        case normal
        case fast

        public var factor: Double {
            switch self {
            case .slow:
                return 0.6
            case .normal:
                return 1.0
            case .fast:
                return 1.6
            }
        }
    }

    /// What the snow is made of.
    public enum SnowLook: String, CaseIterable {
        case flakes
        case crystals
    }

    public static let didChangeNotification = Notification.Name("ilvtg.chatEffectChanged")

    private static let defaultsKey = "ilvtg.chatEffect"
    private static let amountKey = "ilvtg.chatEffect.amount"
    private static let speedKey = "ilvtg.chatEffect.speed"
    private static let snowLookKey = "ilvtg.chatEffect.snowLook"
    private static let everywhereKey = "ilvtg.chatEffect.everywhere"

    public static var current: IlvChatEffect {
        get {
            return IlvChatEffect(rawValue: IlvStore.shared.string(forKey: defaultsKey) ?? "") ?? .off
        }
        set {
            IlvStore.shared.set(newValue.rawValue, forKey: defaultsKey)
            changed()
        }
    }

    public static var amount: Amount {
        get {
            return Amount(rawValue: IlvStore.shared.string(forKey: amountKey) ?? "") ?? .normal
        }
        set {
            IlvStore.shared.set(newValue.rawValue, forKey: amountKey)
            changed()
        }
    }

    public static var speed: Speed {
        get {
            return Speed(rawValue: IlvStore.shared.string(forKey: speedKey) ?? "") ?? .normal
        }
        set {
            IlvStore.shared.set(newValue.rawValue, forKey: speedKey)
            changed()
        }
    }

    public static var snowLook: SnowLook {
        get {
            return SnowLook(rawValue: IlvStore.shared.string(forKey: snowLookKey) ?? "") ?? .flakes
        }
        set {
            IlvStore.shared.set(newValue.rawValue, forKey: snowLookKey)
            changed()
        }
    }

    /// Over the whole app (chat list, settings, chats) instead of only behind the messages.
    public static var everywhere: Bool {
        get {
            return IlvStore.shared.bool(forKey: everywhereKey)
        }
        set {
            IlvStore.shared.set(newValue, forKey: everywhereKey)
            changed()
        }
    }

    private static func changed() {
        NotificationCenter.default.post(name: didChangeNotification, object: nil)
    }
}
