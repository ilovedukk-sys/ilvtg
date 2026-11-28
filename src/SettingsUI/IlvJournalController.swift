// ilvtg — the journal of kept deleted messages: every message the other side deleted that this
// device kept, newest first, with a search. Tapping one opens the chat at that message.
// Copied into submodules/SettingsUI/Sources/Ilv/ by ci/prepare.py.

import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext

private final class IlvJournalArguments {
    let updateQuery: (String) -> Void
    let open: (EngineMessage) -> Void

    init(updateQuery: @escaping (String) -> Void, open: @escaping (EngineMessage) -> Void) {
        self.updateQuery = updateQuery
        self.open = open
    }
}

private enum IlvJournalSection: Int32 {
    case search
    case messages
}

private struct IlvJournalItem: Equatable {
    let message: EngineMessage
    let title: String
    let text: String

    static func ==(lhs: IlvJournalItem, rhs: IlvJournalItem) -> Bool {
        return lhs.message.id == rhs.message.id && lhs.title == rhs.title && lhs.text == rhs.text
    }
}

private enum IlvJournalEntry: ItemListNodeEntry {
    case search(String, String)
    case empty(String)
    case message(Int32, IlvJournalItem)

    var section: ItemListSectionId {
        switch self {
        case .search:
            return IlvJournalSection.search.rawValue
        case .empty, .message:
            return IlvJournalSection.messages.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .search:
            return 0
        case .empty:
            return 1
        case let .message(index, _):
            return 2 + index
        }
    }

    static func ==(lhs: IlvJournalEntry, rhs: IlvJournalEntry) -> Bool {
        switch lhs {
        case let .search(lhsQuery, lhsPlaceholder):
            if case let .search(rhsQuery, rhsPlaceholder) = rhs, lhsQuery == rhsQuery, lhsPlaceholder == rhsPlaceholder {
                return true
            }
            return false
        case let .empty(lhsText):
            if case let .empty(rhsText) = rhs, lhsText == rhsText {
                return true
            }
            return false
        case let .message(lhsIndex, lhsItem):
            if case let .message(rhsIndex, rhsItem) = rhs, lhsIndex == rhsIndex, lhsItem == rhsItem {
                return true
            }
            return false
        }
    }

    static func <(lhs: IlvJournalEntry, rhs: IlvJournalEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! IlvJournalArguments
        switch self {
        case let .search(query, placeholder):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(), text: query, placeholder: placeholder, type: .regular(capitalization: false, autocorrection: false), clearType: .always, sectionId: self.section, textUpdated: { value in
                arguments.updateQuery(value)
            }, action: {})
        case let .empty(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .message(_, item):
            return ItemListTextWithLabelItem(presentationData: presentationData, label: item.title, text: item.text, style: .blocks, enabledEntityTypes: [], multiline: true, sectionId: self.section, action: {
                arguments.open(item.message)
            })
        }
    }
}

private func ilvJournalDescription(_ message: EngineMessage, strings: IlvStrings) -> String {
    var parts: [String] = []
    for media in message.media {
        if media is TelegramMediaImage {
            parts.append(strings.t("Фото", "Photo"))
        } else if let file = media as? TelegramMediaFile {
            if file.isVoice {
                parts.append(strings.t("Голосовое", "Voice message"))
            } else if file.isInstantVideo {
                parts.append(strings.t("Кружок", "Video message"))
            } else if file.isSticker || file.isAnimatedSticker || file.isVideoSticker {
                parts.append(strings.t("Стикер", "Sticker"))
            } else if file.isAnimated {
                parts.append("GIF")
            } else if file.isVideo {
                parts.append(strings.t("Видео", "Video"))
            } else {
                parts.append(strings.t("Файл", "File"))
            }
        }
    }
    if !message.text.isEmpty {
        parts.append(message.text)
    }
    return parts.isEmpty ? strings.t("Сообщение", "Message") : parts.joined(separator: " · ")
}

func ilvDeletedJournalController(context: AccountContext) -> ViewController {
    let strings = IlvStrings()
    let queryPromise = ValuePromise("", ignoreRepeated: true)
    var openImpl: ((EngineMessage) -> Void)?

    let arguments = IlvJournalArguments(updateQuery: { value in
        queryPromise.set(value)
    }, open: { message in
        openImpl?(message)
    })

    let formatter = DateFormatter()
    formatter.dateStyle = .short
    formatter.timeStyle = .short

    let items: Signal<[IlvJournalItem], NoError> = ilvDeletedMessagesJournal(account: context.account)
    |> map { messages -> [IlvJournalItem] in
        return messages.map { message -> IlvJournalItem in
            var chat = ""
            if let peer = message.peers[message.id.peerId] {
                chat = EnginePeer(peer).compactDisplayTitle
            }
            var title = chat
            if let author = message.author, author.id != message.id.peerId {
                title = chat.isEmpty ? author.compactDisplayTitle : chat + " — " + author.compactDisplayTitle
            }
            let date = formatter.string(from: Date(timeIntervalSince1970: TimeInterval(message.timestamp)))
            title = title.isEmpty ? date : title + " · " + date
            return IlvJournalItem(message: message, title: title, text: ilvJournalDescription(message, strings: strings))
        }
    }

    let signal = combineLatest(context.sharedContext.presentationData, items, queryPromise.get())
    |> deliverOnMainQueue
    |> map { presentationData, items, query -> (ItemListControllerState, (ItemListNodeState, Any)) in
        var entries: [IlvJournalEntry] = [.search(query, strings.t("Поиск", "Search"))]
        let normalized = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = normalized.isEmpty ? items : items.filter { $0.text.lowercased().contains(normalized) || $0.title.lowercased().contains(normalized) }
        if filtered.isEmpty {
            entries.append(.empty(items.isEmpty ? strings.t("Удалённых сообщений пока нет. Здесь появятся сообщения, которые собеседники удалили, пока включено «Сохранять удалённые».", "No deleted messages yet. Messages others delete while \"Keep deleted messages\" is on appear here.") : strings.t("Ничего не найдено", "Nothing found")))
        }
        for (index, item) in filtered.prefix(500).enumerated() {
            entries.append(.message(Int32(index), item))
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.t("Журнал удалённых", "Deleted messages")), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    openImpl = { [weak controller] message in
        guard let navigationController = controller?.navigationController as? NavigationController else {
            return
        }
        let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: message.id.peerId))
        |> deliverOnMainQueue).start(next: { peer in
            guard let peer = peer else {
                return
            }
            context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer), subject: .message(id: .id(message.id), highlight: ChatControllerSubject.MessageHighlight(quote: nil), timecode: nil, setupReply: false)))
        })
    }
    return controller
}
