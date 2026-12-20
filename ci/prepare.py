#!/usr/bin/env python3
"""Turn a pristine Telegram-iOS checkout (pinned in upstream.json) into ilvtg.

Every change is an exact-text edit with an expected match count. If upstream code drifts and an
anchor no longer matches, the script stops with the file and the edit name instead of producing
a build that silently lacks a privacy change.
"""
import argparse
import json
import os
import re
import shutil
import subprocess
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def read_exact(path: Path) -> str:
    with open(path, encoding="utf-8", newline="") as handle:
        return handle.read()


def write_exact(path: Path, text: str):
    with open(path, "w", encoding="utf-8", newline="") as handle:
        handle.write(text)


class _Skip(Exception):
    pass


def _reported(method):
    """With --report a failed change is recorded and skipped, so the rest still gets checked."""
    def wrapper(self, *args, **kwargs):
        try:
            return method(self, *args, **kwargs)
        except _Skip:
            return None
    return wrapper


class Tree:
    """Applies edits to the checkout. With dry_run, edits are kept in memory and nothing is
    written, so the whole patch set can be checked against an unpacked source archive."""

    def __init__(self, source: Path, dry_run: bool = False, report: bool = False):
        self.source = source
        self.dry_run = dry_run or report
        self.report = report
        self.errors = []
        self.pending = {}
        self.applied = []

    def fail(self, message: str):
        """Stops on the first mismatch, or with --report lists every mismatch at the end."""
        if self.report:
            self.errors.append(message)
            raise _Skip()
        raise SystemExit(message)

    def _read(self, relpath: str) -> str:
        if relpath in self.pending:
            return self.pending[relpath]
        path = self.source / relpath
        if not path.is_file():
            self.fail(f"[ilvtg] {relpath} is missing")
        return read_exact(path)

    def _write(self, relpath: str, text: str):
        if self.dry_run:
            self.pending[relpath] = text
        else:
            write_exact(self.source / relpath, text)

    @_reported
    def edit(self, name: str, relpath: str, old: str, new: str, count: int = 1):
        text = self._read(relpath)
        found = text.count(old)
        if found != count:
            self.fail(f"[ilvtg] edit '{name}': expected {count} match(es) in {relpath}, found {found}")
        self._write(relpath, text.replace(old, new))
        self.applied.append(name)

    @_reported
    def copy(self, name: str, src: Path, relpath: str):
        dst = self.source / relpath
        if dst.exists() or relpath in self.pending:
            self.fail(f"[ilvtg] copy '{name}': {relpath} already exists")
        if not src.is_file():
            self.fail(f"[ilvtg] copy '{name}': {src} is missing")
        if self.dry_run:
            self.pending[relpath] = read_exact(src)
        else:
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
        self.applied.append(name)

    @_reported
    def replace_region(self, name: str, relpath: str, start: str, end: str, new: str):
        """Replaces the text from `start` (inclusive) up to `end` (exclusive); both anchors must
        occur exactly once."""
        text = self._read(relpath)
        for anchor in (start, end):
            found = text.count(anchor)
            if found != 1:
                self.fail(f"[ilvtg] edit '{name}': expected 1 match of an anchor in {relpath}, found {found}")
        begin = text.index(start)
        finish = text.index(end)
        if finish < begin:
            self.fail(f"[ilvtg] edit '{name}': anchors out of order in {relpath}")
        self._write(relpath, text[:begin] + new + text[finish:])
        self.applied.append(name)

    @_reported
    def copy_binary(self, name: str, src: Path, relpath: str):
        """Copies a binary file (an image); in a dry run only checks that the source exists."""
        dst = self.source / relpath
        if dst.exists() or relpath in self.pending:
            self.fail(f"[ilvtg] copy '{name}': {relpath} already exists")
        if not src.is_file():
            self.fail(f"[ilvtg] copy '{name}': {src} is missing")
        if self.dry_run:
            self.pending[relpath] = ""
        else:
            dst.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(src, dst)
        self.applied.append(name)

    @_reported
    def write(self, name: str, relpath: str, text: str):
        """Creates or replaces a whole file."""
        self._write_new(relpath, text)
        self.applied.append(name)

    def _write_new(self, relpath: str, text: str):
        if self.dry_run:
            self.pending[relpath] = text
        else:
            dst = self.source / relpath
            dst.parent.mkdir(parents=True, exist_ok=True)
            write_exact(dst, text)

    @_reported
    def remove(self, name: str, relpath: str):
        if not (self.source / relpath).is_file():
            self.fail(f"[ilvtg] remove '{name}': {relpath} is missing")
        if not self.dry_run:
            (self.source / relpath).unlink()
        self.applied.append(name)

    @_reported
    def append(self, name: str, relpath: str, text: str):
        current = self._read(relpath)
        if not current.endswith("\n"):
            current += "\n"
        self._write(relpath, current + text)
        self.applied.append(name)


CORE = "submodules/TelegramCore/Sources/"


def ghost(t: Tree, name: str, relpath: str, method: str, feature: str, peer: str, count: int = 1):
    """Route one ghost-mode request through Network.ilvGhostRequest, which knows the chat."""
    t.edit(name, CORE + relpath,
           f"network.request(Api.functions.{method}(",
           f"network.ilvGhostRequest(.{feature}, {peer}, Api.functions.{method}(",
           count=count)


def privacy_layer(t: Tree):
    for name in ["IlvStore", "IlvPrivacy", "IlvVoice", "IlvEffects", "IlvChatExport", "IlvAyuFeatures", "IlvTools", "IlvSpy", "IlvPalette", "IlvStreaks", "IlvBark"]:
        t.copy("core-" + name, ROOT / f"src/TelegramCore/{name}.swift", CORE + f"Ilv/{name}.swift")

    # Single choke point for telemetry and sponsored content: both request entry points of
    # Network refuse those methods.
    guard = ("            if ilvShouldBlockRequest(data.0.name) {\n"
             "                subscriber.putError(MTRpcError(errorCode: 400, errorDescription: \"ILVTG_PRIVACY_BLOCKED\"))\n"
             "                return EmptyDisposable\n"
             "            }\n"
             "            ilvNoteRequest(data.0.name, network: self)\n")
    t.edit("network-guard", CORE + "Network/Network.swift",
           "        return Signal { [requestService, requestGate] subscriber in\n"
           "            let request = NetworkEngineRequest(\n",
           "        return Signal { [requestService, requestGate] subscriber in\n"
           + guard +
           "            let request = NetworkEngineRequest(\n")
    t.edit("network-guard-2", CORE + "Network/Network.swift",
           "        return Signal { [requestService, requestGate] subscriber in\n"
           "            let isLaunchLead = asLaunchLead && launchLeadAvailable.swap(false)\n",
           "        return Signal { [requestService, requestGate] subscriber in\n"
           + guard +
           "            let isLaunchLead = asLaunchLead && launchLeadAvailable.swap(false)\n")

    # Ghost mode, per chat. These are all the places in the pinned commit that send the
    # methods (grep "functions.messages.readHistory" etc.); each catches the error.
    read = "readReceipts"
    ghost(t, "ghost-read-secret", "State/SynchronizePeerReadState.swift", "messages.readEncryptedHistory", read, "peerId")
    ghost(t, "ghost-read-channel", "State/SynchronizePeerReadState.swift", "channels.readHistory", read, "peerId")
    ghost(t, "ghost-read-history", "State/SynchronizePeerReadState.swift", "messages.readHistory", read, "peerId")
    ghost(t, "ghost-read-all-channels", "TelegramEngine/Messages/MarkAllChatsAsRead.swift", "channels.readHistory", read, "peerId")
    ghost(t, "ghost-read-all-chats", "TelegramEngine/Messages/MarkAllChatsAsRead.swift", "messages.readHistory", read, "peerId")
    # Threads (comments, forum topics) and channel direct messages are read through one queue.
    ghost(t, "ghost-read-thread", "State/PendingThreadReads.swift", "messages.readDiscussion", read, "peerId")
    ghost(t, "ghost-read-saved", "State/PendingThreadReads.swift", "messages.readSavedHistory", read, "peerId")
    # The new sync engine (ilvtg keeps it off, edit "lean-sync-core-off"): blocked there as well.
    ghost(t, "ghost-core-read-secret", "State/Core/SyncCoreReadStateExecutors.swift", "messages.readEncryptedHistory", read, "peerId")
    ghost(t, "ghost-core-read-channel", "State/Core/SyncCoreReadStateExecutors.swift", "channels.readHistory", read, "peerId")
    ghost(t, "ghost-core-read-history", "State/Core/SyncCoreReadStateExecutors.swift", "messages.readHistory", read, "peerId")
    ghost(t, "ghost-core-read-thread", "State/Core/SyncCoreReadStateExecutors.swift", "messages.readDiscussion", read, "peerId")
    ghost(t, "ghost-core-read-saved", "State/Core/SyncCoreReadStateExecutors.swift", "messages.readSavedHistory", read, "peerId")
    # Telegram 13.5 brought a new sync engine that the server switches on for some accounts. ilvtg
    # keeps Telegram's long-standing path: ghost mode's read protection is built and checked on it.
    t.edit("lean-sync-core-off", CORE + "State/LeanSyncCoreSwitch.swift",
           "func resolveUseLeanSyncCore(appConfiguration: AppConfiguration, settings: LeanSyncCoreSettings?, lastServerKey: Bool?) -> Bool {\n",
           "func resolveUseLeanSyncCore(appConfiguration: AppConfiguration, settings: LeanSyncCoreSettings?, lastServerKey: Bool?) -> Bool {\n"
           "    if !ilvAllowsLeanSyncCore {\n"
           "        return false\n"
           "    }\n")
    ghost(t, "ghost-contents-live", "State/AccountViewTracker.swift", "messages.readMessageContents", read, "peerId")
    ghost(t, "ghost-contents-live-channel", "State/AccountViewTracker.swift", "channels.readMessageContents", read, "peerId")
    # Mentions only: the same file also marks the reactions and poll votes on your own messages
    # as seen. That mark is private (nobody is told) and is left to reach the server, or the
    # reaction badge comes back every time the server's counters are reloaded.
    t.edit("ghost-contents-mentions", CORE + "State/ManagedConsumePersonalMessagesActions.swift",
           "        return requestRetryingTransientErrors(network.request(Api.functions.messages.readMessageContents(id: [id.id])), logTag: \"ConsumePersonalMessagesActions\", describe: { \"messages.readMessageContents\" })\n"
           "            |> map(Optional.init)\n",
           "        return requestRetryingTransientErrors(network.ilvGhostRequest(.readReceipts, id.peerId, Api.functions.messages.readMessageContents(id: [id.id])), logTag: \"ConsumePersonalMessagesActions\", describe: { \"messages.readMessageContents\" })\n"
           "            |> map(Optional.init)\n")
    t.edit("ghost-contents-mentions-channel", CORE + "State/ManagedConsumePersonalMessagesActions.swift",
           "            return requestRetryingTransientErrors(network.request(Api.functions.channels.readMessageContents(channel: inputChannel, id: [id.id])), logTag: \"ConsumePersonalMessagesActions\", describe: { \"channels.readMessageContents\" })\n"
           "                |> `catch` { _ -> Signal<Api.Bool, NoError> in\n",
           "            return requestRetryingTransientErrors(network.ilvGhostRequest(.readReceipts, id.peerId, Api.functions.channels.readMessageContents(channel: inputChannel, id: [id.id])), logTag: \"ConsumePersonalMessagesActions\", describe: { \"channels.readMessageContents\" })\n"
           "                |> `catch` { _ -> Signal<Api.Bool, NoError> in\n")
    ghost(t, "ghost-contents", "State/ManagedSynchronizeConsumeMessageContentsOperations.swift", "messages.readMessageContents", read, "peerId")
    ghost(t, "ghost-contents-channel", "State/ManagedSynchronizeConsumeMessageContentsOperations.swift", "channels.readMessageContents", read, "peerId")
    # Typing statuses carry the activity, so single statuses can be let through.
    ghost(t, "ghost-typing", "State/ManagedLocalInputActivities.swift", "messages.setTyping", "activity(activity)", "peerId")
    ghost(t, "ghost-typing-secret", "State/ManagedLocalInputActivities.swift", "messages.setEncryptedTyping", "activity(activity)", "peerId")
    ghost(t, "ghost-typing-draft", "State/TypingDraftStop.swift", "messages.setTyping", "typing", "peerId")
    ghost(t, "ghost-stories-read", "State/ManagedSynchronizeViewStoriesOperations.swift", "stories.readStories", "storyViews", "peer.id")
    ghost(t, "ghost-stories-views", "TelegramEngine/Messages/Stories.swift", "stories.incrementStoryViews", "storyViews", "peerId")

    # "Online" pings become "offline" pings, which also cancel the online status the server
    # sets after you send a message.
    t.edit("ghost-online", CORE + "State/ManagedAccountPresence.swift",
           "request = self.network.request(Api.functions.account.updateStatus(offline: .boolFalse))\n",
           "request = self.network.request(Api.functions.account.updateStatus(offline: IlvGhost.reportsOffline(scope: self.network.ilvGhostScope) ? .boolTrue : .boolFalse))\n")


def widget_privacy(t: Tree):
    # Telegram 13.5 shows bots' message widgets. A widget may ask its bot for data on its own when
    # it appears on screen, which tells the bot the chat was opened. In a chat where ghost mode
    # hides reading, a widget's request goes out only right after a finger touched a widget.
    t.edit("widget-touch-time", "submodules/TelegramUI/Components/MessageWidget/MessageWidget/Sources/MessageWidgetView.swift",
           "    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {\n"
           "        super.touchesBegan(touches, with: event)\n",
           "    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {\n"
           "        super.touchesBegan(touches, with: event)\n"
           "        ilvMessageWidgetLastTouch = CACurrentMediaTime()\n")
    t.append("widget-touch-var", "submodules/TelegramUI/Components/MessageWidget/MessageWidget/Sources/MessageWidgetView.swift",
             "\n/// ilvtg: when a finger last touched a message widget (edit \"widget-ghost\").\n"
             "nonisolated(unsafe) public var ilvMessageWidgetLastTouch: Double = 0.0\n")
    t.edit("widget-ghost", "submodules/TelegramUI/Components/Chat/ChatMessageWidgetBubbleContentNode/Sources/ChatMessageWidgetBubbleContentNode.swift",
           "            case let .request(id, data, wallet):\n",
           "            case let .request(id, data, wallet):\n"
           "                if IlvGhost.isActive(.readReceipts, peerId: item.message.id.peerId, scope: item.context.account.ilvGhostScope) && CACurrentMediaTime() - ilvMessageWidgetLastTouch > 10.0 {\n"
           "                    // ilvtg: ghost mode. A request the widget makes on its own would tell the bot\n"
           "                    // that the chat is open; only one right after your touch goes out.\n"
           "                    instance.completeRequest(id: id, outcome: messageWidgetRequestOutcome(.failed))\n"
           "                    break\n"
           "                }\n")


def calls_and_accounts(t: Tree):
    # Calls via server: a peer-to-peer call shows the other side your IP address. With the option
    # on (default), a private call uses only Telegram's relays.
    t.edit("calls-via-server", "submodules/TelegramVoip/Sources/OngoingCallContext.swift",
           "                var allowP2P = allowP2P\n",
           "                var allowP2P = allowP2P\n"
           "                if IlvPrivacy.isEnabled(.callsViaServer) {\n"
           "                    allowP2P = false\n"
           "                }\n")
    # Up to 10 accounts instead of 3 (4 with Premium).
    t.edit("accounts-limit", "submodules/AccountUtils/Sources/AccountUtils.swift",
           "public let maximumNumberOfAccounts = 3\npublic let maximumPremiumNumberOfAccounts = 4\n",
           "public let maximumNumberOfAccounts = 10\npublic let maximumPremiumNumberOfAccounts = 10\n")
    t.edit("accounts-limit-settings", "submodules/TelegramUI/Components/PeerInfo/PeerInfoScreen/Sources/PeerInfoScreenSettingsActions.swift",
           "                if count >= maximumAvailableAccounts {\n",
           "                maximumAvailableAccounts = max(maximumAvailableAccounts, 10)\n"
           "                if count >= maximumAvailableAccounts {\n")
    t.edit("accounts-limit-settings-v2", "submodules/TelegramUI/Components/Settings/SettingsModel/Sources/SettingsRows.swift",
           "    return (count, limit, count >= limit)\n",
           "    limit = max(limit, 10)\n"
           "    return (count, limit, count >= limit)\n")


# Chat item nodes that show reactions under a message or next to its time. Each reads them
# through the two TelegramCore helpers; with "Hide reactions" on they go through ilvtg's wrappers,
# which return nothing (reaction tags in Saved Messages stay). Sending reactions is untouched: the
# reaction menu and ChatController keep reading the real ones. Numbers are the expected matches of
# mergedMessageReactionsAndPeers( and of mergedMessageReactions( in each file.
REACTION_DISPLAY_FILES = {
    "ChatMessageAnimatedStickerItemNode": (1, 1),
    "ChatMessageAttachedContentNode": (1, 0),
    "ChatMessageBubbleItemNode": (1, 3),
    "ChatMessageContactBubbleContentNode": (1, 0),
    "ChatMessageFactCheckBubbleContentNode": (1, 0),
    "ChatMessageGiveawayBubbleContentNode": (1, 0),
    "ChatMessageInstantVideoItemNode": (0, 1),
    "ChatMessageInteractiveFileNode": (1, 0),
    "ChatMessageInteractiveInstantVideoNode": (1, 0),
    "ChatMessageMapBubbleContentNode": (1, 0),
    "ChatMessageMediaBubbleContentNode": (1, 0),
    "ChatMessagePollBubbleContentNode": (1, 0),
    "ChatMessageReactionsFooterContentNode": (0, 1),
    "ChatMessageRestrictedBubbleContentNode": (1, 0),
    "ChatMessageRichDataBubbleContentNode": (1, 1),
    "ChatMessageStickerItemNode": (1, 1),
    "ChatMessageTextBubbleContentNode": (1, 0),
    "ChatMessageTodoBubbleContentNode": (1, 0),
    "ChatMessageWidgetBubbleContentNode": (1, 0),
}


def chat_tweaks(t: Tree):
    # Local drafts: the draft stays in this phone's database and is never sent to Telegram's
    # servers (messages.saveDraft). Drafts made on other devices still arrive.
    t.edit("local-drafts", "submodules/TelegramCore/Sources/State/ManagedSynchronizeChatInputStateOperations.swift",
           "        return uploadedRichMessage(network: network, postbox: postbox, auxiliaryMethods: auxiliaryMethods, messageMediaPreuploadManager: messageMediaPreuploadManager, forceReupload: false, peerId: peerId, richText: richText)\n",
           "        if IlvPrivacy.isEnabled(.localDrafts) {\n"
           "            // ilvtg: the draft stays on this phone.\n"
           "            return .complete()\n"
           "        }\n"
           "        return uploadedRichMessage(network: network, postbox: postbox, auxiliaryMethods: auxiliaryMethods, messageMediaPreuploadManager: messageMediaPreuploadManager, forceReupload: false, peerId: peerId, richText: richText)\n")
    for module, (with_peers, plain) in REACTION_DISPLAY_FILES.items():
        path = f"submodules/TelegramUI/Components/Chat/{module}/Sources/{module}.swift"
        if with_peers:
            t.edit(f"hide-reactions-{module}", path, "mergedMessageReactionsAndPeers(", "ilvDisplayedReactionsAndPeers(", count=with_peers)
        if plain:
            t.edit(f"hide-reactions-plain-{module}", path, "mergedMessageReactions(", "ilvDisplayedReactions(", count=plain)
    # Video messages can start with the rear camera.
    t.edit("video-message-rear-camera", "submodules/TelegramUI/Components/VideoMessageCameraScreen/Sources/VideoMessageCameraScreen.swift",
           "            let isFrontPosition = \"\".isEmpty\n",
           "            let isFrontPosition = !IlvPrivacy.isEnabled(.rearCameraVideoMessages)\n")

    # Attach-menu camera on tap: the camera cell does not start the camera when the menu opens.
    # The chat camera (Telegram 13.5) is created only when the cell is tapped; the legacy cell
    # (used when Telegram's kill switch is set) starts its preview only after the first tap.
    f = "submodules/MediaPickerUI/Sources/MediaPickerScreen.swift"
    t.edit("attach-camera-state", f,
           "        fileprivate var modernCamera: CameraProtocol?\n",
           "        fileprivate var modernCamera: CameraProtocol?\n"
           "        fileprivate var ilvDeferredChatCamera: (() -> CameraProtocol)?\n"
           "        fileprivate var ilvLegacyCameraOpened = false\n")
    t.edit("attach-camera-legacy-preview", f,
           "                let enableAnimations = self.controller?.context.sharedContext.energyUsageSettings.fullTranslucency ?? true\n",
           "                let enableAnimations = (self.controller?.context.sharedContext.energyUsageSettings.fullTranslucency ?? true) && !IlvPrivacy.isEnabled(.attachCameraOnTap)\n")
    t.edit("attach-camera-legacy-opened", f,
           "                        strongSelf.dismissInput()\n"
           "                        strongSelf.controller?.openCamera?(strongSelf.cameraView)\n",
           "                        strongSelf.dismissInput()\n"
           "                        strongSelf.ilvLegacyCameraOpened = true\n"
           "                        strongSelf.controller?.openCamera?(strongSelf.cameraView)\n")
    t.edit("attach-camera-legacy-resume", f,
           "            if let cameraView = self.cameraView {\n"
           "                if isCameraActive {\n"
           "                    cameraView.resumePreview()\n",
           "            if let cameraView = self.cameraView {\n"
           "                if isCameraActive && (self.ilvLegacyCameraOpened || !IlvPrivacy.isEnabled(.attachCameraOnTap)) {\n"
           "                    cameraView.resumePreview()\n")
    t.edit("attach-camera-live-preview", f,
           "                let enableAnimations = controller.context.sharedContext.energyUsageSettings.fullTranslucency\n"
           "                self.modernCameraHasLivePreview = enableAnimations\n",
           "                let ilvCameraOnTap = IlvPrivacy.isEnabled(.attachCameraOnTap)\n"
           "                let enableAnimations = controller.context.sharedContext.energyUsageSettings.fullTranslucency && !ilvCameraOnTap\n"
           "                self.modernCameraHasLivePreview = enableAnimations\n")
    t.edit("attach-camera-deferred", f,
           "                let camera = cameraImpl.makeCamera(\n"
           "                    configuration: Camera.Configuration(\n"
           "                        preset: .hd1920x1080,\n"
           "                        position: .back,\n"
           "                        isDualEnabled: false,\n"
           "                        audio: false,\n"
           "                        photo: true,\n"
           "                        metadata: true,\n"
           "                        captureMode: .photo\n"
           "                    ),\n"
           "                    previewView: cameraPreviewView,\n"
           "                    secondaryPreviewView: nil\n"
           "                )\n"
           "                self.modernCamera = camera\n"
           "            case .editorCamera:\n",
           "                let makeChatCamera: () -> CameraProtocol = {\n"
           "                    return cameraImpl.makeCamera(\n"
           "                        configuration: Camera.Configuration(\n"
           "                            preset: .hd1920x1080,\n"
           "                            position: .back,\n"
           "                            isDualEnabled: false,\n"
           "                            audio: false,\n"
           "                            photo: true,\n"
           "                            metadata: true,\n"
           "                            captureMode: .photo\n"
           "                        ),\n"
           "                        previewView: cameraPreviewView,\n"
           "                        secondaryPreviewView: nil\n"
           "                    )\n"
           "                }\n"
           "                if ilvCameraOnTap {\n"
           "                    // ilvtg: the camera starts itself when created, so it is created on the first tap.\n"
           "                    self.ilvDeferredChatCamera = makeChatCamera\n"
           "                } else {\n"
           "                    self.modernCamera = makeChatCamera()\n"
           "                }\n"
           "            case .editorCamera:\n")
    t.edit("attach-camera-create-on-tap", f,
           "        @objc private func cameraTapped() {\n"
           "            guard let camera = self.modernCamera, let previewView = self.modernCameraView else {\n",
           "        @objc private func cameraTapped() {\n"
           "            if self.modernCamera == nil, !self.openingMedia, let makeCamera = self.ilvDeferredChatCamera {\n"
           "                self.ilvDeferredChatCamera = nil\n"
           "                self.modernCamera = makeCamera()\n"
           "            }\n"
           "            guard let camera = self.modernCamera, let previewView = self.modernCameraView else {\n")

    # Chat effects: a particle layer (snow, rain, petals...) between the chat wallpaper and the
    # messages, shown only on the regular chat screen, or over the whole app.
    t.copy("chat-effects-node", ROOT / "src/TelegramUI/IlvChatEffects.swift",
           "submodules/TelegramUI/Sources/Ilv/IlvChatEffects.swift")
    f = "submodules/TelegramUI/Sources/ChatControllerNode.swift"
    t.edit("chat-effects-property", f,
           "    let historyNodeContainer: HistoryNodeContainer\n",
           "    let historyNodeContainer: HistoryNodeContainer\n"
           "    let ilvEffectNode = IlvChatEffectNode()\n")
    t.edit("chat-effects-insert", f,
           "        if self.ownsBackgroundNode {\n"
           "            self.contentContainerNode.contentNode.addSubnode(self.backgroundNode)\n"
           "        }\n"
           "        self.contentContainerNode.contentNode.addSubnode(self.historyNodeContainer)\n",
           "        if self.ownsBackgroundNode {\n"
           "            self.contentContainerNode.contentNode.addSubnode(self.backgroundNode)\n"
           "            self.contentContainerNode.contentNode.addSubnode(self.ilvEffectNode)\n"
           "        }\n"
           "        self.contentContainerNode.contentNode.addSubnode(self.historyNodeContainer)\n")
    # Leaving the overlay presentation puts the wallpaper and the history back; keep the effect
    # between them.
    t.edit("chat-effects-reinsert", f,
           "                    self.contentContainerNode.contentNode.insertSubnode(self.historyNodeContainer, aboveSubnode: self.backgroundNode)\n",
           "                    self.contentContainerNode.contentNode.insertSubnode(self.historyNodeContainer, aboveSubnode: self.backgroundNode)\n"
           "                    self.contentContainerNode.contentNode.insertSubnode(self.ilvEffectNode, aboveSubnode: self.backgroundNode)\n")
    t.edit("chat-effects-layout", f,
           "        if self.ownsBackgroundNode {\n"
           "            transition.updateFrame(node: self.backgroundNode, frame: wallpaperBounds)\n",
           "        if self.ownsBackgroundNode {\n"
           "            transition.updateFrame(node: self.backgroundNode, frame: wallpaperBounds)\n"
           "            var ilvEffectVisible = false\n"
           "            if case .standard(.default) = self.chatPresentationInterfaceState.mode, self.containerNode == nil {\n"
           "                ilvEffectVisible = true\n"
           "            }\n"
           "            transition.updateFrame(node: self.ilvEffectNode, frame: wallpaperBounds)\n"
           "            self.ilvEffectNode.update(size: wallpaperBounds.size, isVisible: ilvEffectVisible)\n")
    # "Over the whole app": the same effect in a view on top of the window's content. Window1
    # hit-tests only its controllers, so the view never takes a touch.
    t.edit("app-effects-attach", "submodules/TelegramUI/Sources/AppDelegate.swift",
           "                    self.mainWindow.viewController = context.rootController\n",
           "                    self.mainWindow.viewController = context.rootController\n"
           "                    ilvAttachAppEffects(to: self.mainWindow.hostView.containerView)\n")

    # No link previews: a link being typed is not sent to Telegram (messages.getWebPagePreview),
    # and text messages go out with no_webpage, so the server builds no preview either.
    t.edit("no-link-previews-typing", "submodules/TelegramUI/Sources/ChatInterfaceStateContextQueries.swift",
           "func urlPreviewStateForInputText(_ inputText: NSAttributedString?, context: AccountContext, currentQuery: UrlPreviewState?, forPeerId: EnginePeer.Id?) -> (UrlPreviewState?, Signal<(TelegramMediaWebpage?) -> (TelegramMediaWebpage, String)?, NoError>)? {\n",
           "func urlPreviewStateForInputText(_ inputText: NSAttributedString?, context: AccountContext, currentQuery: UrlPreviewState?, forPeerId: EnginePeer.Id?) -> (UrlPreviewState?, Signal<(TelegramMediaWebpage?) -> (TelegramMediaWebpage, String)?, NoError>)? {\n"
           "    if IlvPrivacy.isEnabled(.noLinkPreviews) {\n"
           "        // ilvtg: the link is not sent to Telegram for a preview.\n"
           "        if currentQuery != nil {\n"
           "            return (nil, .single({ _ in return nil }))\n"
           "        } else {\n"
           "            return nil\n"
           "        }\n"
           "    }\n")
    t.edit("no-link-previews-send", CORE + "State/PendingMessageManager.swift",
           "                    case .text:\n"
           "                        if bubbleUpEmojiOrStickersets {\n",
           "                    case .text:\n"
           "                        if IlvPrivacy.isEnabled(.noLinkPreviews) {\n"
           "                            // ilvtg: no_webpage, Telegram builds no link preview.\n"
           "                            flags |= Int32(1 << 1)\n"
           "                        }\n"
           "                        if bubbleUpEmojiOrStickersets {\n")
    t.edit("no-link-previews-edit", CORE + "PendingMessages/RequestEditMessage.swift",
           "                if disableUrlPreview {\n"
           "                    flags |= Int32(1 << 1)\n",
           "                if disableUrlPreview || (IlvPrivacy.isEnabled(.noLinkPreviews) && webpagePreviewAttribute == nil) {\n"
           "                    flags |= Int32(1 << 1)\n")


def message_keeping(t: Tree):
    # Deleted by the other side: keep the message, remember it as deleted.
    f = CORE + "State/Sync/StateReplay+Messages.swift"
    t.edit("keep-deleted-global", f,
           "    func applyDeleteMessagesWithGlobalIds(_ ids: [Int32]) {\n",
           "    func applyDeleteMessagesWithGlobalIds(_ ids: [Int32]) {\n"
           "        if IlvPrivacy.isEnabled(.keepDeletedMessages) {\n"
           "            ilvKeepDeletedMessages(transaction: transaction, globalIds: ids)\n"
           "            return\n"
           "        }\n")
    t.edit("keep-deleted", f,
           "    func applyDeleteMessages(_ ids: [MessageId]) {\n",
           "    func applyDeleteMessages(_ ids: [MessageId]) {\n"
           "        if IlvPrivacy.isEnabled(.keepDeletedMessages) {\n"
           "            ilvKeepDeletedMessages(transaction: transaction, ids: ids)\n"
           "            return\n"
           "        }\n")

    # Self-destruct timers: drop the timer instead of deleting the message / expiring media.
    t.edit("keep-self-destructing", CORE + "State/ManagedAutoremoveMessageOperations.swift",
           "                    if let message = transaction.getMessage(entry.messageId) {\n"
           "                        if message.id.peerId.namespace == Namespaces.Peer.SecretChat || isRemove {\n",
           "                    if transaction.getMessage(entry.messageId) != nil, IlvPrivacy.isEnabled(.keepSelfDestructing) {\n"
           "                        transaction.clearTimestampBasedAttribute(id: entry.messageId, tag: tag)\n"
           "                    } else if let message = transaction.getMessage(entry.messageId) {\n"
           "                        if message.id.peerId.namespace == Namespaces.Peer.SecretChat || isRemove {\n")

    # View-once: opening the media does not consume it, so no timer starts and the sender is
    # not told it was opened.
    t.edit("replay-view-once", CORE + "TelegramEngine/Messages/MarkMessageContentAsConsumedInteractively.swift",
           "        if let message = transaction.getMessage(messageId), message.flags.contains(.Incoming) {\n"
           "            var updateMessage = false\n",
           "        if let message = transaction.getMessage(messageId), message.flags.contains(.Incoming) {\n"
           "            if ilvSkipsConsumption(message) {\n"
           "                return\n"
           "            }\n"
           "            var updateMessage = false\n")

    # "deleted 12:34" next to kept messages.
    # Kept deleted messages are drawn translucent (Settings → ilvtg → Spy).
    t.edit("deleted-alpha", "submodules/TelegramUI/Components/Chat/ChatMessageItemView/Sources/ChatMessageItemView.swift",
           "    open func setupItem(_ item: ChatMessageItem, synchronousLoad: Bool) {\n"
           "        self.item = item\n",
           "    open func setupItem(_ item: ChatMessageItem, synchronousLoad: Bool) {\n"
           "        self.item = item\n"
           "        self.alpha = IlvDeletedMessages.contains(item.message.id) ? CGFloat(IlvAppearance.deletedMessageAlpha) : 1.0\n")

    # A reply to a kept deleted message goes out as a quote of it: the server no longer knows it.
    t.edit("deleted-reply-quote", CORE + "PendingMessages/EnqueueMessage.swift",
           "func enqueueMessages(transaction: Transaction, account: Account, peerId: PeerId, messages: [(Bool, EnqueueMessage)], disableAutoremove: Bool = false, transformGroupingKeysWithPeerId: Bool = false) -> [MessageId?] {\n",
           "func enqueueMessages(transaction: Transaction, account: Account, peerId: PeerId, messages: [(Bool, EnqueueMessage)], disableAutoremove: Bool = false, transformGroupingKeysWithPeerId: Bool = false) -> [MessageId?] {\n"
           "    let messages = ilvQuoteDeletedReplies(transaction: transaction, messages: messages)\n")

    t.edit("deleted-label", "submodules/TelegramUI/Components/Chat/ChatMessageDateAndStatusNode/Sources/StringForMessageTimestampStatus.swift",
           "public func stringForMessageTimestampStatus(\n",
           "public func stringForMessageTimestampStatus(\n"
           "    context: AccountContext,\n"
           "    message: EngineMessage,\n"
           "    dateTimeFormat: PresentationDateTimeFormat,\n"
           "    nameDisplayOrder: PresentationPersonNameOrder,\n"
           "    strings: PresentationStrings,\n"
           "    format: MessageTimestampStatusFormat = .regular,\n"
           "    associatedData: ChatMessageItemAssociatedData,\n"
           "    ignoreAuthor: Bool = false\n"
           ") -> String {\n"
           "    let result = ilvOriginalStringForMessageTimestampStatus(context: context, message: message, dateTimeFormat: dateTimeFormat, nameDisplayOrder: nameDisplayOrder, strings: strings, format: format, associatedData: associatedData, ignoreAuthor: ignoreAuthor)\n"
           "    if IlvDeletedMessages.contains(message.id) {\n"
           "        return ((Locale.preferredLanguages.first ?? \"\").hasPrefix(\"ru\") ? \"удалено \" : \"deleted \") + result\n"
           "    }\n"
           "    return result\n"
           "}\n"
           "\n"
           "private func ilvOriginalStringForMessageTimestampStatus(\n")


def media_privacy(t: Tree):
    # Voice messages: pitch-shift every 20 ms packet before it reaches the Opus encoder.
    f = "submodules/TelegramUI/Sources/ManagedAudioRecorder.swift"
    t.edit("voice-changer-state", f,
           "    private var micLevelPeak: Int16 = 0\n",
           "    private var micLevelPeak: Int16 = 0\n"
           "    private let ilvVoiceChanger = IlvVoiceChanger.makeIfEnabled(sampleRate: 48000.0)\n")
    t.edit("voice-changer", f,
           "                self.processWaveformPreview(samples: currentEncoderPacket.assumingMemoryBound(to: Int16.self), count: currentEncoderPacketSize / 2)\n",
           "                self.ilvVoiceChanger?.process(currentEncoderPacket.assumingMemoryBound(to: Int16.self), count: currentEncoderPacketSize / 2)\n"
           "                self.processWaveformPreview(samples: currentEncoderPacket.assumingMemoryBound(to: Int16.self), count: currentEncoderPacketSize / 2)\n")

    # Video messages: blur faces / change voice in each finished segment before it is shown or
    # sent. Live upload would stream the unprocessed recording, so it is off while processing. A
    # segment that cannot be processed is dropped, and an alert says why.
    d = "submodules/TelegramUI/Components/VideoMessageCameraScreen/Sources/"
    t.copy("video-message-processor", ROOT / "src/VideoMessageCameraScreen/IlvVideoMessageProcessor.swift",
           d + "IlvVideoMessageProcessor.swift")
    f = d + "VideoMessageCameraScreen.swift"
    t.edit("video-message-no-live-upload", f,
           "            guard let controller = self.controller, controller.allowLiveUpload, self.liveUploadInterface == nil else {\n",
           "            guard let controller = self.controller, controller.allowLiveUpload, !ilvVideoMessageProcessingEnabled, self.liveUploadInterface == nil else {\n")
    t.edit("video-message-process", f,
           "            self.completion.connect { [weak self] result in\n"
           "                if let self {\n"
           "                    self.addCaptureResult(result)\n"
           "                }\n"
           "            }\n",
           "            self.completion.connect { [weak self] result in\n"
           "                ilvProcessVideoMessageResult(result, completion: { [weak self] processed, failure in\n"
           "                    if let self {\n"
           "                        if let processed {\n"
           "                            self.addCaptureResult(processed)\n"
           "                        } else {\n"
           "                            ilvShowVideoMessageFailure(context: self.context, reason: failure)\n"
           "                            self.restoreRecordedSegments()\n"
           "                        }\n"
           "                    }\n"
           "                })\n"
           "            }\n")


def chat_ui(t: Tree):
    t.copy("chat-ghost-button-source", ROOT / "src/TelegramUI/IlvChatGhostButton.swift",
           "submodules/TelegramUI/Sources/Ilv/IlvChatGhostButton.swift")
    signature = ("func secondaryRightNavigationButtonForChatInterfaceState(context: AccountContext, "
                 "presentationInterfaceState: ChatPresentationInterfaceState, strings: PresentationStrings, "
                 "currentButton: ChatNavigationButton?, target: Any?, selector: Selector?, "
                 "chatInfoNavigationButton: ChatNavigationButton?, moreInfoNavigationButton: ChatNavigationButton?, "
                 "sideListKind: ChatSideListKind?) "
                 "-> ChatNavigationButton? {\n")
    t.edit("chat-ghost-button", "submodules/TelegramUI/Sources/ChatInterfaceStateNavigationButtons.swift",
           signature,
           signature +
           "    if let ilvButton = ilvGhostNavigationButton(context: context, presentationInterfaceState: presentationInterfaceState, currentButton: currentButton, target: target) {\n"
           "        return ilvButton\n"
           "    }\n")

    # Tab bar settings (order, titles); changes apply at once.
    t.copy("tabs-refresh-source", ROOT / "src/TelegramUI/IlvRootTabs.swift",
           "submodules/TelegramUI/Sources/Ilv/IlvRootTabs.swift")
    f = "submodules/TelegramUI/Sources/TelegramRootController.swift"
    t.edit("tabs-property", f,
           "    public var accountSettingsController: PeerInfoScreen?\n",
           "    public var accountSettingsController: PeerInfoScreen?\n"
           "    private var ilvTabsDisposable: Disposable?\n")
    t.edit("tabs-observe", f,
           "        controllers.append(accountSettingsController)\n",
           "        if self.ilvTabsDisposable == nil {\n"
           "            self.ilvTabsDisposable = (IlvTabs.changed\n"
           "            |> deliverOnMainQueue).start(next: { [weak self] _ in\n"
           "                self?.ilvRefreshTabs()\n"
           "            })\n"
           "        }\n"
           "        controllers.append(accountSettingsController)\n")
    t.edit("tabs-titles", "submodules/TelegramUI/Components/TabBarComponent/Sources/TabBarComponent.swift",
           "                        showsTitle: !component.isCompact,\n",
           "                        showsTitle: !component.isCompact && !UserDefaults.standard.bool(forKey: \"ilvtg.tabs.hideTitles\"),\n",
           count=2)


def privacy_defaults(t: Tree):
    # Contacts are not uploaded unless the user turns sync on (Privacy → Data Settings).
    t.edit("contacts-default", "submodules/TelegramCore/Sources/SyncCore/SyncCore_ContactsSettings.swift",
           "        return ContactsSettings(synchronizeContacts: true)\n",
           "        return ContactsSettings(synchronizeContacts: false)\n")
    t.edit("contacts-after-login", "submodules/TelegramCore/Sources/State/InitializeAccountAfterLogin.swift",
           "        return PreferencesEntry(ContactsSettings(synchronizeContacts: syncContacts))\n",
           "        return PreferencesEntry(ContactsSettings(synchronizeContacts: false))\n")
    t.edit("contacts-legacy-default", "submodules/TelegramUIPreferences/Sources/ContactSynchronizationSettings.swift",
           "ContactSynchronizationSettings(_legacySynchronizeDeviceContacts: true,",
           "ContactSynchronizationSettings(_legacySynchronizeDeviceContacts: false,")

    # CallKit writes every call into the iOS Recents list, which iCloud syncs across devices.
    t.edit("callkit-default", "submodules/TelegramUIPreferences/Sources/VoiceCallSettings.swift",
           "        return VoiceCallSettings(dataSaving: .default, enableSystemIntegration: true)\n",
           "        return VoiceCallSettings(dataSaving: .default, enableSystemIntegration: false)\n")

    # Siri / Spotlight / share-sheet suggestions: chats and contacts are not donated to iOS.
    t.edit("intents-default", "submodules/TelegramUIPreferences/Sources/IntentsSettings.swift",
           "IntentsSettings(initiallyReset: false, account: nil, contacts: true, privateChats: false, savedMessages: true, groups: false, onlyShared: false)",
           "IntentsSettings(initiallyReset: false, account: nil, contacts: false, privateChats: false, savedMessages: false, groups: false, onlyShared: true)")
    t.edit("notification-donation", "Telegram/NotificationService/Sources/NotificationService.swift",
           "                interaction.donate(completion: nil)\n",
           "                // ilvtg: incoming messages are not donated to Siri.\n")

    # Mobile data: smaller automatic downloads on cellular (Wi-Fi keeps upstream behaviour).
    t.edit("cellular-autodownload", "submodules/TelegramUIPreferences/Sources/MediaAutoDownloadSettings.swift",
           "cellular: MediaAutoDownloadConnection(enabled: true, preset: .medium, custom: nil)",
           "cellular: MediaAutoDownloadConnection(enabled: true, preset: .low, custom: nil)")


def settings_screen(t: Tree):
    # The ilvtg settings screen: a tab of its own (chat_ui) and a row in Privacy and Security.
    t.copy("privacy-screen", ROOT / "src/SettingsUI/IlvPrivacyController.swift",
           "submodules/SettingsUI/Sources/Ilv/IlvPrivacyController.swift")
    t.copy("settings-hero", ROOT / "src/SettingsUI/IlvSettingsHeroItem.swift",
           "submodules/SettingsUI/Sources/Ilv/IlvSettingsHeroItem.swift")
    t.copy("deleted-journal", ROOT / "src/SettingsUI/IlvJournalController.swift",
           "submodules/SettingsUI/Sources/Ilv/IlvJournalController.swift")
    t.copy("extras-screens", ROOT / "src/SettingsUI/IlvExtrasControllers.swift",
           "submodules/SettingsUI/Sources/Ilv/IlvExtrasControllers.swift")
    t.copy("settings-controls", ROOT / "src/SettingsUI/IlvControls.swift",
           "submodules/SettingsUI/Sources/Ilv/IlvControls.swift")

    # The chat preview at the top of each ilvtg settings category can show an edited message and
    # a kept deleted one ("изменено", "удалено").
    f = "submodules/SettingsUI/Sources/Themes/ThemeSettingsChatPreviewItem.swift"
    t.edit("preview-flags", f,
           "    let nameColor: PeerColor\n"
           "    let backgroundEmojiId: Int64?\n"
           "}\n",
           "    let nameColor: PeerColor\n"
           "    let backgroundEmojiId: Int64?\n"
           "    var ilvEdited: Bool = false\n"
           "    var ilvDeleted: Bool = false\n"
           "}\n")
    t.edit("preview-deleted", f,
           "id: EngineMessage.Id(peerId: messageItem.outgoing ? otherPeerId : peerId, namespace: 0, id: 1)",
           "id: EngineMessage.Id(peerId: messageItem.ilvDeleted ? IlvDeletedMessages.previewPeerId : (messageItem.outgoing ? otherPeerId : peerId), namespace: 0, id: 1)")
    t.edit("preview-edited", f,
           "text: messageItem.text, attributes: messageItem.reply != nil ? [ReplyMessageAttribute(messageId: replyMessageId, threadMessageId: nil, quote: nil, isQuote: false, innerSubject: nil)] : [], ",
           "text: messageItem.text, attributes: ilvPreviewAttributes(messageItem.reply != nil ? [ReplyMessageAttribute(messageId: replyMessageId, threadMessageId: nil, quote: nil, isQuote: false, innerSubject: nil)] : [], edited: messageItem.ilvEdited), ")

    f = "submodules/SettingsUI/Sources/Privacy and Security/PrivacyAndSecurityController.swift"
    t.edit("pas-argument", f,
           "    let openGiftsPrivacy: () -> Void\n",
           "    let openGiftsPrivacy: () -> Void\n"
           "    var openIlvPrivacy: () -> Void = {}\n")
    t.edit("pas-section", f,
           "private enum PrivacyAndSecuritySection: Int32 {\n    case general\n",
           "private enum PrivacyAndSecuritySection: Int32 {\n    case ilvtg\n    case general\n")
    t.edit("pas-case", f,
           "    case openLinksIn(PresentationTheme, String, String)\n",
           "    case openLinksIn(PresentationTheme, String, String)\n"
           "    case ilvPrivacy(PresentationTheme, String)\n")
    t.edit("pas-section-map", f,
           "        case .openLinksIn:\n            return PrivacyAndSecuritySection.linkHandling.rawValue\n",
           "        case .openLinksIn:\n            return PrivacyAndSecuritySection.linkHandling.rawValue\n"
           "        case .ilvPrivacy:\n            return PrivacyAndSecuritySection.ilvtg.rawValue\n")
    t.edit("pas-stable-id", f,
           "            case .blockedPeers:\n                return 1\n",
           "            case .ilvPrivacy:\n                return 0\n"
           "            case .blockedPeers:\n                return 1\n")
    t.edit("pas-equality", f,
           "            case let .openLinksIn(lhsTheme, lhsText, lhsValue):\n",
           "            case let .ilvPrivacy(lhsTheme, lhsText):\n"
           "                if case let .ilvPrivacy(rhsTheme, rhsText) = rhs, lhsTheme === rhsTheme, lhsText == rhsText {\n"
           "                    return true\n"
           "                } else {\n"
           "                    return false\n"
           "                }\n"
           "            case let .openLinksIn(lhsTheme, lhsText, lhsValue):\n")
    t.edit("pas-item", f,
           "            case let .openLinksIn(_, text, value):\n",
           "            case let .ilvPrivacy(_, text):\n"
           "                return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: text, label: \"\", sectionId: self.section, style: .blocks, action: {\n"
           "                    arguments.openIlvPrivacy()\n"
           "                })\n"
           "            case let .openLinksIn(_, text, value):\n")
    t.edit("pas-entry", f,
           "    entries.append(.blockedPeers(",
           "    entries.append(.ilvPrivacy(presentationData.theme, (Locale.preferredLanguages.first ?? \"\").hasPrefix(\"ru\") ? \"Приватность ilvtg\" : \"ilvtg Privacy\"))\n"
           "    entries.append(.blockedPeers(")
    t.edit("pas-open", f,
           "    pushControllerImpl = { [weak controller] c, animated in\n",
           "    arguments.openIlvPrivacy = {\n"
           "        pushControllerImpl?(ilvPrivacyController(context: context), true)\n"
           "    }\n"
           "    pushControllerImpl = { [weak controller] c, animated in\n")


def settings_row(t: Tree):
    # "ilvtg" row in the main Settings list (first row of the notifications/privacy group).
    d = "submodules/TelegramUI/Components/PeerInfo/PeerInfoScreen/Sources/"
    t.edit("settings-row", d + "PeerInfoSettingsItems.swift",
           "    items[.advanced]!.append(PeerInfoScreenDisclosureItem(id: 0, label: notificationsWarning",
           "    items[.advanced]!.append(PeerInfoScreenDisclosureItem(id: 100, text: \"ilvtg\", icon: ilvSettingsRowIcon, action: {\n"
           "        interaction.openSettings(.ilvtg)\n"
           "    }))\n"
           "    items[.advanced]!.append(PeerInfoScreenDisclosureItem(id: 0, label: notificationsWarning")
    t.edit("settings-row-section", d + "PeerInfoScreen.swift",
           "    case ton\n    case wallet\n}\n",
           "    case ton\n    case wallet\n    case ilvtg\n}\n")
    t.edit("settings-row-open", d + "PeerInfoScreenSettingsActions.swift",
           "        case .wallet:\n            guard WalletConfiguration",
           "        case .ilvtg:\n"
           "            push(ilvPrivacyController(context: self.context))\n"
           "        case .wallet:\n            guard WalletConfiguration")


def profile(t: Tree):
    d = "submodules/TelegramUI/Components/PeerInfo/PeerInfoScreen/Sources/"
    t.copy("profile-source", ROOT / "src/PeerInfoScreen/IlvProfile.swift", d + "IlvProfile.swift")
    f = d + "PeerInfoProfileItems.swift"

    # ID row at the end of the main section.
    t.edit("profile-id", f,
           "    var result: [(AnyHashable, [PeerInfoScreenItem])] = []\n"
           "    for section in InfoSection.allCases {\n",
           "    if let ilvIdItem = ilvPeerIdItem(data: data, presentationData: presentationData, interaction: interaction) {\n"
           "        items[.peerInfo]!.append(ilvIdItem)\n"
           "    }\n"
           "    if let ilvRegItem = ilvRegistrationItem(data: data, presentationData: presentationData) {\n"
           "        items[.peerInfo]!.append(ilvRegItem)\n"
           "    }\n"
           "    if let ilvHistoryItem = ilvProfileHistoryItem(data: data) {\n"
           "        items[.peerInfo]!.append(ilvHistoryItem)\n"
           "    }\n"
           "    var result: [(AnyHashable, [PeerInfoScreenItem])] = []\n"
           "    for section in InfoSection.allCases {\n")

    # Streamer mode: phone numbers and usernames are dots until tapped.
    t.edit("streamer-phone", f,
           "PeerInfoScreenLabeledValueItem(id: ItemPhoneNumber, label: label, text: formattedPhone, textColor: .accent, action: { node, progress in\n"
           "                interaction.openPhone(phone, node, nil, progress)\n",
           "PeerInfoScreenLabeledValueItem(id: ItemPhoneNumber, label: label, text: IlvStreamer.text(formattedPhone), textColor: .accent, action: { node, progress in\n"
           "                if IlvStreamer.reveal(formattedPhone, interaction: interaction) {\n"
           "                    return\n"
           "                }\n"
           "                interaction.openPhone(phone, node, nil, progress)\n")
    t.edit("streamer-username", f,
           "                    label: presentationData.strings.Profile_Username,\n"
           "                    text: \"@\\(mainUsername)\",\n"
           "                    additionalText: additionalUsernames,\n"
           "                    textColor: .accent,\n"
           "                    icon: .qrCode,\n"
           "                    action: { _, progress in\n"
           "                        interaction.openUsername(mainUsername, true, progress)\n",
           "                    label: presentationData.strings.Profile_Username,\n"
           "                    text: IlvStreamer.text(\"@\\(mainUsername)\"),\n"
           "                    additionalText: IlvStreamer.optionalText(additionalUsernames),\n"
           "                    textColor: .accent,\n"
           "                    icon: .qrCode,\n"
           "                    action: { _, progress in\n"
           "                        if IlvStreamer.reveal(\"@\\(mainUsername)\", interaction: interaction) {\n"
           "                            return\n"
           "                        }\n"
           "                        interaction.openUsername(mainUsername, true, progress)\n")
    t.edit("streamer-header", d + "PeerInfoHeaderNode.swift",
           "                    subtitle = \"\\(subtitle) • @\\(mainUsername)\"\n"
           "                }\n"
           "                subtitleStringText = subtitle\n",
           "                    subtitle = \"\\(subtitle) • @\\(mainUsername)\"\n"
           "                }\n"
           "                subtitleStringText = IlvStreamer.text(subtitle)\n")


def location_emulation(t: Tree):
    # Every location the app takes from the device (live location, "current location").
    f = "submodules/DeviceLocationManager/Sources/DeviceLocationManager.swift"
    t.edit("location-push", f,
           "        if let currentLocation = self.currentLocation {\n"
           "            updated(currentLocation, self.currentHeading?.magneticHeading)\n",
           "        if let currentLocation = ilvEmulatedLocation(self.currentLocation) {\n"
           "            updated(currentLocation, self.currentHeading?.magneticHeading)\n")
    t.edit("location-updates", f,
           "        if let location = locations.first {\n",
           "        if let location = ilvEmulatedLocation(locations.first) {\n")
    t.append("location-helper", f,
             "\n"
             "/// ilvtg: location emulation. TelegramCore's IlvLocationEmulation keeps the point in IlvStore's\n"
             "/// file (Application Support/ilvtg/store.plist); it is read again only when the file changes.\n"
             "private var ilvEmulationCache: (Date, CLLocationCoordinate2D?)?\n"
             "\n"
             "private func ilvEmulatedCoordinate() -> CLLocationCoordinate2D? {\n"
             "    guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {\n"
             "        return nil\n"
             "    }\n"
             "    let url = base.appendingPathComponent(\"ilvtg/store.plist\")\n"
             "    guard let modified = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date else {\n"
             "        return nil\n"
             "    }\n"
             "    if let cache = ilvEmulationCache, cache.0 == modified {\n"
             "        return cache.1\n"
             "    }\n"
             "    var coordinate: CLLocationCoordinate2D?\n"
             "    if let data = try? Data(contentsOf: url), let values = (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) as? [String: Any], (values[\"ilvtg.location.enabled\"] as? NSNumber)?.boolValue == true, let latitude = values[\"ilvtg.location.lat\"] as? NSNumber, let longitude = values[\"ilvtg.location.lon\"] as? NSNumber {\n"
             "        coordinate = CLLocationCoordinate2D(latitude: latitude.doubleValue, longitude: longitude.doubleValue)\n"
             "    }\n"
             "    ilvEmulationCache = (modified, coordinate)\n"
             "    return coordinate\n"
             "}\n"
             "\n"
             "func ilvEmulatedLocation(_ location: CLLocation?) -> CLLocation? {\n"
             "    guard let coordinate = ilvEmulatedCoordinate() else {\n"
             "        return location\n"
             "    }\n"
             "    return CLLocation(coordinate: coordinate, altitude: location?.altitude ?? 0.0, horizontalAccuracy: 10.0, verticalAccuracy: -1.0, timestamp: Date())\n"
             "}\n")

    # The location picker: an "Emulate location here" row under "Send my current location".
    d = "submodules/LocationUI/Sources/"
    t.copy("location-picker-source", ROOT / "src/LocationUI/IlvLocation.swift", d + "IlvLocation.swift")
    t.edit("location-interaction", d + "LocationPickerController.swift",
           "    let showPlacesInThisArea: () -> Void\n",
           "    let showPlacesInThisArea: () -> Void\n"
           "    var ilvToggleEmulation: () -> Void = {}\n")
    f = d + "LocationPickerControllerNode.swift"
    t.edit("location-entry-id", f,
           "    case liveLocation\n    case header\n",
           "    case liveLocation\n    case ilvEmulation\n    case header\n")
    t.edit("location-entry", f,
           "    case liveLocation(PresentationTheme, String, String, CLLocationCoordinate2D?)\n",
           "    case liveLocation(PresentationTheme, String, String, CLLocationCoordinate2D?)\n"
           "    case ilvEmulation(PresentationTheme, String, String)\n")
    t.edit("location-entry-stable-id", f,
           "        case .liveLocation:\n            return .liveLocation\n",
           "        case .liveLocation:\n            return .liveLocation\n"
           "        case .ilvEmulation:\n            return .ilvEmulation\n")
    t.edit("location-entry-equal", f,
           "            case let .header(lhsTheme, lhsTitle):\n",
           "            case let .ilvEmulation(lhsTheme, lhsTitle, lhsSubtitle):\n"
           "                if case let .ilvEmulation(rhsTheme, rhsTitle, rhsSubtitle) = rhs, lhsTheme === rhsTheme, lhsTitle == rhsTitle, lhsSubtitle == rhsSubtitle {\n"
           "                    return true\n"
           "                } else {\n"
           "                    return false\n"
           "                }\n"
           "            case let .header(lhsTheme, lhsTitle):\n")
    t.replace_region("location-entry-order", f,
                     "    static func <(lhs: LocationPickerEntry, rhs: LocationPickerEntry) -> Bool {\n",
                     "    func item(engine: TelegramEngine, presentationData: PresentationData, interaction: LocationPickerInteraction?) -> ListViewItem {\n",
                     "    static func <(lhs: LocationPickerEntry, rhs: LocationPickerEntry) -> Bool {\n"
                     "        let lhsRank = lhs.ilvRank\n"
                     "        let rhsRank = rhs.ilvRank\n"
                     "        if lhsRank != rhsRank {\n"
                     "            return lhsRank < rhsRank\n"
                     "        }\n"
                     "        if case let .venue(_, _, _, _, lhsIndex) = lhs, case let .venue(_, _, _, _, rhsIndex) = rhs {\n"
                     "            return lhsIndex < rhsIndex\n"
                     "        }\n"
                     "        return false\n"
                     "    }\n"
                     "\n"
                     "    private var ilvRank: Int {\n"
                     "        switch self {\n"
                     "        case .city:\n"
                     "            return 0\n"
                     "        case .location:\n"
                     "            return 1\n"
                     "        case .liveLocation:\n"
                     "            return 2\n"
                     "        case .ilvEmulation:\n"
                     "            return 3\n"
                     "        case .header:\n"
                     "            return 4\n"
                     "        case .venue:\n"
                     "            return 5\n"
                     "        case .attribution:\n"
                     "            return 6\n"
                     "        }\n"
                     "    }\n"
                     "    \n")
    t.edit("location-entry-item", f,
           "            case let .header(_, title):\n"
           "                return LocationSectionHeaderItem(",
           "            case let .ilvEmulation(_, title, subtitle):\n"
           "                return LocationActionListItem(presentationData: ItemListPresentationData(presentationData), engine: engine, title: title, subtitle: subtitle, icon: .location, beginTimeAndTimeout: nil, action: {\n"
           "                    interaction?.ilvToggleEmulation()\n"
           "                })\n"
           "            case let .header(_, title):\n"
           "                return LocationSectionHeaderItem(")
    t.edit("location-user-location", f,
           "        let userLocation: Signal<CLLocation?, NoError> = self.headerNode.mapNode.userLocation\n",
           "        interaction.ilvToggleEmulation = { [weak self] in\n"
           "            ilvToggleLocationEmulation(coordinate: self?.headerNode.mapNode.mapCenterCoordinate)\n"
           "        }\n"
           "        let userLocation: Signal<CLLocation?, NoError> = ilvEmulatedUserLocation(self.headerNode.mapNode.userLocation)\n")
    t.edit("location-entry-add", f,
           "                entries.append(.header(presentationData.theme, presentationData.strings.Map_ChooseAPlace.uppercased()))\n",
           "                if case .share = mode, source == .generic {\n"
           "                    entries.append(.ilvEmulation(presentationData.theme, ilvLocationEmulationTitle(), ilvLocationEmulationSubtitle()))\n"
           "                }\n"
           "                entries.append(.header(presentationData.theme, presentationData.strings.Map_ChooseAPlace.uppercased()))\n")


def appearance(t: Tree):
    # Cherry accent for the built-in themes.
    t.copy("cherry-accent-source", ROOT / "src/TelegramPresentationData/IlvAccent.swift",
           "submodules/TelegramPresentationData/Sources/IlvAccent.swift")
    t.edit("cherry-accent", "submodules/TelegramPresentationData/Sources/MakePresentationTheme.swift",
           "            theme = customizePresentationTheme(defaultTheme, editing: true, accentColor: accentColor, outgoingAccentColor: outgoingAccentColor, backgroundColors: backgroundColors, bubbleColors: bubbleColors, animateBubbleColors: animateBubbleColors, wallpaper: wallpaper, baseColor: baseColor)\n",
           "            theme = customizePresentationTheme(defaultTheme, editing: true, accentColor: ilvAccentColor(accentColor, reference: reference), outgoingAccentColor: outgoingAccentColor, backgroundColors: backgroundColors, bubbleColors: bubbleColors, animateBubbleColors: animateBubbleColors, wallpaper: wallpaper, baseColor: baseColor)\n")

    # Own colors (Settings → ilvtg → Appearance → Colors) over whatever theme is on. The presentation
    # data is rebuilt when they change, so they show at once.
    f = "submodules/TelegramPresentationData/Sources/PresentationData.swift"
    t.edit("palette-updates", f,
           "    return combineLatest(accountManager.sharedData(keys: [SharedDataKeys.localizationSettings, ApplicationSpecificSharedDataKeys.presentationThemeSettings, ApplicationSpecificSharedDataKeys.contactSynchronizationSettings]), systemUserInterfaceStyle)\n"
           "    |> mapToSignal { sharedData, systemUserInterfaceStyle -> Signal<PresentationData, NoError> in\n",
           "    return combineLatest(accountManager.sharedData(keys: [SharedDataKeys.localizationSettings, ApplicationSpecificSharedDataKeys.presentationThemeSettings, ApplicationSpecificSharedDataKeys.contactSynchronizationSettings]), systemUserInterfaceStyle, IlvPalette.updates)\n"
           "    |> mapToSignal { sharedData, systemUserInterfaceStyle, _ -> Signal<PresentationData, NoError> in\n")
    t.edit("palette-theme", f,
           "                        return PresentationData(strings: stringsValue, theme: themeValue, autoNightModeTriggered: autoNightModeTriggered, chatWallpaper: effectiveChatWallpaper,",
           "                        return PresentationData(strings: stringsValue, theme: ilvPaletteTheme(themeValue), autoNightModeTriggered: autoNightModeTriggered, chatWallpaper: ilvPaletteWallpaper(effectiveChatWallpaper),")
    t.edit("palette-theme-initial", f,
           "presentationData: PresentationData(strings: stringsValue, theme: theme, autoNightModeTriggered: autoNightModeTriggered, chatWallpaper: effectiveChatWallpaper,",
           "presentationData: PresentationData(strings: stringsValue, theme: ilvPaletteTheme(theme), autoNightModeTriggered: autoNightModeTriggered, chatWallpaper: ilvPaletteWallpaper(effectiveChatWallpaper),")
    # Colors per account: the palette follows the account on screen.
    t.edit("palette-account", "submodules/TelegramUI/Sources/AppDelegate.swift",
           "            let sharedApplicationContext = SharedApplicationContext(sharedContext: sharedContext, notificationManager: notificationManager, wakeupManager: wakeupManager)\n",
           "            let sharedApplicationContext = SharedApplicationContext(sharedContext: sharedContext, notificationManager: notificationManager, wakeupManager: wakeupManager)\n"
           "            let _ = (sharedContext.activeAccountContexts\n"
           "            |> map { primary, _, _ -> String? in\n"
           "                return primary?.account.ilvGhostScope\n"
           "            }\n"
           "            |> distinctUntilChanged).start(next: { scope in\n"
           "                IlvPalette.setActiveAccount(scope)\n"
           "            })\n")

    # Message bubble transparency.
    f = "submodules/ChatMessageBackground/Sources/ChatMessageBackground.swift"
    t.edit("bubble-alpha-outline", f,
           "        self.addSubnode(self.outlineImageNode)\n",
           "        self.addSubnode(self.outlineImageNode)\n"
           "        self.outlineImageNode.alpha = CGFloat(ilvBubbleAlpha())\n")
    t.edit("bubble-alpha-image", f,
           "        imageView.image = self.imageViewImage\n",
           "        imageView.image = self.imageViewImage\n"
           "        imageView.alpha = CGFloat(ilvBubbleAlpha())\n")
    t.edit("bubble-alpha-backdrop", f,
           "                self.insertSubnode(backgroundContent, at: 0)\n",
           "                backgroundContent.alpha = CGFloat(ilvBubbleAlpha())\n"
           "                self.insertSubnode(backgroundContent, at: 0)\n",
           count=2)
    t.append("bubble-alpha-helper", f,
             "\n"
             "/// ilvtg: opacity of message bubbles. TelegramCore's IlvAppearance writes this key.\n"
             "func ilvBubbleAlpha() -> Double {\n"
             "    let value = UserDefaults.standard.double(forKey: \"ilvtg.bubbleAlpha\")\n"
             "    return value > 0.0 ? min(1.0, value) : 1.0\n"
             "}\n")


def fake_passcode(t: Tree):
    # A wrong passcode that matches the fake one wipes the accounts and opens the (now empty) app.
    t.edit("fake-passcode", "submodules/PasscodeUI/Sources/PasscodeEntryController.swift",
           "                    case .invalidCode:\n"
           "                        self.controllerNode.animateError()\n",
           "                    case .invalidCode:\n"
           "                        if IlvDuress.matches(code) {\n"
           "                            IlvDuress.trigger(accountManager: self.accountManager)\n"
           "                            if self.authenticated == nil && self.completed == nil {\n"
           "                                self.appLockContext.unlock()\n"
           "                                return\n"
           "                            }\n"
           "                        }\n"
           "                        self.controllerNode.animateError()\n")
    # "Delete accounts permanently": account.deleteAccount right before the server logout.
    t.edit("duress-delete", "submodules/TelegramCore/Sources/Account/AccountManager.swift",
           "                account.shouldBeServiceTaskMaster.set(.single(.always))\n"
           "                return account.network.request(Api.functions.auth.logOut())\n",
           "                account.shouldBeServiceTaskMaster.set(.single(.always))\n"
           "                return (ilvDuressBeforeLogout(id: id, network: account.network)\n"
           "                |> castError(MTRpcError.self)\n"
           "                |> mapToSignal { _ -> Signal<Api.auth.LoggedOut, MTRpcError> in\n"
           "                    return account.network.request(Api.functions.auth.logOut())\n"
           "                })\n")


def ayu_features(t: Tree):
    """Ideas from AyuGram, implemented here without any third-party server."""
    core = "submodules/TelegramCore/Sources/"

    # Forwards from protected chats are sent as new messages.
    t.edit("ghost-sending", core + "PendingMessages/EnqueueMessage.swift",
           "    if !scheduledBatch, let transformOutgoingMessageMedia = account.transformOutgoingMessageMedia {\n"
           "        signal = opportunisticallyTransformOutgoingMedia(network: account.network, postbox: account.postbox, transformOutgoingMessageMedia: transformOutgoingMessageMedia, messages: messages, userInteractive: true)\n"
           "    } else {\n"
           "        signal = .single(messages.map { (false, $0) })\n"
           "    }\n"
           "    return signal\n"
           "    |> mapToSignal { messages -> Signal<[MessageId?], NoError> in\n",
           "    if !scheduledBatch, let transformOutgoingMessageMedia = account.transformOutgoingMessageMedia {\n"
           "        signal = opportunisticallyTransformOutgoingMedia(network: account.network, postbox: account.postbox, transformOutgoingMessageMedia: transformOutgoingMessageMedia, messages: messages, userInteractive: true)\n"
           "    } else {\n"
           "        signal = .single(messages.map { (false, $0) })\n"
           "    }\n"
           "    return signal\n"
           "    |> mapToSignal { messages in ilvPrepareProtectedForwards(account: account, messages: messages) }\n"
           "    |> mapToSignal { messages in ilvPrepareGhostMessages(account: account, peerId: peerId, messages: messages) }\n"
           "    |> mapToSignal { messages -> Signal<[MessageId?], NoError> in\n")

    # Ghost mode: a reaction can mark the chat read (setting "read after a reaction").
    t.edit("ghost-reaction", core + "State/MessageReactions.swift",
           "public func updateMessageReactionsInteractively(account: Account, messageIds: [MessageId], reactions: [UpdateMessageReaction], isLarge: Bool, storeAsRecentlyUsed: Bool, add: Bool = false) -> Signal<Never, NoError> {\n",
           "public func updateMessageReactionsInteractively(account: Account, messageIds: [MessageId], reactions: [UpdateMessageReaction], isLarge: Bool, storeAsRecentlyUsed: Bool, add: Bool = false) -> Signal<Never, NoError> {\n"
           "    ilvAfterReaction(account: account, messageIds: messageIds, reactions: reactions)\n")

    # Ghost mode, "read after sending": the chat is read once the server accepted the message or
    # album (never for a send that failed or is still queued).
    t.edit("ghost-read-after-send-group", core + "State/PendingMessageManager.swift",
           "                    if let strongSelf = self {\n"
           "                        return strongSelf.applySentGroupMessages(postbox: postbox, stateManager: stateManager, messages: messages.map { $0.0 }, result: result)\n",
           "                    ilvReadAfterSent(postbox: postbox, network: network, stateManager: stateManager, accountPeerId: accountPeerId, messages: messages.map { $0.0 })\n"
           "                    if let strongSelf = self {\n"
           "                        return strongSelf.applySentGroupMessages(postbox: postbox, stateManager: stateManager, messages: messages.map { $0.0 }, result: result)\n")
    t.edit("ghost-read-after-send", core + "State/PendingMessageManager.swift",
           "                        case let .result(result):\n"
           "                            return strongSelf.applySentMessage(postbox: postbox, stateManager: stateManager, message: message, content: content, result: result)\n",
           "                        case let .result(result):\n"
           "                            ilvReadAfterSent(postbox: postbox, network: network, stateManager: stateManager, accountPeerId: accountPeerId, messages: [message])\n"
           "                            return strongSelf.applySentMessage(postbox: postbox, stateManager: stateManager, message: message, content: content, result: result)\n")

    # Ghost mode: a question before a story from the stories bar is seen by its author.
    t.edit("ghost-story-warning", "submodules/ChatListUI/Sources/ChatListController.swift",
           "    public func openStories(peerId: EnginePeer.Id, completion: @escaping (StoryContainerScreen) -> Void = { _ in }) {\n",
           "    public func openStories(peerId: EnginePeer.Id, completion: @escaping (StoryContainerScreen) -> Void = { _ in }) {\n"
           "        if ilvStoryNeedsWarning(context: self.context, peerId: peerId) {\n"
           "            ilvPresentStoryWarning(context: self.context, open: { [weak self] in\n"
           "                self?.ilvOpenStoriesWithoutWarning(peerId: peerId, completion: completion)\n"
           "            })\n"
           "            return\n"
           "        }\n"
           "        self.ilvOpenStoriesWithoutWarning(peerId: peerId, completion: completion)\n"
           "    }\n"
           "\n"
           "    private func ilvOpenStoriesWithoutWarning(peerId: EnginePeer.Id, completion: @escaping (StoryContainerScreen) -> Void) {\n")
    t.append("ghost-story-warning-helpers", "submodules/ChatListUI/Sources/ChatListController.swift", STORY_WARNING_SWIFT)

    # Edit history: the stored text before a server edit replaces it.
    t.edit("edit-history", core + "State/Sync/StateReplay+Messages.swift",
           "            return .update(mergedServerMessageUpdate(previous: previousMessage, updated: message))\n"
           "        })\n"
           "        // A fetch in flight",
           "            ilvRecordEdit(previous: previousMessage, updatedText: message.text)\n"
           "            return .update(mergedServerMessageUpdate(previous: previousMessage, updated: message))\n"
           "        })\n"
           "        // A fetch in flight")

    # "Restrict saving content" ignored on this device (copy, save, screenshots, sharing).
    t.edit("copy-protection-message", core + "Utils/MessageUtils.swift",
           "    func isCopyProtected() -> Bool {\n"
           "        if self.flags.contains(.CopyProtected) {\n",
           "    func isCopyProtected() -> Bool {\n"
           "        if IlvPrivacy.isEnabled(.ignoreCopyProtection) {\n"
           "            return false\n"
           "        }\n"
           "        if self.flags.contains(.CopyProtected) {\n")
    t.edit("copy-protection-peer", core + "Utils/PeerUtils.swift",
           "    var isCopyProtectionEnabled: Bool {\n"
           "        switch self {\n",
           "    var isCopyProtectionEnabled: Bool {\n"
           "        if IlvPrivacy.isEnabled(.ignoreCopyProtection) {\n"
           "            return false\n"
           "        }\n"
           "        switch self {\n")
    t.edit("copy-protection-data", core + "TelegramEngine/Data/PeersData.swift",
           "                guard let peer = peerViewMainPeer(view) else {\n"
           "                    return false\n"
           "                }\n"
           "                if let cachedPeerData = view.cachedData as? CachedUserData {\n"
           "                    return cachedPeerData.flags.contains(.copyProtectionEnabled)\n",
           "                guard let peer = peerViewMainPeer(view) else {\n"
           "                    return false\n"
           "                }\n"
           "                if IlvPrivacy.isEnabled(.ignoreCopyProtection) {\n"
           "                    return false\n"
           "                }\n"
           "                if let cachedPeerData = view.cachedData as? CachedUserData {\n"
           "                    return cachedPeerData.flags.contains(.copyProtectionEnabled)\n")
    private_chat = "cachedUserData.flags.contains(.copyProtectionEnabled) || cachedUserData.flags.contains(.myCopyProtectionEnabled)"
    bypassed = "!IlvPrivacy.isEnabled(.ignoreCopyProtection) && (" + private_chat + ")"
    t.edit("copy-protection-chat", "submodules/TelegramUI/Sources/ChatControllerContentData.swift",
           "copyProtectionEnabled = " + private_chat + "\n",
           "copyProtectionEnabled = " + bypassed + "\n")
    t.edit("copy-protection-history", "submodules/TelegramUI/Sources/ChatHistoryListNode.swift",
           "isCopyProtectionEnabled = " + private_chat + "\n",
           "isCopyProtectionEnabled = " + bypassed + "\n")
    t.edit("copy-protection-gallery", "submodules/GalleryUI/Sources/GalleryController.swift",
           "return (message, " + private_chat + ")\n",
           "return (message, " + bypassed + ")\n")
    t.edit("copy-protection-profile", "submodules/TelegramUI/Components/PeerInfo/PeerInfoData/Sources/PeerInfoData.swift",
           "if let cachedUserData = data.cachedData as? CachedUserData, " + private_chat + " {\n",
           "if let cachedUserData = data.cachedData as? CachedUserData, " + bypassed + " {\n")

    # Screenshots are not reported: secret chats and view-once media in cloud chats.
    t.edit("screenshots-secret", core + "SecretChats/SetSecretChatMessageAutoremoveTimeoutInteractively.swift",
           "func _internal_addSecretChatMessageScreenshot(account: Account, peerId: PeerId) -> Signal<Void, NoError> {\n",
           "func _internal_addSecretChatMessageScreenshot(account: Account, peerId: PeerId) -> Signal<Void, NoError> {\n"
           "    if IlvPrivacy.isEnabled(.hideScreenshots) {\n"
           "        return .complete()\n"
           "    }\n")
    t.edit("screenshots-view-once", "submodules/GalleryUI/Sources/SecretMediaPreviewController.swift",
           "                if let strongSelf = self, strongSelf.traceVisibility() {\n"
           "                    if strongSelf.messageId.peerId.namespace == Namespaces.Peer.CloudUser {\n",
           "                if let strongSelf = self, strongSelf.traceVisibility() {\n"
           "                    if IlvPrivacy.isEnabled(.hideScreenshots) {\n"
           "                    } else if strongSelf.messageId.peerId.namespace == Namespaces.Peer.CloudUser {\n")

    # Screenshots: the capture block every protected view uses is lifted while the option is on.
    # IlvStore mirrors the option to UserDefaults for this ObjC module (default on).
    t.edit("screenshots-allowed", "submodules/UIKitRuntimeUtils/Source/UIKitRuntimeUtils/UIKitUtils.m",
           "void setLayerDisableScreenshots(CALayer * _Nonnull layer, bool disableScreenshots) {\n",
           "void setLayerDisableScreenshots(CALayer * _Nonnull layer, bool disableScreenshots) {\n"
           "    if (disableScreenshots) {\n"
           "        NSNumber *ilvAllowScreenshots = [[NSUserDefaults standardUserDefaults] objectForKey:@\"ilvtg.privacy.hideScreenshots\"];\n"
           "        if (ilvAllowScreenshots == nil || [ilvAllowScreenshots boolValue]) {\n"
           "            disableScreenshots = false;\n"
           "        }\n"
           "    }\n")

    # Context menu: edit history and "mark chat as read".
    t.copy("message-context-actions-source", ROOT / "src/TelegramUI/IlvMessageActions.swift",
           "submodules/TelegramUI/Sources/Ilv/IlvMessageActions.swift")
    t.edit("message-context-actions", "submodules/TelegramUI/Sources/ChatInterfaceStateContextMenus.swift",
           "        let isCopyProtected = chatPresentationInterfaceState.copyProtectionEnabled || message.isCopyProtected()\n",
           "        actions.append(contentsOf: ilvMessageContextActions(context: context, message: message, controllerInteraction: controllerInteraction))\n"
           "        let isCopyProtected = chatPresentationInterfaceState.copyProtectionEnabled || message.isCopyProtected()\n")


def battery(t: Tree):
    """Battery-saving defaults. They apply to settings the user has not changed; Settings →
    ilvtg → Battery can apply them to existing settings too."""
    f = "submodules/TelegramUIPreferences/Sources/MediaAutoDownloadSettings.swift"
    t.edit("battery-energy-defaults", f,
           "        return EnergyUsageSettings(\n"
           "            activationThreshold: 15,\n"
           "            autoplayVideo: true,\n"
           "            autoplayGif: true,\n"
           "            loopStickers: true,\n"
           "            loopEmoji: isCapable,\n"
           "            fullTranslucency: isCapable,\n"
           "            extendBackgroundWork: true,\n"
           "            autodownloadInBackground: true\n"
           "        )\n",
           "        // ilvtg: videos don't autoplay, stickers and emoji play once, no extended background\n"
           "        // work or background downloads, power saving from 30% battery.\n"
           "        return EnergyUsageSettings(\n"
           "            activationThreshold: 30,\n"
           "            autoplayVideo: false,\n"
           "            autoplayGif: true,\n"
           "            loopStickers: false,\n"
           "            loopEmoji: false,\n"
           "            fullTranslucency: isCapable,\n"
           "            extendBackgroundWork: false,\n"
           "            autodownloadInBackground: false\n"
           "        )\n")
    # Wi-Fi: "medium" instead of "high" (no 10 MB video preloading); nothing downloads in the
    # background. Cellular is set to "low" in privacy_defaults.
    t.edit("battery-autodownload", f,
           "wifi: MediaAutoDownloadConnection(enabled: true, preset: .high, custom: nil), downloadInBackground: true,",
           "wifi: MediaAutoDownloadConnection(enabled: true, preset: .medium, custom: nil), downloadInBackground: false,")


def quiet_logs(t: Tree):
    """No logs on disk: they cost battery (every network packet and database event formatted and
    written) and keep a record of what the app did."""
    # A sideloaded app has a sandbox receipt, which Telegram takes for a debug build and logs
    # everything to files. Only real debug builds count as debug now.
    t.edit("logs-no-sandbox-debug", "submodules/TelegramUI/Sources/AppDelegate.swift",
           "        if Bundle.main.appStoreReceiptURL?.lastPathComponent == \"sandboxReceipt\" {\n",
           "        // ilvtg: a sideloaded build has a sandbox receipt too; it is not a debug build. Logs\n"
           "        // only when launched with ILVTG_DEBUG_LOGS=1 (from Xcode).\n"
           "        if ProcessInfo.processInfo.environment[\"ILVTG_DEBUG_LOGS\"] == \"1\" {\n")
    log = CORE + "Utils/Log.swift"
    # Off from the start (not only once the settings are read), so launch logs nothing either.
    t.edit("logs-off-at-start", log,
           "    public var logToFile: Bool = true {\n",
           "    public var logToFile: Bool = false {\n")
    t.edit("logs-console-off-at-start", log,
           "    public var logToConsole: Bool = true {\n",
           "    public var logToConsole: Bool = false {\n")
    # The "critical" short log is written whatever the settings say: only with logging on now.
    t.edit("logs-short-log", log,
           "    public func shortLog(_ tag: String, _ what: @autoclosure () -> String) {\n"
           "        let string = what()\n",
           "    public func shortLog(_ tag: String, _ what: @autoclosure () -> String) {\n"
           "        if !self.logToFile {\n"
           "            return\n"
           "        }\n"
           "        let string = what()\n")
    t.edit("logs-remove-old", log,
           "    public func sync() {\n",
           "    /// ilvtg: with logging off, the log files left by earlier versions are removed.\n"
           "    public func ilvRemoveLogFiles() {\n"
           "        self.queue.async {\n"
           "            if self.logToFile {\n"
           "                return\n"
           "            }\n"
           "            self.file = nil\n"
           "            self.shortFile = nil\n"
           "            if let names = try? FileManager.default.contentsOfDirectory(atPath: self.basePath) {\n"
           "                for name in names where name.hasPrefix(\"log-\") || name.hasPrefix(\"critlog-\") {\n"
           "                    let _ = try? FileManager.default.removeItem(atPath: self.basePath + \"/\" + name)\n"
           "                }\n"
           "            }\n"
           "        }\n"
           "    }\n"
           "\n"
           "    public func sync() {\n")
    t.edit("logs-remove-old-call", "submodules/TelegramUI/Sources/AppDelegate.swift",
           "            Logger.shared.redactSensitiveData = loggingSettings.redactSensitiveData\n",
           "            Logger.shared.redactSensitiveData = loggingSettings.redactSensitiveData\n"
           "            Logger.shared.ilvRemoveLogFiles()\n")
    # MTProto formats its log lines (every packet) whenever logging is not switched off; it starts
    # off now, and the logger switches it on if logging is turned on.
    t.edit("logs-mtproto-off", "submodules/MtProtoKit/Sources/MTLogging.m",
           "static bool MTLogEnabledValue = true;\n",
           "static bool MTLogEnabledValue = false;\n")
    # Calls: no log files of the call (they hold the addresses of the call's servers).
    t.edit("logs-no-call-log", "submodules/TelegramVoip/Sources/OngoingCallContext.swift",
           "        self.logPath = logName.isEmpty ? \"\" : callLogsPath(account: self.account) + \"/\" + logName + \".log\"\n",
           "        // ilvtg: no call log on disk.\n"
           "        self.logPath = \"\"\n")
    t.edit("logs-no-group-call-log", "submodules/TelegramCallsUI/Sources/PresentationGroupCall.swift",
           "logPath: allocateCallLogPath(account: self.account),",
           "logPath: \"\",")
    # Statistics for Telegram's servers: when the server asks (network_telemetry_enabled), every
    # request is timed and its failures written to <account>/network-telemetry/; download speeds
    # and app events are kept in the database to be sent with help.saveAppLog. ilvtg never sends
    # them (IlvPrivacy blocks help.saveAppLog), so none of it is recorded now, as Telegram does on
    # macOS. Events already waiting in the database are dropped at the next launch.
    t.edit("telemetry-off", CORE + "State/AppLogEventCollection.swift",
           "    static var allowsLegacyEvents: Bool {\n"
           "        #if os(macOS)\n"
           "        return false\n"
           "        #else\n"
           "        return true\n"
           "        #endif\n"
           "    }\n",
           "    static var allowsLegacyEvents: Bool {\n"
           "        // ilvtg: nothing is collected for help.saveAppLog, which ilvtg never sends.\n"
           "        return false\n"
           "    }\n")


def extras(t: Tree):
    # Confirmation before outgoing calls.
    t.copy("confirm-calls-source", ROOT / "src/TelegramUI/IlvCallConfirm.swift",
           "submodules/TelegramUI/Sources/Ilv/IlvCallConfirm.swift")
    t.edit("confirm-calls", "submodules/TelegramUI/Sources/AccountContext.swift",
           "    public func requestCall(peerId: EnginePeer.Id, isVideo: Bool, completion: @escaping () -> Void) {\n"
           "        guard let callResult = ",
           "    public func requestCall(peerId: EnginePeer.Id, isVideo: Bool, completion: @escaping () -> Void) {\n"
           "        if IlvPrivacy.isEnabled(.confirmCalls) {\n"
           "            ilvConfirmCall(context: self, peerId: peerId, isVideo: isVideo, confirmed: { [weak self] in\n"
           "                self?.ilvPerformRequestCall(peerId: peerId, isVideo: isVideo, completion: completion)\n"
           "            })\n"
           "            return\n"
           "        }\n"
           "        self.ilvPerformRequestCall(peerId: peerId, isVideo: isVideo, completion: completion)\n"
           "    }\n"
           "\n"
           "    func ilvPerformRequestCall(peerId: EnginePeer.Id, isVideo: Bool, completion: @escaping () -> Void) {\n"
           "        guard let callResult = ")

    # Premium, Stars and gift rows hidden in Settings.
    t.edit("hide-premium", "submodules/TelegramUI/Components/PeerInfo/PeerInfoScreen/Sources/PeerInfoSettingsItems.swift",
           "    for section in SettingsSection.allCases {\n"
           "        if let sectionItems = items[section], !sectionItems.isEmpty {\n",
           "    for section in SettingsSection.allCases {\n"
           "        if section == .payment && IlvPrivacy.isEnabled(.hidePremiumPromos) {\n"
           "            continue\n"
           "        }\n"
           "        if let sectionItems = items[section], !sectionItems.isEmpty {\n")


def stories_and_locks(t: Tree, app: dict):
    msgs = "submodules/TelegramCore/Sources/TelegramEngine/Messages/TelegramEngineMessages.swift"
    # Hidden stories: no stories bar and no preloading.
    t.edit("hide-stories", msgs,
           "        public func storySubscriptions(isHidden: Bool, tempKeepNewlyArchived: Bool = false) -> Signal<EngineStorySubscriptions, NoError> {\n",
           "        public func storySubscriptions(isHidden: Bool, tempKeepNewlyArchived: Bool = false) -> Signal<EngineStorySubscriptions, NoError> {\n"
           "            if IlvPrivacy.isEnabled(.hideStories) {\n"
           "                return .single(EngineStorySubscriptions(accountItem: nil, items: [], hasMoreToken: nil))\n"
           "            }\n")
    t.edit("hide-stories-preload", msgs,
           "        public func preloadStorySubscriptions(isHidden: Bool, preferHighQuality: Signal<Bool, NoError>) -> Signal<[EngineMedia.Id: StoryPreloadInfo], NoError> {\n",
           "        public func preloadStorySubscriptions(isHidden: Bool, preferHighQuality: Signal<Bool, NoError>) -> Signal<[EngineMedia.Id: StoryPreloadInfo], NoError> {\n"
           "            if IlvPrivacy.isEnabled(.hideStories) {\n"
           "                return .single([:])\n"
           "            }\n")

    # "Save to Gallery" for anyone's story, without Premium.
    f = "submodules/TelegramUI/Components/Stories/StoryContainerScreen/Sources/StoryItemSetContainerComponent.swift"
    t.edit("download-stories-menu", f,
           "                    } else if !component.slice.item.storyItem.isForwardingDisabled {\n",
           "                    } else if !component.slice.item.storyItem.isForwardingDisabled || IlvPrivacy.isEnabled(.downloadStories) {\n")
    t.edit("download-stories-icon", f,
           "UIImage(bundleImageName: accountUser.isPremium ? \"Chat/Context Menu/Download\" : \"Chat/Context Menu/DownloadLocked\")",
           "UIImage(bundleImageName: (accountUser.isPremium || IlvPrivacy.isEnabled(.downloadStories)) ? \"Chat/Context Menu/Download\" : \"Chat/Context Menu/DownloadLocked\")")
    t.edit("download-stories-save", f,
           "                            if accountUser.isPremium {\n"
           "                                self.requestSave()\n",
           "                            if accountUser.isPremium || IlvPrivacy.isEnabled(.downloadStories) {\n"
           "                                self.requestSave()\n")

    # Locked chats: Face ID / Touch ID / passcode before opening; empty long-press preview.
    t.copy("chat-lock-source", ROOT / "src/TelegramUI/IlvChatLockGate.swift",
           "submodules/TelegramUI/Sources/Ilv/IlvChatLockGate.swift")
    t.edit("chat-lock-open", "submodules/TelegramUI/Sources/NavigateToChatController.swift",
           "public func navigateToChatControllerImpl(_ params: NavigateToChatControllerParams) {\n",
           "public func navigateToChatControllerImpl(_ params: NavigateToChatControllerParams) {\n"
           "    if case let .peer(peer) = params.chatLocation, ilvChatNeedsUnlock(peer.id) {\n"
           "        ilvUnlockChat(peer.id, completion: {\n"
           "            ilvNavigateToChatControllerAfterUnlock(params)\n"
           "        })\n"
           "        return\n"
           "    }\n"
           "    ilvNavigateToChatControllerAfterUnlock(params)\n"
           "}\n"
           "\n"
           "private func ilvNavigateToChatControllerAfterUnlock(_ params: NavigateToChatControllerParams) {\n")
    t.edit("chat-lock-preview", "submodules/TelegramUI/Sources/ChatController.swift",
           "    override public func loadDisplayNode() {\n"
           "        self.loadDisplayNodeImpl()\n",
           "    override public func loadDisplayNode() {\n"
           "        self.loadDisplayNodeImpl()\n"
           "        if case .standard(.previewing) = self.presentationInterfaceState.mode, case let .peer(peerId) = self.chatLocation, ilvChatNeedsUnlock(peerId) {\n"
           "            self.displayNode.isHidden = true\n"
           "        }\n")

    # 120 Hz on ProMotion iPhones unless app.json turns it off (60 Hz saves battery).
    # The workflow's "refresh_rate" input (ILVTG_REFRESH_RATE=60) overrides app.json.
    high_refresh_rate = app.get("high_refresh_rate", True) and os.environ.get("ILVTG_REFRESH_RATE", "120") != "60"
    if not high_refresh_rate:
        t.edit("refresh-rate-60hz", "Telegram/BUILD",
               "    <key>CADisableMinimumFrameDurationOnPhone</key>\n    <true/>\n",
               "    <key>CADisableMinimumFrameDurationOnPhone</key>\n    <false/>\n")


def more_features(t: Tree):
    """Links, metadata, panic gesture, cache cleanup, exact times, message filter, confirmations
    before sending, auto-archive and translation on the device."""
    # Tracking parameters removed from outgoing links (after the copies of protected forwards).
    t.edit("clean-links-send", CORE + "PendingMessages/EnqueueMessage.swift",
           "    |> mapToSignal { messages in ilvPrepareProtectedForwards(account: account, messages: messages) }\n",
           "    |> mapToSignal { messages in ilvPrepareProtectedForwards(account: account, messages: messages) }\n"
           "    |> map { messages in ilvPrepareOutgoingPrivacy(messages) }\n")
    # ...and from every link opened outside the app or in the in-app browser.
    t.edit("clean-links-open", "submodules/TelegramUI/Sources/OpenUrl.swift",
           "    // A login part hides the host a link opens (see `externalUrlWithLoginPart`).",
           "    let url = IlvLinks.cleanedForOpening(url)\n"
           "    // A login part hides the host a link opens (see `externalUrlWithLoginPart`).")

    # Metadata removed from videos sent as files from the gallery and from files picked in Files.
    t.edit("strip-metadata-video", "submodules/TelegramUI/Components/Resources/FetchVideoMediaResource/Sources/FetchVideoMediaResource.swift",
           "                                subscriber.putNext(.copyLocalItem(AVURLAssetCopyItem(url: asset.url)))\n",
           "                                if let ilvStripped = IlvMetadata.strippedCopy(of: asset.url) {\n"
           "                                    subscriber.putNext(.moveTempFile(file: ilvStripped))\n"
           "                                } else {\n"
           "                                    subscriber.putNext(.copyLocalItem(AVURLAssetCopyItem(url: asset.url)))\n"
           "                                }\n")
    t.edit("strip-metadata-files", "submodules/ICloudResources/Sources/ICloudResources.swift",
           "                subscriber.putNext(.copyLocalItem(ICloudFileResourceCopyItem(url: url)))\n",
           "                if let ilvStripped = IlvMetadata.strippedCopy(of: url) {\n"
           "                    subscriber.putNext(.moveTempFile(file: ilvStripped))\n"
           "                } else {\n"
           "                    subscriber.putNext(.copyLocalItem(ICloudFileResourceCopyItem(url: url)))\n"
           "                }\n")

    # Panic gesture: shaking the phone closes the open chat and locks the app.
    t.edit("panic-shake", "submodules/TelegramUI/Sources/AppDelegate.swift",
           "                return (self.mainWindow?.viewController as? TelegramRootController)?.chatListController?.lockViewFrame\n"
           "            })\n",
           "                return (self.mainWindow?.viewController as? TelegramRootController)?.chatListController?.lockViewFrame\n"
           "            })\n"
           "            self.mainWindow.motionShake = { [weak self, weak appLockContext] in\n"
           "                guard IlvPrivacy.isEnabled(.panicShake) else {\n"
           "                    return\n"
           "                }\n"
           "                self?.mainWindow?.viewController?.view.endEditing(true)\n"
           "                (self?.mainWindow?.viewController as? TelegramRootController)?.popToRoot(animated: false)\n"
           "                appLockContext?.lock()\n"
           "            }\n"
           "            IlvPrivacyShield.shared.install()\n"
           "            IlvDevStats.shared.install()\n")

    # Once per account and launch: cache cleanup and the watcher for chats from strangers.
    t.edit("account-started", "submodules/TelegramUI/Sources/AccountContext.swift",
           "        if !temp {\n"
           "            let currentCountriesConfiguration = self.currentCountriesConfiguration\n",
           "        if !temp {\n"
           "            ilvAccountStarted(account: account)\n"
           "            let currentCountriesConfiguration = self.currentCountriesConfiguration\n")

    # Seconds in message times.
    t.edit("message-seconds", "submodules/TelegramUI/Components/Chat/ChatMessageDateAndStatusNode/Sources/StringForMessageTimestampStatus.swift",
           "    var dateText = stringForMessageTimestamp(timestamp: timestamp, dateTimeFormat: dateTimeFormat)\n",
           "    var dateText = stringForMessageTimestamp(timestamp: timestamp, dateTimeFormat: dateTimeFormat, withSeconds: IlvPrivacy.isEnabled(.secondsInTimestamps))\n")

    # Exact "last seen": the time instead of "5 minutes ago", and with older dates too.
    f = "submodules/TelegramStringFormatting/Sources/PresenceStrings.swift"
    t.edit("exact-last-seen", f,
           "    case let .present(statusTimestamp):\n"
           "        if statusTimestamp >= timestamp {\n"
           "            return (strings.Presence_online, true)\n"
           "        } else {\n"
           "            let difference = timestamp - statusTimestamp\n"
           "            if difference < 60 {\n",
           "    case let .present(statusTimestamp):\n"
           "        let expanded = expanded || IlvPrivacy.isEnabled(.exactLastSeen)\n"
           "        if statusTimestamp >= timestamp {\n"
           "            return (strings.Presence_online, true)\n"
           "        } else {\n"
           "            let difference = timestamp - statusTimestamp\n"
           "            if difference < 60 && !expanded {\n")
    t.edit("exact-last-seen-date", f,
           "                    return (strings.LastSeen_AtDate(stringForTimestamp(day: timeinfo.tm_mday, month: timeinfo.tm_mon + 1, year: timeinfo.tm_year, dateTimeFormat: dateTimeFormat)).string, false)\n",
           "                    return (strings.LastSeen_AtDate(stringForTimestamp(day: timeinfo.tm_mday, month: timeinfo.tm_mon + 1, year: timeinfo.tm_year, dateTimeFormat: dateTimeFormat) + (expanded ? \" \" + stringForShortTimestamp(hours: timeinfo.tm_hour, minutes: timeinfo.tm_min, dateTimeFormat: dateTimeFormat) : \"\")).string, false)\n",
           count=2)

    # Messages hidden by the word and people filter.
    t.edit("message-filter", "submodules/TelegramUI/Sources/ChatHistoryEntriesForView.swift",
           "        if pendingRemovedMessages.contains(message.id) {\n"
           "            continue\n"
           "        }\n",
           "        if pendingRemovedMessages.contains(message.id) {\n"
           "            continue\n"
           "        }\n"
           "        if IlvFilter.hides(message) {\n"
           "            continue\n"
           "        }\n")

    # A confirmation before voice messages, stickers and GIFs are sent; translation on the device.
    t.copy("chat-extras-source", ROOT / "src/TelegramUI/IlvChatExtras.swift",
           "submodules/TelegramUI/Sources/Ilv/IlvChatExtras.swift")
    t.edit("confirm-media-send", "submodules/TelegramUI/Sources/ChatController.swift",
           "    func sendMessages(_ messages: [EnqueueMessage], media: Bool = false, postpone: Bool = false, commit: Bool = false, presentSchedulePickerInOverlay: Bool = false) {\n",
           "    func sendMessages(_ messages: [EnqueueMessage], media: Bool = false, postpone: Bool = false, commit: Bool = false, presentSchedulePickerInOverlay: Bool = false) {\n"
           "        if !commit, ilvConfirmSendIfNeeded(context: self.context, messages: messages, present: { [weak self] controller in\n"
           "            self?.present(controller, in: .window(.root))\n"
           "        }, send: { [weak self] in\n"
           "            IlvSendConfirm.bypass = true\n"
           "            self?.sendMessages(messages, media: media, postpone: postpone, commit: commit, presentSchedulePickerInOverlay: presentSchedulePickerInOverlay)\n"
           "            IlvSendConfirm.bypass = false\n"
           "        }) {\n"
           "            return\n"
           "        }\n")


def spy_features(t: Tree):
    """Hidden chats, the app switcher shield, activity tracking, profile history, voice
    transcription on the device, tab order and titles, and reading in ghost mode."""
    t.copy("shield-source", ROOT / "src/TelegramUI/IlvShield.swift",
           "submodules/TelegramUI/Sources/Ilv/IlvShield.swift")
    t.copy("dev-stats-source", ROOT / "src/TelegramUI/IlvDevStats.swift",
           "submodules/TelegramUI/Sources/Ilv/IlvDevStats.swift")

    # Telegram 13.5 opens a new chat list by default. ilvtg keeps the chat list its features are built
    # on (hidden chats, the story question, the lock menu).
    t.edit("chat-list-v2-off", "submodules/TelegramUI/Components/ChatList/ChatListV2Model/Sources/ChatListV2Switch.swift",
           "        let killswitch = serverKillswitch ?? rememberedKillswitch ?? false\n"
           "        return !debugOptOut && !killswitch\n",
           "        let _ = (debugOptOut, serverKillswitch, rememberedKillswitch)\n"
           "        return false\n")

    # Hidden chats are left out of every chat list (main list, archive, folders, pickers).
    t.edit("hidden-chats", "submodules/ChatListUI/Sources/Node/ChatListNodeEntries.swift",
           "        if let peerId = peerId, state.pendingRemovalItemIds.contains(ChatListNodeState.ItemId(peerId: peerId, threadId: threadId)) {\n"
           "            continue loop\n"
           "        }\n",
           "        if let peerId = peerId, state.pendingRemovalItemIds.contains(ChatListNodeState.ItemId(peerId: peerId, threadId: threadId)) {\n"
           "            continue loop\n"
           "        }\n"
           "        if let peerId = peerId, threadId == nil, IlvHiddenChats.isHidden(peerId) {\n"
           "            continue loop\n"
           "        }\n")

    # Earlier names, usernames and avatars, noticed when Telegram updates a user.
    t.edit("profile-history", CORE + "UpdatePeers.swift",
           "        if let previous = previous as? TelegramUser, let updatedUser = updated as? TelegramUser {\n"
           "            updated = TelegramUser.merge(lhs: previous, rhs: updatedUser)\n"
           "        }\n",
           "        if let previous = previous as? TelegramUser, let updatedUser = updated as? TelegramUser {\n"
           "            updated = TelegramUser.merge(lhs: previous, rhs: updatedUser)\n"
           "        }\n"
           "        IlvProfileHistory.record(previous: previous, updated: updated)\n")

    # Tab order and titles.
    f = "submodules/TelegramUI/Sources/TelegramRootController.swift"
    t.edit("tabs-order-add", f,
           "        let chatsIndex = controllers.firstIndex(where: { $0 === chatListController }) ?? 0\n"
           "        tabBarController.setControllers(controllers, selectedIndex: restoreSettignsController != nil ? (controllers.count - 1) : chatsIndex)\n",
           "        controllers = self.ilvOrderedTabs(controllers)\n"
           "        let chatsIndex = controllers.firstIndex(where: { $0 === chatListController }) ?? 0\n"
           "        let ilvSettingsIndex = controllers.firstIndex(where: { $0 === accountSettingsController }) ?? (controllers.count - 1)\n"
           "        tabBarController.setControllers(controllers, selectedIndex: restoreSettignsController != nil ? ilvSettingsIndex : chatsIndex)\n")
    t.edit("tabs-order-update", f,
           "        // A removed selected tab would otherwise fall back to index 0 (Contacts): select Chats instead.\n",
           "        controllers = self.ilvOrderedTabs(controllers)\n"
           "        // A removed selected tab would otherwise fall back to index 0 (Contacts): select Chats instead.\n")
    t.edit("tabs-custom-titles", "submodules/TelegramUI/Components/TabBarComponent/Sources/TabBarComponent.swift",
           "                title = tabBarItem.title ?? \" \"\n",
           "                title = { () -> String in\n"
           "                    let original = tabBarItem.title ?? \" \"\n"
           "                    return (UserDefaults.standard.dictionary(forKey: \"ilvtg.tabs.titles\") as? [String: String])?[original] ?? original\n"
           "                }()\n")

    # Tapping the "Chats" title no longer locks the app; "Lock the app" is in the menu of a long
    # press on the Chats tab instead.
    t.edit("lock-title-tap", "submodules/TelegramUI/Components/ChatListHeaderComponent/Sources/ChatListNavigationBar.swift",
           "                toggleIsLocked: { [weak self] in\n"
           "                    guard let self, let component = self.component else {\n"
           "                        return\n"
           "                    }\n"
           "                    component.context.sharedContext.appLockContext.lock()\n"
           "                },\n",
           "                toggleIsLocked: {\n"
           "                    // ilvtg: locking is in the long-press menu of the Chats tab.\n"
           "                },\n")
    t.edit("lock-tab-menu", "submodules/ChatListUI/Sources/ChatListController.swift",
           "        var items: [ContextMenuItem] = []\n"
           "        items.append(.action(ContextMenuActionItem(text: hasFolders ? presentationData.strings.ChatList_EditFolders",
           "        var items: [ContextMenuItem] = []\n"
           "        items.append(.action(ContextMenuActionItem(text: (Locale.preferredLanguages.first ?? \"\").hasPrefix(\"ru\") ? \"Заблокировать приложение\" : \"Lock the app\", icon: { theme in\n"
           "            return generateTintedImage(image: UIImage(bundleImageName: \"Chat/Context Menu/EyeLocked\"), color: theme.contextMenu.primaryColor)\n"
           "        }, action: { c, _ in\n"
           "            c?.dismiss(completion: {\n"
           "                context.sharedContext.appLockContext.lock()\n"
           "            })\n"
           "        })))\n"
           "        items.append(.action(ContextMenuActionItem(text: hasFolders ? presentationData.strings.ChatList_EditFolders")

    # Classic design: opaque bars and buttons instead of glass. Telegram's own glass imitation
    # (used before iOS 26) is switched on and drawn as a flat fill with a hairline border.
    f = "submodules/TelegramUI/Components/GlassBackgroundComponent/Sources/GlassBackgroundComponent.swift"
    t.edit("classic-design-draw", f,
           "                #if DEBUG\n"
           "                //foregroundView.image = nil\n"
           "                #endif\n",
           "                if ilvClassicDesignEnabled(), let ilvFill = GlassBackgroundView.ilvClassicFill(isDark: isDark, tintColor: tintColor) {\n"
           "                    foregroundView.image = GlassBackgroundView.ilvClassicImage(shape: shape, size: size, inset: shadowInset, fillColor: ilvFill, isDark: isDark)\n"
           "                    self.shadowView?.isHidden = true\n"
           "                    self.legacyView?.isHidden = true\n"
           "                }\n"
           "                #if DEBUG\n"
           "                //foregroundView.image = nil\n"
           "                #endif\n")
    t.append("classic-design-helpers", f, CLASSIC_DESIGN_SWIFT)
    f = "submodules/TelegramUI/Sources/SharedAccountContext.swift"
    t.edit("classic-design-init", f,
           "        GlassBackgroundView.useCustomGlassImpl = immediateExperimentalUISettingsValue.with({ $0.fakeGlass })\n",
           "        GlassBackgroundView.useCustomGlassImpl = immediateExperimentalUISettingsValue.with({ $0.fakeGlass }) || ilvClassicDesignEnabled()\n")
    t.edit("classic-design-update", f,
           "                GlassBackgroundView.useCustomGlassImpl = settings.fakeGlass\n",
           "                GlassBackgroundView.useCustomGlassImpl = settings.fakeGlass || ilvClassicDesignEnabled()\n")

    # Classic design, part two: the old full-width tab bar (TabBarNode, still in upstream but
    # unused) instead of the floating glass one. Edit toolbars and side (iPad) placement keep the
    # new bar.
    f = "submodules/TabBarUI/Sources/TabBarContollerNode.swift"
    t.edit("classic-tabbar-properties", f,
           "    private let tabBarView = ComponentView<Empty>()\n",
           "    private let tabBarView = ComponentView<Empty>()\n"
           "    private var ilvLegacyTabBar: TabBarNode?\n"
           "    private let ilvLegacySeparator = ASDisplayNode()\n"
           "    private let ilvContextSource = ContextExtractedContentContainingView(frame: CGRect())\n")
    t.edit("classic-tabbar-create", f,
           "        //self.addSubnode(self.tabBarNode)\n",
           "        if UserDefaults.standard.bool(forKey: \"ilvtg.privacy.classicDesign\") {\n"
           "            let legacyTabBar = TabBarNode(theme: theme, itemSelected: itemSelected, contextAction: { [weak self] index, _, gesture in\n"
           "                self?.ilvLegacyContextAction(index: index, gesture: gesture)\n"
           "            }, swipeAction: swipeAction)\n"
           "            self.ilvLegacyTabBar = legacyTabBar\n"
           "            self.addSubnode(legacyTabBar)\n"
           "            self.ilvLegacySeparator.backgroundColor = theme.rootController.tabBar.separatorColor\n"
           "            self.addSubnode(self.ilvLegacySeparator)\n"
           "        }\n"
           "        //self.addSubnode(self.tabBarNode)\n")
    t.edit("classic-tabbar-layout", f,
           "    private func updateImpl(params: Params, transition: ContainedViewLayoutTransition) -> CGFloat? {\n",
           "    private func updateImpl(params: Params, transition: ContainedViewLayoutTransition) -> CGFloat? {\n"
           "        if let ilvLegacyTabBar = self.ilvLegacyTabBar {\n"
           "            if params.toolbar == nil && self.sidePlacement(for: params.layout) == nil {\n"
           "                return self.ilvClassicLayout(params: params, legacyTabBar: ilvLegacyTabBar, transition: transition)\n"
           "            }\n"
           "            ilvLegacyTabBar.alpha = 0.0\n"
           "            self.ilvLegacySeparator.alpha = 0.0\n"
           "        }\n")
    t.edit("classic-tabbar-theme", f,
           "        self.disabledOverlayNode.backgroundColor = theme.rootController.tabBar.backgroundColor.withAlphaComponent(0.5)\n"
           "        self.requestUpdate()\n",
           "        self.disabledOverlayNode.backgroundColor = theme.rootController.tabBar.backgroundColor.withAlphaComponent(0.5)\n"
           "        self.ilvLegacyTabBar?.updateTheme(theme)\n"
           "        self.ilvLegacySeparator.backgroundColor = theme.rootController.tabBar.separatorColor\n"
           "        self.requestUpdate()\n")
    t.edit("classic-tabbar-frame", f,
           "    func frameForControllerTab(at index: Int) -> CGRect? {\n"
           "        guard let tabBarView = self.tabBarView.view as? TabBarComponent.View else {\n",
           "    func frameForControllerTab(at index: Int) -> CGRect? {\n"
           "        if let ilvLegacyTabBar = self.ilvLegacyTabBar, ilvLegacyTabBar.alpha > 0.0, index >= 0, index < ilvLegacyTabBar.tabBarItems.count, let frame = ilvLegacyTabBar.frameForControllerTab(at: index) {\n"
           "            return self.view.convert(frame, from: ilvLegacyTabBar.view)\n"
           "        }\n"
           "        guard let tabBarView = self.tabBarView.view as? TabBarComponent.View else {\n")
    t.edit("classic-tabbar-hit", f,
           "    func isPointInsideContentArea(point: CGPoint) -> Bool {\n",
           "    func isPointInsideContentArea(point: CGPoint) -> Bool {\n"
           "        if let ilvLegacyTabBar = self.ilvLegacyTabBar, ilvLegacyTabBar.alpha > 0.0 {\n"
           "            return point.y < ilvLegacyTabBar.frame.minY\n"
           "        }\n")
    t.edit("classic-tabbar-items", f,
           "        self.tabBarItems = items\n",
           "        self.tabBarItems = items\n"
           "        self.ilvLegacyTabBar?.tabBarItems = items\n")
    t.edit("classic-tabbar-selected", f,
           "        self.selectedIndex = index\n"
           "        self.isChangingSelectedIndex = true\n",
           "        self.selectedIndex = index\n"
           "        self.ilvLegacyTabBar?.selectedIndex = index\n"
           "        self.isChangingSelectedIndex = true\n")
    t.append("classic-tabbar-helpers", f, CLASSIC_TABBAR_SWIFT)

    # Reading in ghost mode: the read mark set on this device survives the server's read state.
    t.edit("ghost-read-floor-record", CORE + "State/SynchronizePeerReadState.swift",
           "private func pushPeerReadState(network: Network, postbox: Postbox, stateManager: AccountStateManager, peerId: PeerId, readState: PeerReadState) -> Signal<PeerReadState, PeerReadStateValidationError> {\n",
           "private func pushPeerReadState(network: Network, postbox: Postbox, stateManager: AccountStateManager, peerId: PeerId, readState: PeerReadState) -> Signal<PeerReadState, PeerReadStateValidationError> {\n"
           "    if case let .idBased(ilvMaxIncomingReadId, _, _, _, _) = readState, IlvGhost.isActive(.readReceipts, peerId: peerId, scope: network.ilvGhostScope) {\n"
           "        IlvGhostRead.record(peerId, maxIncomingReadId: ilvMaxIncomingReadId)\n"
           "    }\n")
    t.edit("ghost-read-floor-hook", "submodules/Postbox/Sources/Postbox.swift",
           "    public func resetIncomingReadStates(_ states: [PeerId: [MessageId.Namespace: PeerReadState]]) {\n"
           "        assert(!self.disposed)\n"
           "        self.postbox?.resetIncomingReadStates(states)\n"
           "    }\n",
           "    public func resetIncomingReadStates(_ states: [PeerId: [MessageId.Namespace: PeerReadState]]) {\n"
           "        assert(!self.disposed)\n"
           "        self.postbox?.resetIncomingReadStates(states)\n"
           "        // ilvtg: chats read on this device in ghost mode stay read.\n"
           "        if let floor = postboxIncomingReadFloor {\n"
           "            for (peerId, namespaces) in states {\n"
           "                guard let maxId = floor(peerId) else {\n"
           "                    continue\n"
           "                }\n"
           "                for (namespace, state) in namespaces {\n"
           "                    if case let .idBased(maxIncomingReadId, _, _, _, markedUnread) = state, !markedUnread, maxIncomingReadId < maxId {\n"
           "                        self.postbox?.ilvApplyIncomingReadFloor(MessageId(peerId: peerId, namespace: namespace, id: maxId))\n"
           "                    }\n"
           "                }\n"
           "            }\n"
           "        }\n"
           "    }\n")
    # The kept mark goes back without asking for another check against the server: the server
    # still counts those messages unread, so the check would bring the old state back, the mark
    # would be applied again, and so on.
    t.edit("ghost-read-floor-apply", "submodules/Postbox/Sources/Postbox.swift",
           "    fileprivate func applyIncomingReadMaxId(_ messageId: MessageId) {\n"
           "        self.messageHistoryTable.applyIncomingReadMaxId(messageId, operationsByPeerId: &self.currentOperationsByPeerId, updatedPeerReadStateOperations: &self.currentUpdatedSynchronizeReadStateOperations)\n"
           "    }\n",
           "    fileprivate func applyIncomingReadMaxId(_ messageId: MessageId) {\n"
           "        self.messageHistoryTable.applyIncomingReadMaxId(messageId, operationsByPeerId: &self.currentOperationsByPeerId, updatedPeerReadStateOperations: &self.currentUpdatedSynchronizeReadStateOperations)\n"
           "    }\n"
           "\n"
           "    fileprivate func ilvApplyIncomingReadFloor(_ messageId: MessageId) {\n"
           "        self.messageHistoryTable.applyIncomingReadMaxId(messageId, operationsByPeerId: &self.currentOperationsByPeerId, updatedPeerReadStateOperations: &self.currentUpdatedSynchronizeReadStateOperations)\n"
           "        self.synchronizeReadStateTable.set(messageId.peerId, operation: nil, operations: &self.currentUpdatedSynchronizeReadStateOperations)\n"
           "    }\n")
    t.append("ghost-read-floor-var", "submodules/Postbox/Sources/Postbox.swift",
             "\n/// ilvtg: the read mark kept on this device for a chat read in ghost mode (set by TelegramCore).\n"
             "public var postboxIncomingReadFloor: ((PeerId) -> MessageId.Id?)?\n")


STORY_WARNING_SWIFT = """

// ilvtg — "Ask before opening a story" (Settings → ilvtg → Privacy → Ghost mode). Asked when ghost
// mode hides reading for the account or the author, but not story views, so the author would see
// the view.
func ilvStoryNeedsWarning(context: AccountContext, peerId: EnginePeer.Id) -> Bool {
    let scope = context.account.ilvGhostScope
    guard IlvPrivacy.isEnabled(.ghostStoryWarning, scope: scope), peerId != context.account.peerId else {
        return false
    }
    return !IlvGhost.isActive(.storyViews, peerId: peerId, scope: scope)
}

func ilvPresentStoryWarning(context: AccountContext, open: @escaping () -> Void) {
    let ru = context.sharedContext.currentPresentationData.with { $0 }.strings.baseLanguageCode.hasPrefix("ru")
    let alert = UIAlertController(title: ru ? "Автор увидит просмотр" : "The author will see the view", message: ru ? "Режим призрака сейчас не скрывает просмотры историй этого человека." : "Ghost mode does not hide your views of this person's stories right now.", preferredStyle: .alert)
    alert.addAction(UIAlertAction(title: ru ? "Отмена" : "Cancel", style: .cancel, handler: nil))
    alert.addAction(UIAlertAction(title: ru ? "Смотреть" : "View", style: .default, handler: { _ in
        open()
    }))
    context.sharedContext.applicationBindings.presentNativeController(alert)
}
"""


CLASSIC_DESIGN_SWIFT = """
// ilvtg — classic design (Settings → ilvtg → Appearance): opaque backgrounds instead of glass.
// TelegramCore's IlvStore mirrors this key to UserDefaults.
public func ilvClassicDesignEnabled() -> Bool {
    return UserDefaults.standard.bool(forKey: "ilvtg.privacy.classicDesign")
}

extension GlassBackgroundView {
    /// The flat color for a glass background; nil keeps the clear glass used over photos and video.
    static func ilvClassicFill(isDark: Bool, tintColor: TintColor) -> UIColor? {
        switch tintColor.kind {
        case .panel, .untinted:
            return isDark ? UIColor(rgb: 0x1c1c1d) : UIColor(rgb: 0xf7f7f7)
        case .clear:
            return nil
        case let .custom(style, color):
            if case .clear = style {
                return nil
            }
            var alpha: CGFloat = 0.0
            color.getRed(nil, green: nil, blue: nil, alpha: &alpha)
            if alpha < 0.05 {
                return isDark ? UIColor(rgb: 0x1c1c1d) : UIColor(rgb: 0xf7f7f7)
            }
            return color.withAlphaComponent(1.0)
        }
    }

    private static func ilvRoundedPath(_ rect: CGRect, _ radii: CornerRadii) -> UIBezierPath {
        let path = UIBezierPath()
        path.move(to: CGPoint(x: rect.minX + radii.topLeft, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - radii.topRight, y: rect.minY))
        path.addArc(withCenter: CGPoint(x: rect.maxX - radii.topRight, y: rect.minY + radii.topRight), radius: radii.topRight, startAngle: -CGFloat.pi / 2.0, endAngle: 0.0, clockwise: true)
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - radii.bottomRight))
        path.addArc(withCenter: CGPoint(x: rect.maxX - radii.bottomRight, y: rect.maxY - radii.bottomRight), radius: radii.bottomRight, startAngle: 0.0, endAngle: CGFloat.pi / 2.0, clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX + radii.bottomLeft, y: rect.maxY))
        path.addArc(withCenter: CGPoint(x: rect.minX + radii.bottomLeft, y: rect.maxY - radii.bottomLeft), radius: radii.bottomLeft, startAngle: CGFloat.pi / 2.0, endAngle: CGFloat.pi, clockwise: true)
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + radii.topLeft))
        path.addArc(withCenter: CGPoint(x: rect.minX + radii.topLeft, y: rect.minY + radii.topLeft), radius: radii.topLeft, startAngle: CGFloat.pi, endAngle: CGFloat.pi * 1.5, clockwise: true)
        path.close()
        return path
    }

    /// A stretchable image laid out like the glass images: the shape filled with one color and
    /// a hairline border, no highlights, blur or shadow.
    static func ilvClassicImage(shape: Shape, size: CGSize, inset: CGFloat, fillColor: UIColor, isDark: Bool) -> UIImage {
        let imageSize: CGSize
        let innerRect: CGRect
        let radii: CornerRadii
        let leftCap: Int
        let topCap: Int
        switch shape {
        case let .roundedRect(cornerRadius):
            let diameter = max(2.0, cornerRadius * 2.0)
            imageSize = CGSize(width: diameter + inset * 2.0, height: diameter + inset * 2.0)
            innerRect = CGRect(x: inset, y: inset, width: diameter, height: diameter)
            radii = CornerRadii(topLeft: cornerRadius, topRight: cornerRadius, bottomLeft: cornerRadius, bottomRight: cornerRadius)
            leftCap = Int(imageSize.width * 0.5)
            topCap = Int(imageSize.height * 0.5)
        case let .customRoundedRect(cornerRadii):
            let clamped = GlassBackgroundView.clampedCornerRadii(size: size, cornerRadii: cornerRadii)
            let metrics = legacyResizableImageMetrics(cornerRadii: clamped, inset: inset)
            imageSize = metrics.imageSize
            innerRect = metrics.innerRect
            radii = clamped
            leftCap = metrics.leftCapWidth
            topCap = metrics.topCapHeight
        }
        let border = isDark ? UIColor(white: 1.0, alpha: 0.12) : UIColor(white: 0.0, alpha: 0.12)
        return UIGraphicsImageRenderer(size: imageSize).image { _ in
            let path = GlassBackgroundView.ilvRoundedPath(innerRect, radii)
            fillColor.setFill()
            path.fill()
            border.setStroke()
            path.lineWidth = 1.0 / UIScreen.main.scale
            path.stroke()
        }.stretchableImage(withLeftCapWidth: leftCap, topCapHeight: topCap)
    }
}
"""


CLASSIC_TABBAR_SWIFT = """
// ilvtg — classic design: the old full-width tab bar.
extension TabBarControllerNode {
    private func ilvClassicLayout(params: Params, legacyTabBar: TabBarNode, transition: ContainedViewLayoutTransition) -> CGFloat? {
        self.tabBarView.view?.alpha = 0.0
        if let toolbar = self.toolbar {
            self.toolbar = nil
            toolbar.view?.removeFromSuperview()
        }
        let layout = params.layout
        let bottomInset = layout.insets(options: []).bottom
        let height: CGFloat = 49.0 + bottomInset
        let frame = CGRect(x: 0.0, y: layout.size.height - (self.tabBarHidden ? 0.0 : height), width: layout.size.width, height: height)
        transition.updateFrame(node: legacyTabBar, frame: frame)
        legacyTabBar.updateLayout(size: frame.size, leftInset: layout.safeInsets.left, rightInset: layout.safeInsets.right, additionalSideInsets: layout.additionalInsets, bottomInset: bottomInset, transition: transition)
        transition.updateFrame(node: self.ilvLegacySeparator, frame: CGRect(x: 0.0, y: frame.minY - UIScreenPixel, width: frame.width, height: UIScreenPixel))
        legacyTabBar.alpha = 1.0
        self.ilvLegacySeparator.alpha = 1.0
        self.view.bringSubviewToFront(legacyTabBar.view)
        self.view.bringSubviewToFront(self.ilvLegacySeparator.view)
        transition.updateFrame(node: self.disabledOverlayNode, frame: frame)
        return layout.size.height - frame.minY
    }

    /// The new context menus expect a view to extract; the old bar has nodes. A plain view over the
    /// pressed tab stands in for it, so the long-press menus (folders, lock, accounts) still open.
    private func ilvLegacyContextAction(index: Int, gesture: ContextGesture) {
        guard let legacyTabBar = self.ilvLegacyTabBar, index >= 0, index < legacyTabBar.tabBarItems.count, let itemFrame = legacyTabBar.frameForControllerTab(at: index) else {
            return
        }
        let frame = self.view.convert(itemFrame, from: legacyTabBar.view)
        let source = self.ilvContextSource
        source.frame = frame
        source.contentView.frame = CGRect(origin: CGPoint(), size: frame.size)
        source.contentRect = CGRect(origin: CGPoint(), size: frame.size)
        if source.superview == nil {
            self.view.addSubview(source)
        }
        self.contextAction(index, source, gesture)
    }
}
"""


def png_size(path: Path):
    data = path.read_bytes()[:24]
    if len(data) < 24 or data[:8] != b"\x89PNG\r\n\x1a\n" or data[12:16] != b"IHDR":
        return None
    return int.from_bytes(data[16:20], "big"), int.from_bytes(data[20:24], "big")


ICON_JSON = """{
  "groups" : [
    {
      "layers" : [
        {
          "glass" : false,
          "image-name" : "icon.png",
          "name" : "icon"
        }
      ],
      "shadow" : {
        "kind" : "neutral",
        "opacity" : 0.5
      },
      "translucency" : {
        "enabled" : false,
        "value" : 0.5
      }
    }
  ],
  "supported-platforms" : {
    "squares" : "shared"
  }
}
"""

LOGO_IMAGESET_JSON = """{
  "images" : [
    {
      "idiom" : "universal",
      "filename" : "logo.png"
    }
  ],
  "info" : {
    "version" : 1,
    "author" : "xcode"
  }
}
"""


def custom_icon(t: Tree):
    """branding/icon.png (square PNG, 1024x1024 recommended) replaces the app icon and the logo
    in the ilvtg settings. Without the file the upstream icon stays."""
    icon = ROOT / "branding" / "icon.png"
    if not icon.is_file():
        return
    size = png_size(icon)
    if size is None:
        raise SystemExit("[ilvtg] branding/icon.png is not a PNG file")
    if size[0] != size[1] or size[0] < 512:
        raise SystemExit(f"[ilvtg] branding/icon.png must be square and at least 512x512, it is {size[0]}x{size[1]}")
    d = "Telegram/Telegram-iOS/Telegram.icon/"
    t.remove("icon-remove-plane", d + "Assets/Plane.svg")
    t.remove("icon-remove-oval", d + "Assets/Oval.svg")
    t.copy_binary("icon-image", icon, d + "Assets/icon.png")
    t.write("icon-json", d + "icon.json", ICON_JSON)
    logo = "submodules/TelegramUI/Images.xcassets/IlvLogo.imageset/"
    t.copy_binary("logo-image", icon, logo + "logo.png")
    t.write("logo-json", logo + "Contents.json", LOGO_IMAGESET_JSON)
    alternate_icons(t, icon)


# File name suffix and pixel size of every image in an .alticon folder (as upstream's New1).
ALTICON_SIZES = [
    ("@2x", 120), ("@3x", 180), ("-76", 76), ("-76@2x", 152), ("-83.5@2x", 167),
    ("_29x29", 29), ("_58x58", 58), ("_80x80", 80), ("_87x87", 87),
    ("_notification", 20), ("_notification@2x", 40), ("_notification@3x", 60),
]


def resize_png(src: Path, dst: Path, size: int):
    """Pillow if installed, else macOS sips; without either the image is copied unscaled (only
    the Linux patch check runs without them, and it does not build the app)."""
    dst.parent.mkdir(parents=True, exist_ok=True)
    try:
        from PIL import Image
        with Image.open(src) as image:
            image.convert("RGB").resize((size, size), Image.LANCZOS).save(dst)
        return
    except ImportError:
        pass
    if shutil.which("sips"):
        subprocess.run(["sips", "-s", "format", "png", "-z", str(size), str(size), str(src), "--out", str(dst)],
                       check=True, stdout=subprocess.DEVNULL)
        return
    shutil.copy2(src, dst)


def icon_name(path: Path) -> str:
    """branding/icons/02-cherry.png -> IlvCherry"""
    stem = path.stem.lstrip("0123456789-_ ")
    words = [w for w in "".join(c if c.isalnum() else " " for c in stem).split() if w]
    if not words:
        raise SystemExit(f"[ilvtg] {path.name}: name the file with letters, e.g. light.png")
    return "Ilv" + "".join(w[:1].upper() + w[1:] for w in words)


def alternate_icons(t: Tree, icon: Path):
    """The app icon picker (Settings → Appearance → App Icon) offers the ilvtg logo and every
    variant in branding/icons/ instead of Telegram's icons."""
    variants = [("IlvDefault", icon)]
    folder = ROOT / "branding" / "icons"
    if folder.is_dir():
        for path in sorted(folder.glob("*.png")):
            size = png_size(path)
            if size is None or size[0] != size[1] or size[0] < 512:
                raise SystemExit(f"[ilvtg] branding/icons/{path.name} must be a square PNG of at least 512x512")
            variants.append((icon_name(path), path))
    names = [name for name, _ in variants]
    if len(set(names)) != len(names):
        raise SystemExit("[ilvtg] two files in branding/icons give the same icon name")

    for name, path in variants:
        for suffix, size in ALTICON_SIZES:
            relpath = f"Telegram/Telegram-iOS/{name}.alticon/{name}{suffix}.png"
            if (t.source / relpath).exists() or relpath in t.pending:
                raise SystemExit(f"[ilvtg] {relpath} already exists")
            if t.dry_run:
                t.pending[relpath] = ""
            else:
                resize_png(path, t.source / relpath, size)
        t.applied.append("alticon-" + name)

    t.replace_region("alticon-folders", "Telegram/BUILD",
                     "alternate_icon_folders = [\n", "composer_icon_folders = ",
                     "alternate_icon_folders = [\n" + "".join(f'    "{n}",\n' for n in names) + "]\n\n")
    entries = "".join(
        f'                    PresentationAppIcon(name: "{n}", imageName: "{n}"{", isDefault: true" if n == "IlvDefault" else ""}),\n'
        for n in names)
    t.replace_region("alticon-list", "submodules/TelegramUI/Sources/AppDelegate.swift",
                     "                var icons = [\n                    PresentationAppIcon(name: \"BlueIcon\"",
                     "                return icons\n",
                     "                let icons: [PresentationAppIcon] = [\n" + entries + "                ]\n")


def sideload_compat(t: Tree):
    # The app passcode is kept in the Keychain under the App Group as access group. Sideloading
    # tools re-sign the app with their own team and entitlements, so that group (or the private
    # TEAMID.bundle group) may not be usable, and saving the passcode fails with "Couldn't update
    # the passcode". The main app now checks which group actually accepts items — the App Group,
    # the private group, then the app's default group — and keeps using the first that works.
    # With a proper signature that is the App Group, exactly as upstream.
    f = "submodules/PasscodeCore/Sources/Passcode.swift"
    t.edit("passcode-keychain-group-cache", f,
           "    private var resolvedPrivateAccessGroup: String?\n",
           "    private var resolvedPrivateAccessGroup: String?\n"
           "    private var ilvWorkingAccessGroup: String?\n")
    t.edit("passcode-keychain-fallback", f,
           "        guard let configuration = self.configuration else { throw PasscodeError.unavailable }\n"
           "        return configuration.appGroupIdentifier\n",
           "        guard let configuration = self.configuration else { throw PasscodeError.unavailable }\n"
           "        #if !os(macOS)\n"
           "        if configuration.processRole == .mainApp {\n"
           "            if let group = self.ilvWorkingAccessGroup {\n"
           "                return group\n"
           "            }\n"
           "            var candidates: [String?] = [configuration.appGroupIdentifier]\n"
           "            if let privateGroup = self.resolvedPrivateAccessGroup ?? self.resolvePrivateAccessGroup?(), !privateGroup.isEmpty {\n"
           "                if FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: configuration.appGroupIdentifier) == nil {\n"
           "                    candidates.insert(privateGroup, at: 0)\n"
           "                } else {\n"
           "                    candidates.append(privateGroup)\n"
           "                }\n"
           "            }\n"
           "            candidates.append(nil)\n"
           "            for candidate in candidates {\n"
           "                if let group = ilvProbeKeychainAccessGroup(candidate) {\n"
           "                    self.ilvWorkingAccessGroup = group\n"
           "                    return group\n"
           "                }\n"
           "            }\n"
           "        }\n"
           "        #endif\n"
           "        return configuration.appGroupIdentifier\n")
    t.append("passcode-keychain-probe", f,
             "\n#if !os(macOS)\n"
             "/// ilvtg: stores and removes a test item under the access group (nil: the app's default\n"
             "/// group). Returns the group the item went to, or nil if the Keychain refused it.\n"
             "private func ilvProbeKeychainAccessGroup(_ group: String?) -> String? {\n"
             "    var query: [String: Any] = [\n"
             "        kSecClass as String: kSecClassGenericPassword,\n"
             "        kSecAttrService as String: \"org.ilvtg.passcode-probe\",\n"
             "        kSecAttrAccount as String: \"probe\",\n"
             "        kSecAttrSynchronizable as String: false\n"
             "    ]\n"
             "    if let group = group {\n"
             "        query[kSecAttrAccessGroup as String] = group\n"
             "    }\n"
             "    SecItemDelete(query as CFDictionary)\n"
             "    var insert = query\n"
             "    insert[kSecValueData as String] = Data([1])\n"
             "    insert[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly\n"
             "    insert[kSecReturnAttributes as String] = true\n"
             "    var result: CFTypeRef?\n"
             "    guard SecItemAdd(insert as CFDictionary, &result) == errSecSuccess else {\n"
             "        return nil\n"
             "    }\n"
             "    SecItemDelete(query as CFDictionary)\n"
             "    if let actual = (result as? [String: Any])?[kSecAttrAccessGroup as String] as? String, !actual.isEmpty {\n"
             "        return actual\n"
             "    }\n"
             "    return group\n"
             "}\n"
             "#endif\n")

    # Sideloading tools re-sign the app, often without the App Group entitlement. Upstream then
    # stops launching before the window is shown ("Error 2" on a hidden window = black screen).
    # The main app does not need a shared container without extensions: fall back to a private
    # directory inside the app sandbox, excluded from iCloud backup.
    f = "submodules/TelegramUI/Sources/AppDelegate.swift"
    t.edit("container-fallback", f,
           "        let maybeAppGroupUrl = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupName)\n",
           "        let maybeAppGroupUrl: URL? = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupName) ?? { () -> URL? in\n"
           "            guard let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {\n"
           "                return nil\n"
           "            }\n"
           "            var url = base.appendingPathComponent(\"ilvtg-container\", isDirectory: true)\n"
           "            guard (try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: nil)) != nil else {\n"
           "                return nil\n"
           "            }\n"
           "            var values = URLResourceValues()\n"
           "            values.isExcludedFromBackup = true\n"
           "            _ = try? url.setResourceValues(values)\n"
           "            return url\n"
           "        }()\n")
    t.edit("visible-launch-error", f,
           "            self.mainWindow?.presentNative(UIAlertController(title: nil, message: \"Error 2\", preferredStyle: .alert))\n",
           "            self.window?.makeKeyAndVisible()\n"
           "            self.mainWindow?.presentNative(UIAlertController(title: nil, message: \"Error 2: no writable data container\", preferredStyle: .alert))\n")


def branding(t: Tree, app: dict):
    name = app["display_name"]
    if not name or "<" in name or "&" in name:
        raise SystemExit("[ilvtg] app.json display_name must be plain text")
    t.edit("display-name", "Telegram/BUILD",
           "    <key>CFBundleDisplayName</key>\n    <string>Telegram</string>\n",
           f"    <key>CFBundleDisplayName</key>\n    <string>{name}</string>\n",
           count=2)
    # The ilvtg version (app.json) for the settings screen; Telegram's own version stays in
    # Info.plist, where the server and the app expect it.
    version = app.get("version", "")
    if not re.fullmatch(r"\d+(\.\d+){0,2}", version):
        raise SystemExit("[ilvtg] app.json version must look like 1.0 or 1.0.1")
    t.write("ilvtg-version", "submodules/SettingsUI/Sources/Ilv/IlvVersion.swift",
            "// ilvtg — generated by ci/prepare.py from app.json.\n\n"
            "/// The ilvtg release version (app.json \"version\").\n"
            f"let ilvVersion = \"{version}\"\n")


def build_tweaks(t: Tree, app: dict):
    # dSYMs are only useful for symbolicating crash reports we never collect.
    t.edit("no-dsym", "build-system/Make/Make.py",
           "                # Generate DSYM files when building.\n"
           "                '--apple_generate_dsym',\n"
           "\n"
           "                # Require DSYM files as build output.\n"
           "                '--output_groups=+dsyms',\n",
           "")
    flags = [
        "build --//Telegram:disableProvisioningProfiles",
        "build --features=ilvtg_unsigned",
        "build --features=disable_legacy_signing",
    ]
    if not app.get("app_extensions", False):
        # Share/notification/widget/Siri extensions: pushes cannot reach a self-built app anyway,
        # and every extension is one more App ID to sign when sideloading.
        flags.append("build --//Telegram:disableExtensions")
        # Without the widget extension there are no widgets to feed: the context that asks iOS
        # for the widget configuration every 10 seconds and writes their data on every chat
        # change is not started.
        t.edit("no-widget-data", "submodules/TelegramUI/Sources/SharedAccountContext.swift",
               "            self.widgetDataContext = WidgetDataContext(basePath: self.basePath, inForeground: self.applicationBindings.applicationInForeground, activeAccounts: self.activeAccountContexts\n"
               "            |> map { _, accounts, _ in\n"
               "                return accounts.map { $0.1.account }\n"
               "            }, presentationData: self.presentationData, appLockContext: self.appLockContext as! AppLockContextImpl)\n",
               "            // ilvtg: no widget extension, so no widget data (edit \"no-widget-data\").\n")
    t.append("bazelrc", ".bazelrc", "\n# ilvtg\n" + "\n".join(flags) + "\n")


def release_1_1(t: Tree):
    # Notifications without push: new messages that arrive while the app is in the background are
    # shown by the app itself, and Background App Refresh wakes it now and then to fetch them.
    t.copy("local-notifications-source", ROOT / "src/TelegramUI/IlvLocalNotifications.swift",
           "submodules/TelegramUI/Sources/Ilv/IlvLocalNotifications.swift")
    t.edit("local-notifications-post", "submodules/TelegramUI/Sources/ApplicationContext.swift",
           "            if let strongSelf = self, let (messages, _, notify, threadData) = messageList.last, let firstMessage = messages.first {\n"
           "                if UIApplication.shared.applicationState == .active {\n",
           "            if let strongSelf = self, UIApplication.shared.applicationState != .active {\n"
           "                IlvLocalNotifications.post(context: strongSelf.context, messageList: messageList.map { item in (item.0.map { EngineMessage($0) }, item.2, item.3) })\n"
           "            }\n"
           "            if let strongSelf = self, let (messages, _, notify, threadData) = messageList.last, let firstMessage = messages.first {\n"
           "                if UIApplication.shared.applicationState == .active {\n")
    t.edit("local-notifications-refresh", "submodules/TelegramUI/Sources/AppDelegate.swift",
           "            let cleanupTaskId = \"\\(baseAppBundleId).cleanup\"\n",
           "            IlvLocalNotifications.install(baseAppBundleId: baseAppBundleId, wakeup: { [weak self] in\n"
           "                guard let self else {\n"
           "                    return\n"
           "                }\n"
           "                let _ = (self.sharedContextPromise.get()\n"
           "                |> take(1)\n"
           "                |> deliverOnMainQueue).start(next: { sharedApplicationContext in\n"
           "                    sharedApplicationContext.wakeupManager.allowBackgroundTimeExtension(timeout: 25.0, extendNow: true)\n"
           "                })\n"
           "            })\n"
           "            let cleanupTaskId = \"\\(baseAppBundleId).cleanup\"\n")

    # Notifications through Bark (1.3): the logged-in accounts ask Telegram to send web pushes to
    # the user's Bark address, at launch and whenever the accounts change (IlvBark).
    t.edit("bark-register", "submodules/TelegramUI/Sources/SharedAccountContext.swift",
           "        let updatedApsToken = self.apsNotificationToken |> distinctUntilChanged(isEqual: { $0 == $1 })\n",
           "        let _ = (self.activeAccountContexts\n"
           "        |> map { contexts -> [Account] in\n"
           "            return contexts.accounts.map { $0.1.account }\n"
           "        }\n"
           "        |> distinctUntilChanged(isEqual: { lhs, rhs in\n"
           "            return lhs.map { $0.id } == rhs.map { $0.id }\n"
           "        })\n"
           "        |> mapToSignal { accounts -> Signal<String?, NoError> in\n"
           "            return IlvBark.apply(accounts: accounts)\n"
           "        }).start()\n"
           "        let updatedApsToken = self.apsNotificationToken |> distinctUntilChanged(isEqual: { $0 == $1 })\n")
    # A tapped Bark notification opens ilvtg:// (the official app also answers to tg://, so with
    # both apps installed tg:// may open the other one), and ilvtg opens the newest unread chat of
    # any logged-in account (IlvBarkOpen).
    t.edit("bark-url-scheme", "Telegram/BUILD",
           "                <string>telegram</string>\n",
           "                <string>telegram</string>\n"
           "                <string>ilvtg</string>\n")
    t.copy("bark-open-source", ROOT / "src/TelegramUI/IlvBarkOpen.swift",
           "submodules/TelegramUI/Sources/Ilv/IlvBarkOpen.swift")
    t.edit("bark-open", "submodules/TelegramUI/Sources/AppDelegate.swift",
           "    private func openUrl(url: URL) {\n",
           "    private func openUrl(url: URL) {\n"
           "        if url.scheme?.lowercased() == \"ilvtg\" {\n"
           "            // ilvtg: a tapped Bark notification (edit \"bark-open\").\n"
           "            let _ = (self.sharedContextPromise.get()\n"
           "            |> take(1)\n"
           "            |> mapToSignal { sharedApplicationContext -> Signal<(AccountRecordId, EnginePeer.Id)?, NoError> in\n"
           "                return sharedApplicationContext.sharedContext.activeAccountContexts\n"
           "                |> take(1)\n"
           "                |> mapToSignal { contexts -> Signal<(AccountRecordId, EnginePeer.Id)?, NoError> in\n"
           "                    let searches = contexts.accounts.map { item -> Signal<(AccountRecordId, EnginePeer.Id, Int32)?, NoError> in\n"
           "                        let accountId = item.0\n"
           "                        return ilvBarkNewestUnread(context: item.1)\n"
           "                        |> map { found -> (AccountRecordId, EnginePeer.Id, Int32)? in\n"
           "                            return found.map { (accountId, $0.0, $0.1) }\n"
           "                        }\n"
           "                    }\n"
           "                    return combineLatest(searches)\n"
           "                    |> take(1)\n"
           "                    |> map { found -> (AccountRecordId, EnginePeer.Id)? in\n"
           "                        return found.compactMap { $0 }.max(by: { lhs, rhs in\n"
           "                            return lhs.2 < rhs.2\n"
           "                        }).map { ($0.0, $0.1) }\n"
           "                    }\n"
           "                }\n"
           "            }\n"
           "            |> deliverOnMainQueue).start(next: { [weak self] found in\n"
           "                if let self, let found {\n"
           "                    self.openChatWhenReady(accountId: found.0, peerId: found.1, threadId: nil, storyId: nil)\n"
           "                }\n"
           "            })\n"
           "            return\n"
           "        }\n")

    # Update check (opt-in) and the media quality defaults, once the main screen is up.
    t.copy("updates-source", ROOT / "src/SettingsUI/IlvUpdates.swift",
           "submodules/SettingsUI/Sources/Ilv/IlvUpdates.swift")
    t.edit("update-check-launch", "submodules/TelegramUI/Sources/AppDelegate.swift",
           "                    ilvAttachAppEffects(to: self.mainWindow.hostView.containerView)\n",
           "                    ilvAttachAppEffects(to: self.mainWindow.hostView.containerView)\n"
           "                    ilvApplyMediaQuality()\n"
           "                    ilvCheckForUpdates(context: context.context, manual: false)\n")

    # Best quality: the gallery starts with HD photos, and videos use the best preset.
    t.edit("hd-photo-default", "submodules/MediaPickerUI/Sources/MediaPickerScreen.swift",
           "        let highQualityPhoto = UserDefaults.standard.bool(forKey: \"TG_photoHighQuality_v0\")\n",
           "        let highQualityPhoto = UserDefaults.standard.bool(forKey: \"TG_photoHighQuality_v0\") || IlvPrivacy.isEnabled(.highQualityMedia)\n")
    t.edit("best-video-default", "submodules/LegacyMediaPickerUI/Sources/LegacyAttachmentMenu.swift",
           "public func defaultVideoPresetForContext(_ context: AccountContext) -> TGMediaVideoConversionPreset {\n",
           "public func defaultVideoPresetForContext(_ context: AccountContext) -> TGMediaVideoConversionPreset {\n"
           "    if IlvPrivacy.isEnabled(.highQualityMedia) {\n"
           "        return TGMediaVideoConversionPresetCompressedVeryHigh\n"
           "    }\n")


# The voice changer of calls: the same pitch shifter as voice messages (IlvVoiceChanger), in C++
# for the audio thread. Inserted into OngoingCallThreadLocalContext.mm before the shared device.
CALL_VOICE_CPP = """\
// ilvtg: voice changer for calls. Private, group and video calls all record through the shared
// call audio device below, so the microphone is pitch-shifted there: after the voice-processing
// unit's echo cancellation, before WebRTC encodes it. The ratio comes from Swift
// (+[SharedCallAudioDevice ilvSetVoicePitchRatio:]); 1 is the real voice. Two read taps sweep a
// ~40 ms delay line at a rate set by the ratio, crossfaded with sin² windows: the pitch moves,
// the tempo stays. No allocations on the audio thread except when the ratio or rate changes.
static std::atomic<float> ilvCallVoicePitchRatio{1.0f};

class IlvCallVoiceChanger {
public:
    // A processed copy of interleaved 16-bit PCM (channel 0 shifted, copied to the others), or
    // nullptr to deliver the input as it is.
    const void *process(const void *audioSamples, size_t frames, size_t bytesPerFrame, size_t channels, uint32_t sampleRate) {
        float ratio = ilvCallVoicePitchRatio.load(std::memory_order_relaxed);
        if (ratio == 1.0f || audioSamples == nullptr || frames == 0 || channels == 0 || bytesPerFrame != channels * sizeof(int16_t) || sampleRate < 8000 || sampleRate > 192000) {
            _ratio = 1.0f;
            return nullptr;
        }
        size_t window = std::max<size_t>(256, (size_t)(sampleRate * 0.04));
        if (ratio != _ratio || window != _window) {
            _ratio = ratio;
            _window = window;
            _delay.assign(window + 4, 0.0f);
            _writeIndex = 0;
            _phase = 0.0f;
        }
        size_t total = frames * channels;
        if (_output.size() < total) {
            _output.resize(total);
        }
        const int16_t *input = (const int16_t *)audioSamples;
        for (size_t frame = 0; frame < frames; frame++) {
            float value = processSample((float)input[frame * channels]);
            value = std::max(-32768.0f, std::min(32767.0f, std::round(value)));
            int16_t sample = (int16_t)value;
            for (size_t channel = 0; channel < channels; channel++) {
                _output[frame * channels + channel] = sample;
            }
        }
        return _output.data();
    }

private:
    float read(float delay) const {
        float capacity = (float)_delay.size();
        float position = (float)_writeIndex - delay;
        while (position < 0.0f) {
            position += capacity;
        }
        size_t index0 = ((size_t)position) % _delay.size();
        size_t index1 = (index0 + 1) % _delay.size();
        float fraction = position - std::floor(position);
        return _delay[index0] * (1.0f - fraction) + _delay[index1] * fraction;
    }

    float processSample(float input) {
        _delay[_writeIndex] = input;
        float window = (float)_window;
        _phase += (1.0f - _ratio) / window;
        if (_phase >= 1.0f) {
            _phase -= 1.0f;
        } else if (_phase < 0.0f) {
            _phase += 1.0f;
        }
        float phase2 = _phase + 0.5f;
        if (phase2 >= 1.0f) {
            phase2 -= 1.0f;
        }
        float gain1 = std::sin((float)M_PI * _phase);
        float gain2 = std::sin((float)M_PI * phase2);
        float output = read(_phase * window) * gain1 * gain1 + read(phase2 * window) * gain2 * gain2;
        _writeIndex++;
        if (_writeIndex >= _delay.size()) {
            _writeIndex = 0;
        }
        return output;
    }

    float _ratio = 1.0f;
    size_t _window = 0;
    std::vector<float> _delay;
    std::vector<int16_t> _output;
    size_t _writeIndex = 0;
    float _phase = 0.0f;
};

"""


def release_1_2(t: Tree):
    # App font: Font.swift's helpers return the font chosen in ilvtg settings (IlvFont), except
    # where a specific design or width is asked for and the monospace helpers used for code.
    t.copy("app-font-source", ROOT / "src/Display/IlvFont.swift", "submodules/Display/Source/IlvFont.swift")
    f = "submodules/Display/Source/Font.swift"
    t.edit("app-font-with", f,
           "        if let cachedFont = self.cache.get(key) {\n"
           "            return cachedFont\n"
           "        }\n",
           "        if let cachedFont = self.cache.get(key) {\n"
           "            return cachedFont\n"
           "        }\n"
           "        if design == .regular, width == .standard, let font = IlvFont.font(size: size, weight: weight.weight, italic: traits.contains(.italic), monospacedDigits: traits.contains(.monospacedNumbers)) {\n"
           "            self.cache.set(font, key: key)\n"
           "            return font\n"
           "        }\n")
    for name, weight, italic in [("regular", ".regular", "false"), ("medium", ".medium", "false"),
                                 ("semibold", ".semibold", "false"), ("bold", ".bold", "false"),
                                 ("light", ".light", "false"), ("semiboldItalic", ".semibold", "true"),
                                 ("mediumItalic", ".medium", "true"), ("italic", ".regular", "true")]:
        signature = f"    public static func {name}(_ size: CGFloat) -> UIFont {{\n"
        t.edit(f"app-font-{name}", f, signature,
               signature +
               f"        if let font = IlvFont.font(size: size, weight: {weight}, italic: {italic}) {{\n"
               "            return font\n"
               "        }\n")

    # Voice changer in calls: the shared call audio device shifts the microphone before handing
    # it to the calls. Swift sets the ratio when a device is created and whenever ilvtg settings
    # change, so a change applies mid-call too.
    f = "submodules/TgVoipWebrtc/Sources/OngoingCallThreadLocalContext.mm"
    t.edit("call-voice-changer", f,
           "class WrappedAudioDeviceModuleIOS : public tgcalls::DefaultWrappedAudioDeviceModule, public webrtc::AudioTransport {\n",
           "#include <algorithm>\n#include <cmath>\n#include <vector>\n\n" + CALL_VOICE_CPP +
           "class WrappedAudioDeviceModuleIOS : public tgcalls::DefaultWrappedAudioDeviceModule, public webrtc::AudioTransport {\n")
    t.edit("call-voice-process", f,
           "        _mixer.forEachTransport([&](webrtc::AudioTransport *transport) {\n"
           "            transport->RecordedDataIsAvailable(\n",
           "        if (const void *ilvSamples = _ilvVoiceChanger.process(audioSamples, nSamples, nBytesPerSample, nChannels, samplesPerSec)) {\n"
           "            audioSamples = ilvSamples;\n"
           "        }\n"
           "        _mixer.forEachTransport([&](webrtc::AudioTransport *transport) {\n"
           "            transport->RecordedDataIsAvailable(\n",
           count=2)
    t.edit("call-voice-state", f,
           "    bool _isStarted = false;\n"
           "    tgcalls_ios::SharedAudioDeviceMixer _mixer;\n"
           "};\n",
           "    bool _isStarted = false;\n"
           "    tgcalls_ios::SharedAudioDeviceMixer _mixer;\n"
           "    IlvCallVoiceChanger _ilvVoiceChanger;\n"
           "};\n")
    t.edit("call-voice-setter", f,
           "+ (void)setReducesOtherAudioDucking:(bool)reduces {\n"
           "    webrtc::tgcalls_ios_adm::SetReducesOtherAudioDucking(reduces);\n"
           "}\n",
           "+ (void)setReducesOtherAudioDucking:(bool)reduces {\n"
           "    webrtc::tgcalls_ios_adm::SetReducesOtherAudioDucking(reduces);\n"
           "}\n"
           "\n"
           "+ (void)ilvSetVoicePitchRatio:(float)ratio {\n"
           "    ilvCallVoicePitchRatio.store((ratio > 0.25f && ratio < 4.0f) ? ratio : 1.0f, std::memory_order_relaxed);\n"
           "}\n")
    t.edit("call-voice-header", "submodules/TgVoipWebrtc/PublicHeaders/TgVoipWebrtc/OngoingCallThreadLocalContext.h",
           "+ (void)setReducesOtherAudioDucking:(bool)reduces;\n",
           "+ (void)setReducesOtherAudioDucking:(bool)reduces;\n"
           "\n"
           "/// ilvtg: the pitch of the microphone in calls (1 is the real voice). Applies at once, mid-call too.\n"
           "+ (void)ilvSetVoicePitchRatio:(float)ratio;\n")
    # Content hidden only in the iOS app ("couldn't be displayed on your device"): Telegram marks
    # channels, bots and messages with per-platform rules for the App Store, and the same content
    # opens in Telegram Desktop and on the web. With the option on, only rules for every platform
    # apply. This is the one check behind peers, messages, media and sensitive-content rules.
    t.edit("ios-restrictions", "submodules/TelegramCore/Sources/Utils/PeerUtils.swift",
           "            let component = String(component)\n"
           "            return component == \"all\" || component == platform || contentSettings.addContentRestrictionReasons.contains(component)\n",
           "            let component = String(component)\n"
           "            if IlvPrivacy.isEnabled(.ignoreIosRestrictions) {\n"
           "                return component == \"all\"\n"
           "            }\n"
           "            return component == \"all\" || component == platform || contentSettings.addContentRestrictionReasons.contains(component)\n")
    # Content Telegram blocks on every platform ("violated Telegram's Terms of Service", "violated
    # local laws (country)", copyright): the stub goes away and the chat loads whatever the server
    # still sends. Peers and messages each read their rules through one function.
    t.edit("all-restrictions-peer", "submodules/TelegramCore/Sources/Utils/PeerUtils.swift",
           "    func restrictionText(platform: String, contentSettings: ContentSettings) -> String? {\n"
           "        var restrictionInfo: PeerAccessRestrictionInfo?\n",
           "    func restrictionText(platform: String, contentSettings: ContentSettings) -> String? {\n"
           "        if IlvPrivacy.isEnabled(.ignoreAllRestrictions) {\n"
           "            return nil\n"
           "        }\n"
           "        var restrictionInfo: PeerAccessRestrictionInfo?\n")
    t.edit("all-restrictions-message", "submodules/PlatformRestrictionMatching/Sources/PlatformRestrictionMatching.swift",
           "    func platformText(platform: String, contentSettings: ContentSettings) -> String? {\n",
           "    func platformText(platform: String, contentSettings: ContentSettings) -> String? {\n"
           "        if IlvPrivacy.isEnabled(.ignoreAllRestrictions) {\n"
           "            return nil\n"
           "        }\n")
    # 18+ media: no blur, no "sensitive content" alert and no age check (all three ask this).
    t.edit("sensitive-content", "submodules/TelegramCore/Sources/Utils/PeerUtils.swift",
           "    func containsSensitiveRule(platform: String, contentSettings: ContentSettings) -> Bool {\n",
           "    func containsSensitiveRule(platform: String, contentSettings: ContentSettings) -> Bool {\n"
           "        if IlvPrivacy.isEnabled(.showSensitiveContent) {\n"
           "            return false\n"
           "        }\n")

    f = "submodules/TelegramVoip/Sources/OngoingCallContext.swift"
    t.edit("call-voice-apply", f,
           "        public static func create(enableSystemMute: Bool, enableMicrophone: Bool) -> AudioDevice? {\n",
           "        public static func create(enableSystemMute: Bool, enableMicrophone: Bool) -> AudioDevice? {\n"
           "            ilvUpdateCallVoice()\n")
    t.append("call-voice-swift", f,
             "\n"
             "// ilvtg: the voice in calls (Settings → ilvtg → Voice & Video Messages). Set before each call\n"
             "// audio device is created and again whenever ilvtg settings change.\n"
             "private let ilvCallVoiceObserver: NSObjectProtocol = NotificationCenter.default.addObserver(forName: Notification.Name(\"ilvtg.settingsChanged\"), object: nil, queue: nil, using: { _ in\n"
             "    SharedCallAudioDevice.ilvSetVoicePitchRatio(IlvVoicePreset.call.pitchRatio ?? 1.0)\n"
             "})\n"
             "\n"
             "func ilvUpdateCallVoice() {\n"
             "    let _ = ilvCallVoiceObserver\n"
             "    SharedCallAudioDevice.ilvSetVoicePitchRatio(IlvVoicePreset.call.pitchRatio ?? 1.0)\n"
             "}\n")


CALL_RECORDER_CPP = """\
#include <AudioToolbox/AudioToolbox.h>
#include <cstring>
#include <mutex>
#include <string>

// ilvtg: call recording (Settings -> ilvtg -> Calls). The playout (everyone else) and the
// microphone (as sent, after the voice changer) are mixed into one mono AAC file. Both audio
// threads hand over their 10 ms chunks under a short lock; ExtAudioFileWriteAsync encodes on its
// own thread. The file is created with the first played chunk and finished when the device that
// started the recording stops.
class IlvCallRecorder {
public:
    static IlvCallRecorder &shared() {
        static IlvCallRecorder instance;
        return instance;
    }

    void start(std::string const &path, bool beep, uintptr_t owner) {
        std::lock_guard<std::mutex> lock(_mutex);
        closeLocked();
        _path = path;
        _beep = beep;
        _owner = owner;
        _active = true;
    }

    void stop(uintptr_t owner) {
        std::lock_guard<std::mutex> lock(_mutex);
        if (owner != _owner) {
            return;
        }
        closeLocked();
        _active = false;
        _owner = 0;
        _path.clear();
    }

    void pushPlayout(const void *samples, size_t frames, size_t bytesPerFrame, size_t channels, uint32_t rate) {
        if (!samples || frames == 0 || channels == 0 || bytesPerFrame != 2 * channels || rate == 0) {
            return;
        }
        std::lock_guard<std::mutex> lock(_mutex);
        if (!_active) {
            return;
        }
        if (!_file && !openLocked(rate)) {
            _active = false;
            return;
        }
        if (rate != _rate) {
            return;
        }
        if (_mix.size() < frames) {
            _mix.resize(frames);
        }
        const int16_t *input = (const int16_t *)samples;
        size_t micCount = std::min(frames, _mic.size());
        for (size_t i = 0; i < frames; i++) {
            int32_t value = 0;
            for (size_t c = 0; c < channels; c++) {
                value += input[i * channels + c];
            }
            value /= (int32_t)channels;
            if (i < micCount) {
                value += _mic[i];
            }
            _mix[i] = (int16_t)std::max(-32768, std::min(32767, value));
        }
        if (micCount > 0) {
            _mic.erase(_mic.begin(), _mic.begin() + micCount);
        }
        AudioBufferList list;
        list.mNumberBuffers = 1;
        list.mBuffers[0].mNumberChannels = 1;
        list.mBuffers[0].mDataByteSize = (UInt32)(frames * 2);
        list.mBuffers[0].mData = _mix.data();
        if (ExtAudioFileWriteAsync(_file, (UInt32)frames, &list) != noErr) {
            closeLocked();
            _active = false;
        }
    }

    void pushMic(const void *samples, size_t frames, size_t bytesPerFrame, size_t channels, uint32_t rate) {
        if (!samples || frames == 0 || channels == 0 || bytesPerFrame != 2 * channels) {
            return;
        }
        std::lock_guard<std::mutex> lock(_mutex);
        if (!_active || !_file || rate != _rate) {
            return;
        }
        const int16_t *input = (const int16_t *)samples;
        for (size_t i = 0; i < frames; i++) {
            int32_t value = 0;
            for (size_t c = 0; c < channels; c++) {
                value += input[i * channels + c];
            }
            _mic.push_back((int16_t)(value / (int32_t)channels));
        }
        // One second at most waits for the playout.
        if (_mic.size() > _rate) {
            _mic.erase(_mic.begin(), _mic.begin() + (_mic.size() - _rate));
        }
    }

    // The outgoing audio with two short beeps when a recording begins (if enabled): the other side
    // hears that the call is recorded. nullptr when there is nothing to add.
    const void *beep(const void *samples, size_t frames, size_t bytesPerFrame, size_t channels, uint32_t rate) {
        if (!samples || frames == 0 || channels == 0 || bytesPerFrame != 2 * channels || rate == 0) {
            return nullptr;
        }
        size_t position = 0;
        {
            std::lock_guard<std::mutex> lock(_mutex);
            if (!_active || !_beep || !_file) {
                return nullptr;
            }
            position = _beepPosition;
            if (position >= (size_t)rate * 6 / 10) {
                _beep = false;
                return nullptr;
            }
            _beepPosition += frames;
        }
        size_t count = frames * channels;
        if (_beepBuffer.size() < count) {
            _beepBuffer.resize(count);
        }
        const int16_t *input = (const int16_t *)samples;
        double beepLength = (double)rate * 0.15;
        for (size_t i = 0; i < frames; i++) {
            double t = (double)(position + i);
            double tone = 0.0;
            if (t < beepLength || (t >= 2.0 * beepLength && t < 3.0 * beepLength)) {
                tone = std::sin(2.0 * M_PI * 1000.0 * t / (double)rate) * 6000.0;
            }
            for (size_t c = 0; c < channels; c++) {
                int32_t value = (int32_t)input[i * channels + c] + (int32_t)tone;
                _beepBuffer[i * channels + c] = (int16_t)std::max(-32768, std::min(32767, value));
            }
        }
        return _beepBuffer.data();
    }

private:
    bool openLocked(uint32_t rate) {
        if (_path.empty()) {
            return false;
        }
        CFURLRef url = CFURLCreateFromFileSystemRepresentation(kCFAllocatorDefault, (const UInt8 *)_path.c_str(), (CFIndex)_path.size(), false);
        if (!url) {
            return false;
        }
        AudioStreamBasicDescription aac;
        memset(&aac, 0, sizeof(aac));
        aac.mSampleRate = rate;
        aac.mFormatID = kAudioFormatMPEG4AAC;
        aac.mChannelsPerFrame = 1;
        ExtAudioFileRef file = nullptr;
        OSStatus status = ExtAudioFileCreateWithURL(url, kAudioFileM4AType, &aac, nullptr, kAudioFileFlags_EraseFile, &file);
        CFRelease(url);
        if (status != noErr || !file) {
            return false;
        }
        UInt32 codec = kAppleSoftwareAudioCodecManufacturer;
        ExtAudioFileSetProperty(file, kExtAudioFileProperty_CodecManufacturer, sizeof(codec), &codec);
        AudioStreamBasicDescription pcm;
        memset(&pcm, 0, sizeof(pcm));
        pcm.mSampleRate = rate;
        pcm.mFormatID = kAudioFormatLinearPCM;
        pcm.mFormatFlags = kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked;
        pcm.mBitsPerChannel = 16;
        pcm.mChannelsPerFrame = 1;
        pcm.mBytesPerFrame = 2;
        pcm.mFramesPerPacket = 1;
        pcm.mBytesPerPacket = 2;
        if (ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat, sizeof(pcm), &pcm) != noErr) {
            ExtAudioFileDispose(file);
            return false;
        }
        ExtAudioFileWriteAsync(file, 0, nullptr);
        _file = file;
        _rate = rate;
        _beepPosition = 0;
        _mic.clear();
        return true;
    }

    void closeLocked() {
        if (_file) {
            ExtAudioFileDispose(_file);
            _file = nullptr;
        }
        _rate = 0;
        _mic.clear();
    }

    std::mutex _mutex;
    std::string _path;
    bool _active = false;
    bool _beep = false;
    uintptr_t _owner = 0;
    size_t _beepPosition = 0;
    ExtAudioFileRef _file = nullptr;
    uint32_t _rate = 0;
    std::vector<int16_t> _mic;
    std::vector<int16_t> _mix;
    std::vector<int16_t> _beepBuffer;
};

"""


# Appended to MediaPickerScreen.swift, where it reaches the gallery's private state: the ways to
# send one picked video as a round video or a voice message (src/MediaPickerUI/IlvPickerConvert.swift).
PICKER_CONVERSIONS = """
// ilvtg (1.3): one picked video sent as a round video or as a voice message, offered by the ⋯ menu,
// by the menu of the send button held down and by that menu in the gallery's editors
// (src/MediaPickerUI/IlvPickerConvert.swift).
extension MediaPickerScreenImpl {
    /// The two ways to send the one picked video or, from an editor, the video on screen when
    /// nothing else is picked. None for photos, spoilers, paid media or more than one item.
    func ilvVideoConversions(galleryItem: TGMediaSelectableItem? = nil, dismissGallery: (() -> Void)? = nil) -> [IlvPickerConversion] {
        guard ilvPickerConversionsAvailable, self.preparedCompletion != nil else {
            return []
        }
        let selected: [Any] = self.interaction?.selectionState?.selectedItems() ?? []
        let candidates: [Any]
        if let galleryItem = galleryItem {
            for case let item as TGMediaSelectableItem in selected where item.uniqueIdentifier != galleryItem.uniqueIdentifier {
                return []
            }
            candidates = [galleryItem]
        } else {
            guard selected.count == 1 else {
                return []
            }
            candidates = selected
        }
        if let editingContext = self.interaction?.editingState {
            for case let item as TGMediaEditableItem in candidates {
                if editingContext.spoiler(for: item) {
                    return []
                }
                if let _ = editingContext.price(for: item) as? Int64 {
                    return []
                }
            }
        }
        var videoAsset: PHAsset?
        for case let item as TGMediaAsset in candidates where item.isVideo {
            videoAsset = item.backingAsset
        }
        guard let asset = videoAsset else {
            return []
        }
        let context = self.context
        let send: (TelegramMediaFile) -> Void = { [weak self] file in
            guard let self, let preparedCompletion = self.preparedCompletion else {
                return
            }
            let message: EnqueueMessage = .message(text: "", attributes: [], inlineStickers: [:], mediaReference: .standalone(media: file), threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])
            preparedCompletion(true, .single([LegacyAssetPickerEnqueueMessage(message: message, uniqueId: nil, isFile: false)]), 1, false, nil, nil, { _ in
                return nil
            }, { [weak self] in
                if let dismissGallery = dismissGallery {
                    dismissGallery()
                } else {
                    self?.dismiss(animated: true)
                }
            })
        }
        let present: (ViewController) -> Void = { [weak self] controller in
            self?.present(controller, in: .window(.root))
        }
        return [true, false].map { round -> IlvPickerConversion in
            return IlvPickerConversion(title: IlvPickerConversion.title(round: round), icon: IlvPickerConversion.icon(round: round), run: {
                ilvConvertPickedVideo(context: context, asset: asset, round: round, present: present, send: send)
            })
        }
    }

    /// The send menu's items for the video on screen in the legacy gallery. `dismiss` closes the
    /// gallery and the attachment menu once the video is sent.
    func ilvGallerySendMenuActions(item: TGMediaSelectableItem, dismiss: @escaping () -> Void) -> [IlvSendMenuAction] {
        return ilvPickerMenuActions(self.ilvVideoConversions(galleryItem: item, dismissGallery: dismiss))
    }

    /// The same for the chat media editor, which knows the video by its photo library identifier.
    func ilvGallerySendMenuActions(uniqueId: String, dismiss: @escaping () -> Void) -> [IlvSendMenuAction] {
        var item: TGMediaSelectableItem?
        let selected: [Any] = self.interaction?.selectionState?.selectedItems() ?? []
        for case let selectedItem as TGMediaSelectableItem in selected where selectedItem.uniqueIdentifier == uniqueId {
            item = selectedItem
        }
        if item == nil, let asset = PHAsset.fetchAssets(withLocalIdentifiers: [uniqueId], options: nil).firstObject {
            item = TGMediaAsset(phAsset: asset)
        }
        guard let galleryItem = item else {
            return []
        }
        return self.ilvGallerySendMenuActions(item: galleryItem, dismiss: dismiss)
    }
}

private func ilvPickerMenuActions(_ conversions: [IlvPickerConversion]) -> [IlvSendMenuAction] {
    return conversions.map { conversion -> IlvSendMenuAction in
        return IlvSendMenuAction(title: conversion.title, systemIcon: conversion.icon, action: conversion.run)
    }
}

extension MediaPickerContext: IlvSendMenuSource {
    func ilvSendMenuActions() -> [IlvSendMenuAction] {
        guard let controller = self.controller else {
            return []
        }
        return ilvPickerMenuActions(controller.ilvVideoConversions())
    }
}
"""


def release_1_3(t: Tree):
    # --- Round videos and voice messages from any video or sound -------------------------------
    # The gallery cannot import the converters, so TelegramUI hands them over through
    # IlvMediaHooks (AccountContext) at launch.
    t.copy("media-hooks-source", ROOT / "src/AccountContext/IlvMediaHooks.swift",
           "submodules/AccountContext/Sources/IlvMediaHooks.swift")
    t.copy("picker-convert-source", ROOT / "src/MediaPickerUI/IlvPickerConvert.swift",
           "submodules/MediaPickerUI/Sources/IlvPickerConvert.swift")
    t.copy("media-convert-source", ROOT / "src/TelegramUI/IlvMediaConvert.swift",
           "submodules/TelegramUI/Sources/Ilv/IlvMediaConvert.swift")
    t.edit("media-hooks-install", "submodules/TelegramUI/Sources/AppDelegate.swift",
           "                    ilvAttachAppEffects(to: self.mainWindow.hostView.containerView)\n",
           "                    ilvAttachAppEffects(to: self.mainWindow.hostView.containerView)\n"
           "                    ilvInstallMediaHooks()\n")
    # The gallery with one video selected: "Send as Round Video" and "Send as Voice Message", worked
    # out by MediaPickerScreenImpl.ilvVideoConversions (appended below), in the ⋯ menu and in the
    # menu of the send button held down. The file goes through the gallery's prepared-messages path,
    # as edited media does.
    f = "submodules/MediaPickerUI/Sources/MediaPickerScreen.swift"
    t.edit("picker-round-video", f,
           "                    if price == nil {\n"
           "                        items.append(.action(ContextMenuActionItem(text: strings.Attachment_SendInHd, icon: { theme in\n",
           "                    if price == nil, !hasSpoilers {\n"
           "                        for ilvConversion in self.ilvVideoConversions() {\n"
           "                            items.append(.action(ContextMenuActionItem(text: ilvConversion.title, icon: { theme in\n"
           "                                return generateTintedImage(image: UIImage(systemName: ilvConversion.icon), color: theme.contextMenu.primaryColor)\n"
           "                            }, action: { _, f in\n"
           "                                f(.default)\n"
           "                                ilvConversion.run()\n"
           "                            })))\n"
           "                        }\n"
           "                    }\n"
           "                    if price == nil {\n"
           "                        items.append(.action(ContextMenuActionItem(text: strings.Attachment_SendInHd, icon: { theme in\n")
    t.append("picker-conversions", f, PICKER_CONVERSIONS)
    t.copy("send-menu-source", ROOT / "src/ChatSendMessageActionUI/IlvSendMenuAction.swift",
           "submodules/ChatSendMessageActionUI/Sources/IlvSendMenuAction.swift")
    t.edit("send-menu-property", "submodules/ChatSendMessageActionUI/Sources/ChatSendMessageActionSheetController.swift",
           "        public let aiRewrite: AIRewrite?\n",
           "        public let aiRewrite: AIRewrite?\n"
           "        /// ilvtg: more ways to send, listed first (IlvSendMenuAction).\n"
           "        public var ilvExtraActions: [IlvSendMenuAction] = []\n")
    t.edit("send-menu-items", "submodules/ChatSendMessageActionUI/Sources/ChatSendMessageContextScreen.swift",
           "            case let.sendMessage(sendMessage):\n"
           "                if !reminders {\n",
           "            case let.sendMessage(sendMessage):\n"
           "                for ilvAction in sendMessage.ilvExtraActions {\n"
           "                    items.append(.action(ContextMenuActionItem(\n"
           "                        id: AnyHashable(\"ilvtg.\" + ilvAction.title),\n"
           "                        text: ilvAction.title,\n"
           "                        icon: { theme in\n"
           "                            return generateTintedImage(image: UIImage(systemName: ilvAction.systemIcon), color: theme.contextMenu.primaryColor)\n"
           "                        }, action: { [weak self] _, _ in\n"
           "                            self?.environment?.controller()?.dismiss()\n"
           "                            ilvAction.action()\n"
           "                        }\n"
           "                    )))\n"
           "                }\n"
           "                if !sendMessage.ilvExtraActions.isEmpty {\n"
           "                    items.append(.separator)\n"
           "                }\n"
           "                if !reminders {\n")
    f = "submodules/AttachmentUI/Sources/AttachmentPanel.swift"
    t.edit("send-menu-params-start", f,
           "                        params: .sendMessage(SendMessageActionSheetControllerParams.SendMessage(\n"
           "                            isScheduledMessages: false,\n"
           "                            mediaPreview: mediaPreview,\n",
           "                        params: .sendMessage(ilvWithSendMenuActions(strongSelf.controller?.mediaPickerContext, SendMessageActionSheetControllerParams.SendMessage(\n"
           "                            isScheduledMessages: false,\n"
           "                            mediaPreview: mediaPreview,\n")
    t.edit("send-menu-params-end", f,
           "                            isMonoforum: strongSelf.presentationInterfaceState.renderedPeer?.peer?.isMonoForum ?? false\n"
           "                        )),\n",
           "                            isMonoforum: strongSelf.presentationInterfaceState.renderedPeer?.peer?.isMonoForum ?? false\n"
           "                        ))),\n")
    # The gallery's editors (the chat media editor and, behind Telegram's kill switch, the legacy
    # gallery): holding their send button offers the same two ways for the video on screen, when
    # nothing else is picked. Both build that menu with makeLegacyMediaPickerSendActionMenuPresenter,
    # which lists the extra actions first; MediaPickerScreen works them out (picker-conversions).
    f = "submodules/LegacyMediaPickerUI/Sources/LegacyPaintStickersContext.swift"
    t.edit("editor-send-menu-param", f,
           "    presentationData: PresentationData? = nil,\n"
           "    presentInGlobalOverlay: ((ViewController) -> Void)? = nil\n"
           ") -> LegacyMediaPickerSendActionMenuPresenter {\n",
           "    presentationData: PresentationData? = nil,\n"
           "    ilvExtraActions: @escaping () -> [IlvSendMenuAction] = { [] },\n"
           "    presentInGlobalOverlay: ((ViewController) -> Void)? = nil\n"
           ") -> LegacyMediaPickerSendActionMenuPresenter {\n")
    t.edit("editor-send-menu-items", f,
           "        var items: [ContextMenuItem] = []\n",
           "        var items: [ContextMenuItem] = []\n"
           "        for ilvAction in ilvExtraActions() {\n"
           "            items.append(.action(ContextMenuActionItem(text: ilvAction.title, icon: { theme in\n"
           "                return generateTintedImage(image: UIImage(systemName: ilvAction.systemIcon), color: theme.contextMenu.primaryColor)\n"
           "            }, action: { _, f in\n"
           "                f(.default)\n"
           "                ilvAction.action()\n"
           "            })))\n"
           "        }\n"
           "        let ilvExtraCount = items.count\n")
    t.edit("editor-send-menu-separator", f,
           "        guard !items.isEmpty else {\n",
           "        if ilvExtraCount > 0 && items.count > ilvExtraCount {\n"
           "            items.insert(.separator, at: ilvExtraCount)\n"
           "        }\n"
           "        guard !items.isEmpty else {\n")
    # The legacy gallery asks for the actions of the item on screen when the button is held.
    f = "submodules/MediaPickerUI/Sources/LegacyMediaPickerGallery.swift"
    t.edit("legacy-gallery-send-menu-param", f,
           "    editCover: @escaping (CGSize, @escaping (UIImage) -> Void) -> Void = { _, _ in }\n"
           ") -> TGModernGalleryController {\n",
           "    editCover: @escaping (CGSize, @escaping (UIImage) -> Void) -> Void = { _, _ in },\n"
           "    ilvSendMenuActions: @escaping (TGMediaSelectableItem, @escaping () -> Void) -> [IlvSendMenuAction] = { _, _ in [] }\n"
           ") -> TGModernGalleryController {\n")
    t.edit("legacy-gallery-send-menu-presenter", f,
           "    let paintStickersContext = LegacyPaintStickersContext(context: context)\n"
           "    paintStickersContext.presentMediaPickerSendActionMenu = makeLegacyMediaPickerSendActionMenuPresenter(context: context, presentationData: presentationData, presentInGlobalOverlay: { [weak legacyController] controller in\n",
           "    let paintStickersContext = LegacyPaintStickersContext(context: context)\n"
           "    // ilvtg: set when the send button is held, for the item on screen.\n"
           "    var ilvCurrentSendMenuActions: [IlvSendMenuAction] = []\n"
           "    paintStickersContext.presentMediaPickerSendActionMenu = makeLegacyMediaPickerSendActionMenuPresenter(context: context, presentationData: presentationData, ilvExtraActions: { ilvCurrentSendMenuActions }, presentInGlobalOverlay: { [weak legacyController] controller in\n")
    t.edit("legacy-gallery-send-menu-actions", f,
           "                    let dismissImpl = { [weak model] in\n"
           "                        model?.dismiss(true, false)\n"
           "                        dismissAll()\n"
           "                    }\n",
           "                    let dismissImpl = { [weak model] in\n"
           "                        model?.dismiss(true, false)\n"
           "                        dismissAll()\n"
           "                    }\n"
           "                    ilvCurrentSendMenuActions = ilvSendMenuActions(item.asset, dismissImpl)\n")
    f = "submodules/MediaPickerUI/Sources/MediaPickerScreen.swift"
    t.edit("legacy-gallery-send-menu-library", f,
           "            }, editCover: { [weak self] dimensions, completion in\n"
           "                self?.controller?.editCover(dimensions, completion)\n"
           "            })\n",
           "            }, editCover: { [weak self] dimensions, completion in\n"
           "                self?.controller?.editCover(dimensions, completion)\n"
           "            }, ilvSendMenuActions: { [weak self] item, dismiss in\n"
           "                return self?.controller?.ilvGallerySendMenuActions(item: item, dismiss: dismiss) ?? []\n"
           "            })\n")
    t.edit("legacy-gallery-send-menu-selection", f,
           "            }, editCover: { _, _ in\n"
           "                \n"
           "            })\n",
           "            }, editCover: { _, _ in\n"
           "                \n"
           "            }, ilvSendMenuActions: { [weak self] item, dismiss in\n"
           "                return self?.controller?.ilvGallerySendMenuActions(item: item, dismiss: dismiss) ?? []\n"
           "            })\n")
    # The chat media editor: MediaPickerScreen hands the provider over in the gallery parameters,
    # which reach the editor's gallery configuration; the editor asks it with the item on screen.
    t.edit("chat-editor-send-menu-callsite", f,
           "            guard let galleryController = context.sharedContext.makeChatMediaGalleryController(context: context, parameters: parameters) else {\n",
           "            parameters.ilvSendMenuActions = { [weak self] uniqueId, dismiss in\n"
           "                return self?.controller?.ilvGallerySendMenuActions(uniqueId: uniqueId, dismiss: dismiss) ?? []\n"
           "            }\n"
           "            guard let galleryController = context.sharedContext.makeChatMediaGalleryController(context: context, parameters: parameters) else {\n")
    t.edit("chat-editor-send-menu-parameters", "submodules/AccountContext/Sources/ChatMediaEditorV2.swift",
           "    public let hasSendMenu: Bool\n",
           "    public let hasSendMenu: Bool\n"
           "    /// ilvtg: more items for the send button's menu, for the item on screen (by its photo\n"
           "    /// library identifier) and what closes the editor once it is sent.\n"
           "    public var ilvSendMenuActions: (String, @escaping () -> Void) -> [IlvSendMenuAction] = { _, _ in [] }\n")
    d = "submodules/TelegramUI/Components/ChatMediaEditorScreen/Sources/"
    t.edit("chat-editor-send-menu-import", d + "ChatMediaEditorScreenTransition.swift",
           "import MediaEditorBottomControls\n",
           "import MediaEditorBottomControls\n"
           "import AccountContext\n")
    t.edit("chat-editor-send-menu-configuration", d + "ChatMediaEditorScreenTransition.swift",
           "    public var hasSendMenu: Bool\n",
           "    public var hasSendMenu: Bool\n"
           "    /// ilvtg: ChatMediaGalleryParameters.ilvSendMenuActions.\n"
           "    public var ilvSendMenuActions: (String, @escaping () -> Void) -> [IlvSendMenuAction] = { _, _ in [] }\n")
    t.edit("chat-editor-send-menu-gallery-var", d + "ChatMediaEditorLegacyGallery.swift",
           "    let gallery = ChatMediaEditorGalleryConfiguration(\n",
           "    var gallery = ChatMediaEditorGalleryConfiguration(\n")
    t.edit("chat-editor-send-menu-gallery-set", d + "ChatMediaEditorLegacyGallery.swift",
           "    let getCaptionPanelView = parameters.getCaptionPanelView\n",
           "    gallery.ilvSendMenuActions = parameters.ilvSendMenuActions\n"
           "\n"
           "    let getCaptionPanelView = parameters.getCaptionPanelView\n")
    t.edit("chat-editor-send-menu-present", d + "ChatMediaEditorScreen.swift",
           "            let presenter = makeLegacyMediaPickerSendActionMenuPresenter(context: self.context, presentInGlobalOverlay: { [weak controller] menuController in\n",
           "            let ilvActions: [IlvSendMenuAction] = controller.gallery?.ilvSendMenuActions(self.pageModel.currentItem.uniqueId, { [weak controller] in\n"
           "                controller?.dismissAfterGallerySend()\n"
           "            }) ?? []\n"
           "            let presenter = makeLegacyMediaPickerSendActionMenuPresenter(context: self.context, ilvExtraActions: { ilvActions }, presentInGlobalOverlay: { [weak controller] menuController in\n")
    # Files: a single audio or video file asks whether to send it as a voice message, a round video
    # or a file. The original handling becomes a local function that "as file" calls.
    f = "submodules/TelegramUI/Sources/ChatControllerOpenAttachmentMenu.swift"
    t.edit("files-convert-start", f,
           "documentTypes: documentTypes, completion: { [weak self] urls in\n"
           "                if let strongSelf = self, !urls.isEmpty {\n"
           "                    var signals: [Signal<ICloudFileDescription?, NoError>] = []\n",
           "documentTypes: documentTypes, completion: { [weak self] urls in\n"
           "                let ilvSendFiles: ([URL]) -> Void = { urls in\n"
           "                if let strongSelf = self, !urls.isEmpty {\n"
           "                    var signals: [Signal<ICloudFileDescription?, NoError>] = []\n")
    t.edit("files-convert-end", f,
           "                    }))\n"
           "                }\n"
           "            }), in: .window(.root))\n"
           "        })\n"
           "    }\n"
           "\n"
           "    func presentMediaPicker(",
           "                    }))\n"
           "                }\n"
           "                }\n"
           "                if let strongSelf = self, !editingMessage, urls.count == 1, strongSelf.ilvOfferConversion(of: urls[0], sendAsFile: {\n"
           "                    ilvSendFiles(urls)\n"
           "                }) {\n"
           "                    return\n"
           "                }\n"
           "                ilvSendFiles(urls)\n"
           "            }), in: .window(.root))\n"
           "        })\n"
           "    }\n"
           "\n"
           "    func presentMediaPicker(")

    # --- New Year mode --------------------------------------------------------------------------
    # Snow: the chat effect views draw IlvChatEffect.shown (src/TelegramUI/IlvChatEffects.swift).
    # The icon: branding/icons/08-new-year.png (alternate_icons), switched from the settings.
    # The garland: a view over TabBarComponent's glass bar, along the top of the tabs.
    d = "submodules/TelegramUI/Components/TabBarComponent/Sources/"
    t.copy("garland-source", ROOT / "src/TabBarComponent/IlvGarland.swift", d + "IlvGarland.swift")
    f = d + "TabBarComponent.swift"
    t.edit("garland-property", f,
           "        private let contextGestureContainerView: ContextControllerSourceView\n",
           "        private let contextGestureContainerView: ContextControllerSourceView\n"
           "        private let ilvGarland = IlvGarlandView()\n")
    t.edit("garland-insert", f,
           "            self.addSubview(self.backgroundContainer)\n",
           "            self.addSubview(self.backgroundContainer)\n"
           "            self.addSubview(self.ilvGarland)\n")
    t.edit("garland-layout", f,
           "            transition.setFrame(view: self.backgroundContainer, frame: CGRect(origin: CGPoint(), size: size))\n"
           "            self.backgroundContainer.update(size: size, isDark: component.theme.overallDarkAppearance, transition: transition)\n",
           "            transition.setFrame(view: self.backgroundContainer, frame: CGRect(origin: CGPoint(), size: size))\n"
           "            self.backgroundContainer.update(size: size, isDark: component.theme.overallDarkAppearance, transition: transition)\n"
           "            let ilvGarlandWidth: CGFloat = component.axis == .horizontal && search?.isActive != true ? tabsSize.width : 0.0\n"
           "            self.ilvGarland.frame = CGRect(x: 0.0, y: 0.0, width: ilvGarlandWidth, height: 20.0)\n"
           "            self.ilvGarland.update(width: ilvGarlandWidth, isDark: component.theme.overallDarkAppearance)\n")

    # --- Streaks ----------------------------------------------------------------------------------
    # A private chat with a person shows a flame and the number of days after the name, drawn by
    # IlvStreakBadge (Display): in the chat list row, in the chat's title and in the profile header
    # (IlvStreaks in TelegramCore has the numbers). A change posts IlvStreaks.didChangeNotification,
    # and the rows and the title lay themselves out again, as they do for presence updates.
    t.copy("streak-badge-source", ROOT / "src/Display/IlvStreakBadge.swift", "submodules/Display/Source/IlvStreakBadge.swift")
    f = "submodules/ChatListUI/Sources/Node/ChatListItem.swift"
    t.edit("streak-title-var", f,
           "            var titleAttributedString: NSAttributedString?\n"
           "            var titleBadgeText: String?\n",
           "            var titleAttributedString: NSAttributedString?\n"
           "            var ilvStreakImage: UIImage?\n"
           "            var titleBadgeText: String?\n")
    t.edit("streak-title", f,
           "                        titleAttributedString = NSAttributedString(string: displayTitle, font: titleFont, textColor: textColor)\n"
           "                    }\n"
           "                case .group:\n",
           "                        titleAttributedString = NSAttributedString(string: displayTitle, font: titleFont, textColor: textColor)\n"
           "                        if case .chatList = item.chatListLocation, case let .user(user) = itemPeer.peer, user.botInfo == nil, user.id != item.context.account.peerId, !user.id.isTelegramNotifications, let ilvStreak = IlvStreaks.shown(postbox: item.context.account.postbox, peerId: user.id, title: displayTitle, topTimestamp: messages.last?.timestamp, topIncoming: messages.last?.flags.contains(.Incoming) ?? false) {\n"
           "                            ilvStreakImage = IlvStreakBadge.image(count: ilvStreak.count, active: ilvStreak.isActiveToday, fontSize: floor(titleFont.pointSize * 0.94), style: item.presentationData.theme.overallDarkAppearance ? .dark : .light, palette: IlvStreakBadge.Palette(rawValue: IlvStreaks.pet(peerId: user.id).color) ?? .classic)\n"
           "                        }\n"
           "                    }\n"
           "                case .group:\n")
    t.edit("streak-title-width", f,
           "            var titleIconsWidth: CGFloat = 0.0\n",
           "            var titleIconsWidth: CGFloat = 0.0\n"
           "            if let ilvStreakImage {\n"
           "                titleIconsWidth += ilvStreakImage.size.width + 4.0\n"
           "            }\n")
    t.edit("streak-view-property", f,
           "    var credibilityIconView: ComponentHostView<Empty>?\n",
           "    var credibilityIconView: ComponentHostView<Empty>?\n"
           "    var ilvStreakView: UIImageView?\n")
    t.edit("streak-view-place", f,
           "                    if let currentStatusIconContent {\n"
           "                        let statusIconView: ComponentHostView<Empty>\n",
           "                    if let ilvStreakImage {\n"
           "                        let ilvStreakView: UIImageView\n"
           "                        let ilvStreakFrame = CGRect(origin: CGPoint(x: nextTitleIconOrigin, y: floorToScreenPixels(titleFrame.maxY - lastLineRect.height * 0.5 - ilvStreakImage.size.height / 2.0)), size: ilvStreakImage.size)\n"
           "                        if let current = strongSelf.ilvStreakView {\n"
           "                            ilvStreakView = current\n"
           "                            transition.updateFrame(view: ilvStreakView, frame: ilvStreakFrame)\n"
           "                        } else {\n"
           "                            ilvStreakView = UIImageView()\n"
           "                            ilvStreakView.isUserInteractionEnabled = false\n"
           "                            strongSelf.ilvStreakView = ilvStreakView\n"
           "                            strongSelf.mainContentContainerNode.view.addSubview(ilvStreakView)\n"
           "                            ilvStreakView.frame = ilvStreakFrame\n"
           "                        }\n"
           "                        ilvStreakView.image = ilvStreakImage\n"
           "                        nextTitleIconOrigin += ilvStreakImage.size.width + 4.0\n"
           "                    } else if let ilvStreakView = strongSelf.ilvStreakView {\n"
           "                        strongSelf.ilvStreakView = nil\n"
           "                        ilvStreakView.removeFromSuperview()\n"
           "                    }\n"
           "\n"
           "                    if let currentStatusIconContent {\n"
           "                        let statusIconView: ComponentHostView<Empty>\n")
    t.edit("streak-observer-property", f,
           "    var layoutParams: (ChatListItem, first: Bool, last: Bool, firstWithHeader: Bool, nextIsPinned: Bool, nextHasActiveRevealControls: Bool, ListViewItemLayoutParams, countersSize: CGFloat)?\n",
           "    var layoutParams: (ChatListItem, first: Bool, last: Bool, firstWithHeader: Bool, nextIsPinned: Bool, nextHasActiveRevealControls: Bool, ListViewItemLayoutParams, countersSize: CGFloat)?\n"
           "    private var ilvStreakObserver: NSObjectProtocol?\n")
    t.edit("streak-observer", f,
           "        self.peerPresenceManager = PeerPresenceStatusManager(update: { [weak self] in\n"
           "            if let strongSelf = self, let layoutParams = strongSelf.layoutParams {\n"
           "                let (_, apply) = strongSelf.asyncLayout()(layoutParams.0, layoutParams.6, layoutParams.1, layoutParams.2, layoutParams.3, layoutParams.4, layoutParams.5)\n"
           "                let _ = apply(false, false)\n"
           "            }\n"
           "        })\n",
           "        self.peerPresenceManager = PeerPresenceStatusManager(update: { [weak self] in\n"
           "            if let strongSelf = self, let layoutParams = strongSelf.layoutParams {\n"
           "                let (_, apply) = strongSelf.asyncLayout()(layoutParams.0, layoutParams.6, layoutParams.1, layoutParams.2, layoutParams.3, layoutParams.4, layoutParams.5)\n"
           "                let _ = apply(false, false)\n"
           "            }\n"
           "        })\n"
           "        self.ilvStreakObserver = NotificationCenter.default.addObserver(forName: IlvStreaks.didChangeNotification, object: nil, queue: .main, using: { [weak self] _ in\n"
           "            if let strongSelf = self, let layoutParams = strongSelf.layoutParams {\n"
           "                let (_, apply) = strongSelf.asyncLayout()(layoutParams.0, layoutParams.6, layoutParams.1, layoutParams.2, layoutParams.3, layoutParams.4, layoutParams.5)\n"
           "                let _ = apply(false, false)\n"
           "            }\n"
           "        })\n")
    t.edit("streak-observer-remove", f,
           "    deinit {\n"
           "        self.cachedDataDisposable.dispose()\n"
           "    }\n",
           "    deinit {\n"
           "        self.cachedDataDisposable.dispose()\n"
           "        if let ilvStreakObserver = self.ilvStreakObserver {\n"
           "            NotificationCenter.default.removeObserver(ilvStreakObserver)\n"
           "        }\n"
           "    }\n")

    # The chat's title: only the flame, where room is short, after the name's icons and before the
    # muted icon.
    f = "submodules/TelegramUI/Components/ChatTitleView/Sources/ChatTitleComponent.swift"
    t.edit("streak-chat-title-property", f,
           "        private var statusIcon: ComponentView<Empty>?\n",
           "        private var statusIcon: ComponentView<Empty>?\n"
           "        private var ilvStreakView: UIImageView?\n"
           "        private var ilvStreakObserver: NSObjectProtocol?\n")
    t.edit("streak-chat-title-observer", f,
           "            self.presenceManager = PeerPresenceStatusManager(update: { [weak self] in\n"
           "                guard let self else {\n"
           "                    return\n"
           "                }\n"
           "                self.state?.updated(transition: .spring(duration: 0.4))\n"
           "            })\n",
           "            self.presenceManager = PeerPresenceStatusManager(update: { [weak self] in\n"
           "                guard let self else {\n"
           "                    return\n"
           "                }\n"
           "                self.state?.updated(transition: .spring(duration: 0.4))\n"
           "            })\n"
           "            self.ilvStreakObserver = NotificationCenter.default.addObserver(forName: IlvStreaks.didChangeNotification, object: nil, queue: .main, using: { [weak self] _ in\n"
           "                self?.state?.updated(transition: .spring(duration: 0.4))\n"
           "            })\n")
    t.edit("streak-chat-title-remove", f,
           "        deinit {\n"
           "            self.agentSettingsDisposable.dispose()\n"
           "        }\n",
           "        deinit {\n"
           "            self.agentSettingsDisposable.dispose()\n"
           "            if let ilvStreakObserver = self.ilvStreakObserver {\n"
           "                NotificationCenter.default.removeObserver(ilvStreakObserver)\n"
           "            }\n"
           "        }\n")
    t.edit("streak-chat-title-width", f,
           "            var titleRightIconsWidth: CGFloat = 0.0\n",
           "            var ilvStreakImage: UIImage?\n"
           "            if case let .peer(ilvPeerView, _, _, _, ilvIsScheduled, _, _, _, _) = component.content, !ilvIsScheduled, let ilvUser = ilvPeerView.peer as? TelegramUser, ilvUser.botInfo == nil, ilvUser.id != component.context.account.peerId, !ilvUser.id.isTelegramNotifications, let ilvStreak = IlvStreaks.info(account: component.context.account, peerId: ilvUser.id) {\n"
           "                ilvStreakImage = IlvStreakBadge.image(count: ilvStreak.count, active: ilvStreak.isActiveToday, fontSize: 15.0, style: component.theme.overallDarkAppearance ? .dark : .light, palette: IlvStreakBadge.Palette(rawValue: IlvStreaks.pet(peerId: ilvUser.id).color) ?? .classic, showsCount: false)\n"
           "            }\n"
           "            var titleRightIconsWidth: CGFloat = 0.0\n"
           "            if let ilvStreakImage {\n"
           "                titleRightIconsWidth += ilvStreakImage.size.width + statusIconsSpacing\n"
           "            }\n")
    t.edit("streak-chat-title-place", f,
           "            if let rightIconSize, let rightIconView = self.rightIcon?.view {\n",
           "            if let ilvStreakImage {\n"
           "                let ilvStreakFrame = CGRect(origin: CGPoint(x: nextRightIconX + statusIconsSpacing, y: floorToScreenPixels(titleFrame.midY - ilvStreakImage.size.height * 0.5)), size: ilvStreakImage.size)\n"
           "                if let ilvStreakView = self.ilvStreakView {\n"
           "                    ilvStreakView.image = ilvStreakImage\n"
           "                    transition.setFrame(view: ilvStreakView, frame: ilvStreakFrame)\n"
           "                } else {\n"
           "                    let ilvStreakView = UIImageView(image: ilvStreakImage)\n"
           "                    ilvStreakView.isUserInteractionEnabled = false\n"
           "                    ilvStreakView.frame = ilvStreakFrame\n"
           "                    self.ilvStreakView = ilvStreakView\n"
           "                    self.contentContainer.addSubview(ilvStreakView)\n"
           "                }\n"
           "                nextRightIconX += statusIconsSpacing + ilvStreakImage.size.width\n"
           "            } else if let ilvStreakView = self.ilvStreakView {\n"
           "                self.ilvStreakView = nil\n"
           "                ilvStreakView.removeFromSuperview()\n"
           "            }\n"
           "\n"
           "            if let rightIconSize, let rightIconView = self.rightIcon?.view {\n")

    # The profile header: the mark after the name's icons, in both the regular and the expanded
    # (over the photo) title.
    f = "submodules/TelegramUI/Components/PeerInfo/PeerInfoScreen/Sources/PeerInfoHeaderNode.swift"
    t.edit("streak-profile-property", f,
           "    let titleStatusIconView: ComponentHostView<Empty>\n",
           "    let titleStatusIconView: ComponentHostView<Empty>\n"
           "    let ilvStreakView = UIImageView()\n"
           "    let ilvExpandedStreakView = UIImageView()\n")
    t.edit("streak-profile-width", f,
           "        if self.navigationRowRightButtonCount > 1 {\n"
           "            titleConstrainedSize.width -= 60.0\n"
           "        }\n",
           "        if self.navigationRowRightButtonCount > 1 {\n"
           "            titleConstrainedSize.width -= 60.0\n"
           "        }\n"
           "        var ilvStreakImages: (regular: UIImage, expanded: UIImage)?\n"
           "        if case let .user(ilvUser) = peer, ilvUser.botInfo == nil, ilvUser.id != self.context.account.peerId, !ilvUser.id.isTelegramNotifications, let ilvStreak = IlvStreaks.info(account: self.context.account, peerId: ilvUser.id), let ilvRegular = IlvStreakBadge.image(count: ilvStreak.count, active: ilvStreak.isActiveToday, fontSize: 22.0, style: presentationData.theme.overallDarkAppearance ? .dark : .light, palette: ilvStreakPalette(ilvUser.id)), let ilvExpanded = IlvStreakBadge.image(count: ilvStreak.count, active: ilvStreak.isActiveToday, fontSize: 22.0, style: .onMedia, palette: ilvStreakPalette(ilvUser.id)) {\n"
           "            ilvStreakImages = (ilvRegular, ilvExpanded)\n"
           "            titleConstrainedSize.width -= ilvRegular.size.width + 4.0\n"
           "        }\n")
    t.edit("streak-profile-place", f,
           "        var titleFrame: CGRect\n",
           "        if let ilvStreakImages {\n"
           "            if self.ilvStreakView.superview == nil {\n"
           "                self.titleNode.stateNode(forKey: TitleNodeStateRegular)?.view.addSubview(self.ilvStreakView)\n"
           "                self.titleNode.stateNode(forKey: TitleNodeStateExpanded)?.view.addSubview(self.ilvExpandedStreakView)\n"
           "            }\n"
           "            if self.ilvStreakView.gestureRecognizers?.isEmpty ?? true {\n"
           "                for ilvView in [self.ilvStreakView, self.ilvExpandedStreakView] {\n"
           "                    ilvView.isUserInteractionEnabled = true\n"
           "                    ilvView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.ilvStreakTapped)))\n"
           "                }\n"
           "            }\n"
           "            self.ilvStreakView.image = ilvStreakImages.regular\n"
           "            self.ilvExpandedStreakView.image = ilvStreakImages.expanded\n"
           "            titleHorizontalOffset -= (ilvStreakImages.regular.size.width + 4.0) / 2.0\n"
           "            transition.updateFrame(view: self.ilvStreakView, frame: CGRect(origin: CGPoint(x: nextIconX + 4.0, y: floor((titleSize.height - ilvStreakImages.regular.size.height) / 2.0)), size: ilvStreakImages.regular.size))\n"
           "            transition.updateFrame(view: self.ilvExpandedStreakView, frame: CGRect(origin: CGPoint(x: nextExpandedIconX + 4.0, y: floor((titleExpandedSize.height - ilvStreakImages.expanded.size.height) / 2.0) + 1.0), size: ilvStreakImages.expanded.size))\n"
           "            nextIconX += 4.0 + ilvStreakImages.regular.size.width\n"
           "            nextExpandedIconX += 4.0 + ilvStreakImages.expanded.size.width\n"
           "        } else if self.ilvStreakView.superview != nil {\n"
           "            self.ilvStreakView.removeFromSuperview()\n"
           "            self.ilvExpandedStreakView.removeFromSuperview()\n"
           "        }\n"
           "        var titleFrame: CGRect\n")

    # The flame's own screen (IlvStreakPet): tapping the flame next to the name in a profile, or
    # "Flame" in the profile's More menu, opens it.
    d = "submodules/TelegramUI/Components/PeerInfo/PeerInfoScreen/Sources/"
    t.copy("streak-pet-source", ROOT / "src/PeerInfoScreen/IlvStreakPet.swift", d + "IlvStreakPet.swift")
    t.edit("streak-pet-callback", f,
           "    var displayEmojiPackTooltip: (() -> Void)?\n",
           "    var displayEmojiPackTooltip: (() -> Void)?\n"
           "    var ilvOpenStreakPet: (() -> Void)?\n")
    t.edit("streak-pet-tap", f,
           "    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {\n"
           "        guard let result = super.hitTest(point, with: event) else {\n",
           "    @objc private func ilvStreakTapped() {\n"
           "        self.ilvOpenStreakPet?()\n"
           "    }\n"
           "\n"
           "    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {\n"
           "        guard let result = super.hitTest(point, with: event) else {\n")
    # The flame sits in the title, which takes no touches of its own: the header hands them to it,
    # as it does for the emoji status.
    t.edit("streak-pet-hit", f,
           "        if !(self.state?.isEditing ?? false) {\n"
           "            switch self.currentCredibilityIcon {\n",
           "        if !(self.state?.isEditing ?? false) {\n"
           "            if self.ilvOpenStreakPet != nil, self.ilvStreakView.superview != nil {\n"
           "                let ilvView = self.isAvatarExpanded ? self.ilvExpandedStreakView : self.ilvStreakView\n"
           "                if ilvView.convert(ilvView.bounds, to: self.view).insetBy(dx: -6.0, dy: -8.0).contains(point) {\n"
           "                    return ilvView\n"
           "                }\n"
           "            }\n"
           "            switch self.currentCredibilityIcon {\n")
    t.edit("streak-pet-open", d + "PeerInfoScreen.swift",
           "        self.headerNode.displaySavedMusic = { [weak self] in\n"
           "            self?.displaySavedMusic()\n"
           "        }\n",
           "        self.headerNode.displaySavedMusic = { [weak self] in\n"
           "            self?.displaySavedMusic()\n"
           "        }\n"
           "        self.headerNode.ilvOpenStreakPet = { [weak self] in\n"
           "            self?.ilvOpenStreakPet()\n"
           "        }\n")
    t.edit("streak-pet-menu", d + "PeerInfoScreenPerformButtonAction.swift",
           "                if case let .user(user) = peer {\n"
           "                    if user.botInfo == nil && strongSelf.data?.encryptionKeyFingerprint == nil && !user.isDeleted {\n",
           "                if case let .user(user) = peer {\n"
           "                    if user.botInfo == nil, user.id != strongSelf.context.account.peerId, IlvStreaks.info(account: strongSelf.context.account, peerId: user.id) != nil {\n"
           "                        items.append(.action(ContextMenuActionItem(text: ilvStreakPetMenuTitle, icon: { theme in\n"
           "                            generateTintedImage(image: UIImage(systemName: \"flame\"), color: theme.contextMenu.primaryColor)\n"
           "                        }, action: { _, f in\n"
           "                            f(.dismissWithoutContent)\n"
           "                            self?.ilvOpenStreakPet()\n"
           "                        })))\n"
           "                    }\n"
           "                    if user.botInfo == nil && strongSelf.data?.encryptionKeyFingerprint == nil && !user.isDeleted {\n")

    # --- Call recording ---------------------------------------------------------------------------
    # IlvCallRecorder (C++, above) in the call audio module: the playout and the microphone as sent
    # are mixed into an AAC file. Each call audio device starts a recording when it is created
    # (if enabled) and finishes it when it stops or goes away.
    f = "submodules/TgVoipWebrtc/Sources/OngoingCallThreadLocalContext.mm"
    t.edit("call-recorder", f,
           "class WrappedAudioDeviceModuleIOS : public tgcalls::DefaultWrappedAudioDeviceModule, public webrtc::AudioTransport {\n",
           CALL_RECORDER_CPP +
           "class WrappedAudioDeviceModuleIOS : public tgcalls::DefaultWrappedAudioDeviceModule, public webrtc::AudioTransport {\n")
    t.edit("call-recorder-mic", f,
           "        if (const void *ilvSamples = _ilvVoiceChanger.process(audioSamples, nSamples, nBytesPerSample, nChannels, samplesPerSec)) {\n"
           "            audioSamples = ilvSamples;\n"
           "        }\n",
           "        if (const void *ilvSamples = _ilvVoiceChanger.process(audioSamples, nSamples, nBytesPerSample, nChannels, samplesPerSec)) {\n"
           "            audioSamples = ilvSamples;\n"
           "        }\n"
           "        if (const void *ilvBeep = IlvCallRecorder::shared().beep(audioSamples, nSamples, nBytesPerSample, nChannels, samplesPerSec)) {\n"
           "            audioSamples = ilvBeep;\n"
           "        }\n"
           "        IlvCallRecorder::shared().pushMic(audioSamples, nSamples, nBytesPerSample, nChannels, samplesPerSec);\n",
           count=2)
    t.edit("call-recorder-playout", f,
           "        return _mixer.needMorePlayData(nSamples, nBytesPerSample, nChannels, samplesPerSec, audioSamples, nSamplesOut, elapsed_time_ms, ntp_time_ms);\n",
           "        int32_t ilvResult = _mixer.needMorePlayData(nSamples, nBytesPerSample, nChannels, samplesPerSec, audioSamples, nSamplesOut, elapsed_time_ms, ntp_time_ms);\n"
           "        IlvCallRecorder::shared().pushPlayout(audioSamples, nSamplesOut, nBytesPerSample, nChannels, samplesPerSec);\n"
           "        return ilvResult;\n")
    t.edit("call-recorder-start", f,
           "+ (void)ilvSetVoicePitchRatio:(float)ratio {\n",
           "- (void)ilvStartRecordingToPath:(NSString * _Nonnull)path beep:(bool)beep {\n"
           "    IlvCallRecorder::shared().start(std::string(path.UTF8String), beep, (uintptr_t)(__bridge void *)self);\n"
           "}\n"
           "\n"
           "+ (void)ilvSetVoicePitchRatio:(float)ratio {\n")
    t.edit("call-recorder-stop", f,
           "- (void)stop {\n"
           "    if (_isStopped) {\n"
           "        return;\n"
           "    }\n"
           "    _isStopped = true;\n",
           "- (void)stop {\n"
           "    IlvCallRecorder::shared().stop((uintptr_t)(__bridge void *)self);\n"
           "    if (_isStopped) {\n"
           "        return;\n"
           "    }\n"
           "    _isStopped = true;\n")
    t.edit("call-recorder-dealloc", f,
           "- (void)dealloc {\n"
           "    if (!_legacyBehavior && _isAudioSessionActive && !_isStopped) {\n",
           "- (void)dealloc {\n"
           "    IlvCallRecorder::shared().stop((uintptr_t)(__bridge void *)self);\n"
           "    if (!_legacyBehavior && _isAudioSessionActive && !_isStopped) {\n")
    t.edit("call-recorder-header", "submodules/TgVoipWebrtc/PublicHeaders/TgVoipWebrtc/OngoingCallThreadLocalContext.h",
           "+ (void)ilvSetVoicePitchRatio:(float)ratio;\n",
           "+ (void)ilvSetVoicePitchRatio:(float)ratio;\n"
           "\n"
           "/// ilvtg: records this device's call (everyone's voice) into an AAC file at `path` until the\n"
           "/// device stops. `beep`: two short beeps tell the other side at the start.\n"
           "- (void)ilvStartRecordingToPath:(NSString * _Nonnull)path beep:(bool)beep;\n")
    f = "submodules/TelegramVoip/Sources/OngoingCallContext.swift"
    t.edit("call-recorder-swift-start", f,
           "        private init(impl: SharedCallAudioDevice) {\n"
           "            self.impl = impl\n",
           "        private init(impl: SharedCallAudioDevice) {\n"
           "            self.impl = impl\n"
           "            ilvStartCallRecording(impl)\n")
    t.append("call-recorder-swift", f,
             "\n"
             "// ilvtg: call recording (Settings → ilvtg → Calls). Every call audio device records its call\n"
             "// into IlvCallRecordings' folder while the option is on.\n"
             "private func ilvStartCallRecording(_ device: SharedCallAudioDevice) {\n"
             "    guard IlvPrivacy.isEnabled(.recordCalls), let url = IlvCallRecordings.newFileURL() else {\n"
             "        return\n"
             "    }\n"
             "    device.ilvStartRecording(toPath: url.path, beep: IlvPrivacy.isEnabled(.recordCallsBeep))\n"
             "}\n")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("source", type=Path)
    parser.add_argument("--no-git-check", action="store_true", help="for an unpacked archive instead of a git checkout")
    parser.add_argument("--dry-run", action="store_true", help="check that every edit matches without writing anything")
    parser.add_argument("--report", action="store_true", help="like --dry-run, but list every mismatch instead of stopping at the first")
    args = parser.parse_args()
    source = args.source.resolve()

    pin = json.loads((ROOT / "upstream.json").read_text(encoding="utf-8"))
    app = json.loads((ROOT / "app.json").read_text(encoding="utf-8"))

    if not args.no_git_check:
        head = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=source, text=True).strip()
        if head != pin["commit"]:
            raise SystemExit(f"[ilvtg] upstream is at {head}, upstream.json pins {pin['commit']}")
    marker = source / ".ilvtg-applied"
    if marker.exists():
        raise SystemExit("[ilvtg] changes are already applied to this tree")

    t = Tree(source, dry_run=args.dry_run, report=args.report)
    privacy_layer(t)
    widget_privacy(t)
    calls_and_accounts(t)
    chat_tweaks(t)
    message_keeping(t)
    media_privacy(t)
    privacy_defaults(t)
    settings_screen(t)
    settings_row(t)
    profile(t)
    location_emulation(t)
    appearance(t)
    fake_passcode(t)
    ayu_features(t)
    battery(t)
    quiet_logs(t)
    extras(t)
    stories_and_locks(t, app)
    chat_ui(t)
    more_features(t)
    spy_features(t)
    release_1_1(t)
    release_1_2(t)
    release_1_3(t)
    custom_icon(t)
    sideload_compat(t)
    branding(t, app)
    build_tweaks(t, app)

    if args.report:
        for error in t.errors:
            print(error)
        print(f"[ilvtg] report: {len(t.applied)} changes match, {len(t.errors)} do not")
        return
    if args.dry_run:
        print(f"[ilvtg] dry run: all {len(t.applied)} changes match, nothing written")
        return
    marker.write_text(pin["commit"] + "\n", encoding="utf-8")
    print(f"[ilvtg] applied {len(t.applied)} changes to {pin['commit']}:")
    for name in t.applied:
        print("  - " + name)


if __name__ == "__main__":
    main()
