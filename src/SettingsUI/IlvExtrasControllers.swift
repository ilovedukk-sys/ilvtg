// ilvtg — screens for hidden chats, message templates, activity tracking and call recordings,
// built on one simple list: rows with a title and a label, an optional "add" row and a footer.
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
import LocalAuthentication
import AVFoundation
import AVKit

struct IlvSimpleRow: Equatable {
    let id: String
    let title: String
    let label: String
    let selectable: Bool
}

private final class IlvSimpleArguments {
    let select: (IlvSimpleRow) -> Void
    let add: () -> Void

    init(select: @escaping (IlvSimpleRow) -> Void, add: @escaping () -> Void) {
        self.select = select
        self.add = add
    }
}

private enum IlvSimpleEntry: ItemListNodeEntry {
    case header(String)
    case row(Int32, IlvSimpleRow)
    case add(String)
    case footer(String)

    var section: ItemListSectionId {
        return 0
    }

    var stableId: Int32 {
        switch self {
        case .header:
            return 0
        case let .row(index, _):
            return 1 + index
        case .add:
            return 100_000
        case .footer:
            return 100_001
        }
    }

    static func ==(lhs: IlvSimpleEntry, rhs: IlvSimpleEntry) -> Bool {
        switch lhs {
        case let .header(text):
            if case .header(text) = rhs {
                return true
            }
            return false
        case let .row(index, row):
            if case let .row(rhsIndex, rhsRow) = rhs, index == rhsIndex, row == rhsRow {
                return true
            }
            return false
        case let .add(text):
            if case .add(text) = rhs {
                return true
            }
            return false
        case let .footer(text):
            if case .footer(text) = rhs {
                return true
            }
            return false
        }
    }

    static func <(lhs: IlvSimpleEntry, rhs: IlvSimpleEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! IlvSimpleArguments
        switch self {
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .row(_, row):
            var action: (() -> Void)?
            if row.selectable {
                action = {
                    arguments.select(row)
                }
            }
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: row.title, label: row.label, sectionId: self.section, style: .blocks, disclosureStyle: row.selectable ? .arrow : .none, action: action)
        case let .add(text):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: text, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.add()
            })
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        }
    }
}

/// A list screen. `rows` is asked again whenever `reload` is called.
final class IlvSimpleList {
    let controller: ItemListController
    private let reloadPromise: ValuePromise<Int>
    private var version = 0

    init(context: AccountContext, title: String, header: String, footer: String, addTitle: String?, rows: @escaping () -> Signal<[IlvSimpleRow], NoError>, select: @escaping (IlvSimpleRow, IlvSimpleList) -> Void, add: @escaping (IlvSimpleList) -> Void) {
        var selectImpl: ((IlvSimpleRow) -> Void)?
        var addImpl: (() -> Void)?
        let arguments = IlvSimpleArguments(select: { row in
            selectImpl?(row)
        }, add: {
            addImpl?()
        })
        let reloadPromise = ValuePromise<Int>(0, ignoreRepeated: false)
        self.reloadPromise = reloadPromise
        let rowsSignal = reloadPromise.get()
        |> mapToSignal { _ -> Signal<[IlvSimpleRow], NoError> in
            return rows()
        }
        let signal = combineLatest(context.sharedContext.presentationData, rowsSignal)
        |> deliverOnMainQueue
        |> map { presentationData, rows -> (ItemListControllerState, (ItemListNodeState, Any)) in
            var entries: [IlvSimpleEntry] = [.header(header)]
            for (index, row) in rows.prefix(5000).enumerated() {
                entries.append(.row(Int32(index), row))
            }
            if let addTitle = addTitle {
                entries.append(.add(addTitle))
            }
            if !footer.isEmpty {
                entries.append(.footer(footer))
            }
            let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
            let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
            return (controllerState, (listState, arguments))
        }
        self.controller = ItemListController(context: context, state: signal)
        selectImpl = { [weak self] row in
            if let self = self {
                select(row, self)
            }
        }
        addImpl = { [weak self] in
            if let self = self {
                add(self)
            }
        }
        // The list lives as long as its screen.
        objc_setAssociatedObject(self.controller, &ilvSimpleListKey, self, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        self.controller.didAppear = { [weak self] _ in
            self?.reload()
        }
    }

    func reload() {
        self.version += 1
        self.reloadPromise.set(self.version)
    }

    func push(_ controller: ViewController) {
        (self.controller.navigationController as? NavigationController)?.pushViewController(controller)
    }
}

private var ilvSimpleListKey: UInt8 = 0

private func ilvPeerTitles(context: AccountContext, ids: [Int64]) -> Signal<[(Int64, String)], NoError> {
    if ids.isEmpty {
        return .single([])
    }
    return context.engine.data.get(EngineDataMap(ids.map { TelegramEngine.EngineData.Item.Peer.Peer(id: EnginePeer.Id($0)) }))
    |> map { peers -> [(Int64, String)] in
        return ids.map { id -> (Int64, String) in
            if let maybePeer = peers[EnginePeer.Id(id)], let peer = maybePeer {
                return (id, peer.compactDisplayTitle)
            }
            return (id, "ID \(id)")
        }
    }
}

private func ilvActionSheet(context: AccountContext, title: String?, actions: [(String, UIAlertAction.Style, () -> Void)]) {
    let strings = IlvStrings()
    let sheet = UIAlertController(title: title, message: nil, preferredStyle: .actionSheet)
    for (text, style, action) in actions {
        sheet.addAction(UIAlertAction(title: text, style: style, handler: { _ in
            action()
        }))
    }
    sheet.addAction(UIAlertAction(title: strings.cancel, style: .cancel, handler: nil))
    context.sharedContext.applicationBindings.presentNativeController(sheet)
}

private func ilvOpenChat(context: AccountContext, peerId: EnginePeer.Id, list: IlvSimpleList) {
    guard let navigationController = list.controller.navigationController as? NavigationController else {
        return
    }
    let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
    |> deliverOnMainQueue).start(next: { peer in
        guard let peer = peer else {
            return
        }
        context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer)))
    })
}

private func ilvPickPeer(context: AccountContext, title: String, list: IlvSimpleList, completion: @escaping (EnginePeer) -> Void) {
    let selection = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: [.doNotSearchMessages], hasContactSelector: false, title: title))
    selection.peerSelected = { [weak selection] peer, _ in
        selection?.dismiss()
        completion(peer)
    }
    list.push(selection)
}

// MARK: - Hidden chats

/// Face ID / Touch ID / device passcode, then the list.
func ilvOpenHiddenChats(context: AccountContext, push: @escaping (ViewController) -> Void) {
    let strings = IlvStrings()
    let authContext = LAContext()
    var error: NSError?
    let policy: LAPolicy = .deviceOwnerAuthentication
    guard authContext.canEvaluatePolicy(policy, error: &error) else {
        push(ilvHiddenChatsController(context: context))
        return
    }
    authContext.evaluatePolicy(policy, localizedReason: strings.t("Открыть скрытые чаты", "Open hidden chats"), reply: { success, _ in
        DispatchQueue.main.async {
            if success {
                push(ilvHiddenChatsController(context: context))
            }
        }
    })
}

private func ilvHiddenChatsController(context: AccountContext) -> ViewController {
    let strings = IlvStrings()
    let list = IlvSimpleList(context: context, title: strings.t("Скрытые чаты", "Hidden chats"), header: strings.t("СКРЫТЫЕ ЧАТЫ", "HIDDEN CHATS"), footer: strings.t(
        "Скрытые чаты не показываются ни в списке чатов, ни в архиве, ни при пересылке, а звук в них выключается. Открыть их можно только здесь, после Face ID. В поиске Telegram они всё ещё находятся по имени.",
        "Hidden chats don't appear in the chat list, the archive or when forwarding, and they are muted. They open only from here, after Face ID. Telegram's search still finds them by name."
    ), addTitle: strings.t("Скрыть чат…", "Hide a chat…"), rows: {
        return ilvPeerTitles(context: context, ids: IlvHiddenChats.ids)
        |> map { items in
            return items.map { IlvSimpleRow(id: String($0.0), title: $0.1, label: "", selectable: true) }
        }
    }, select: { row, list in
        guard let id = Int64(row.id) else {
            return
        }
        let peerId = EnginePeer.Id(id)
        ilvActionSheet(context: context, title: row.title, actions: [
            (strings.t("Открыть чат", "Open chat"), .default, {
                ilvOpenChat(context: context, peerId: peerId, list: list)
            }),
            (strings.t("Вернуть в список чатов", "Show in the chat list"), .default, {
                IlvHiddenChats.setHidden(peerId, false)
                list.reload()
            })
        ])
    }, add: { list in
        ilvPickPeer(context: context, title: strings.t("Скрыть чат", "Hide a chat"), list: list, completion: { peer in
            IlvHiddenChats.setHidden(peer.id, true)
            let _ = context.engine.peers.updatePeerMuteSetting(peerId: peer.id, threadId: nil, muteInterval: Int32.max).start()
            list.reload()
        })
    })
    return list.controller
}

// MARK: - Templates

func ilvTemplatesController(context: AccountContext) -> ViewController {
    let strings = IlvStrings()
    let list = IlvSimpleList(context: context, title: strings.t("Шаблоны", "Templates"), header: strings.t("ШАБЛОНЫ СООБЩЕНИЙ", "MESSAGE TEMPLATES"), footer: strings.t(
        "Напишите в чате /имя шаблона (например, /адрес) и отправьте — уйдёт сохранённый текст. Нажмите на шаблон, чтобы скопировать или удалить его.",
        "Type /name of a template in a chat (for example /address) and send it — the saved text goes instead. Tap a template to copy or delete it."
    ), addTitle: strings.t("Добавить шаблон…", "Add a template…"), rows: {
        return .single(IlvTemplates.all.map { IlvSimpleRow(id: $0.0, title: "/" + $0.0, label: String($0.1.prefix(40)), selectable: true) })
    }, select: { row, list in
        let text = IlvTemplates.all.first(where: { $0.0 == row.id })?.1 ?? ""
        ilvActionSheet(context: context, title: text, actions: [
            (strings.t("Копировать текст", "Copy text"), .default, {
                UIPasteboard.general.string = text
            }),
            (strings.t("Удалить", "Delete"), .destructive, {
                IlvTemplates.remove(name: row.id)
                list.reload()
            })
        ])
    }, add: { list in
        let alert = UIAlertController(title: strings.t("Новый шаблон", "New template"), message: nil, preferredStyle: .alert)
        alert.addTextField(configurationHandler: { field in
            field.placeholder = strings.t("Имя, например адрес", "Name, e.g. address")
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        })
        alert.addTextField(configurationHandler: { field in
            field.placeholder = strings.t("Текст", "Text")
        })
        alert.addAction(UIAlertAction(title: strings.cancel, style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: strings.save, style: .default, handler: { [weak alert] _ in
            let name = alert?.textFields?.first?.text ?? ""
            let text = alert?.textFields?.last?.text ?? ""
            IlvTemplates.set(name: name, text: text)
            list.reload()
        }))
        context.sharedContext.applicationBindings.presentNativeController(alert)
    })
    return list.controller
}

// MARK: - Activity tracking

func ilvTrackingController(context: AccountContext) -> ViewController {
    let strings = IlvStrings()
    let list = IlvSimpleList(context: context, title: strings.t("Слежка за активностью", "Activity tracking"), header: strings.t("ОТСЛЕЖИВАЕМЫЕ", "TRACKED PEOPLE"), footer: strings.t(
        "Приложение записывает, когда эти люди заходят в сеть и выходят, и может присылать уведомление «В сети». Работает, пока ilvtg запущен (в том числе в фоне, пока iOS его не выгрузила). Надёжнее всего — для контактов и тех, с кем есть недавние чаты; если человек скрыл время захода, Telegram не сообщает его статус.",
        "The app logs when these people come online and go offline, and can show an \"Online\" alert. Works while ilvtg runs (also in the background until iOS suspends it). Most reliable for contacts and recent chats; if someone hides their last seen, Telegram doesn't report their status."
    ), addTitle: strings.t("Добавить человека…", "Add a person…"), rows: {
        return ilvPeerTitles(context: context, ids: IlvTracking.userIds)
        |> map { items in
            return items.map { IlvSimpleRow(id: String($0.0), title: $0.1, label: "", selectable: true) }
        }
    }, select: { row, list in
        guard let id = Int64(row.id) else {
            return
        }
        let peerId = EnginePeer.Id(id)
        ilvActionSheet(context: context, title: row.title, actions: [
            (strings.t("История активности", "Activity history"), .default, {
                list.push(ilvActivityController(context: context, peerId: peerId, title: row.title))
            }),
            (strings.t("Перестать отслеживать", "Stop tracking"), .destructive, {
                IlvTracking.setTracked(peerId, false)
                list.reload()
            })
        ])
    }, add: { list in
        ilvPickPeer(context: context, title: strings.t("Отслеживать", "Track"), list: list, completion: { peer in
            guard case .user = peer else {
                return
            }
            IlvTracking.setTracked(peer.id, true)
            list.reload()
        })
    })
    return list.controller
}

private func ilvActivityController(context: AccountContext, peerId: EnginePeer.Id, title: String) -> ViewController {
    let strings = IlvStrings()
    let dateFormatter = DateFormatter()
    dateFormatter.dateFormat = "d MMM, HH:mm"
    let timeFormatter = DateFormatter()
    timeFormatter.dateFormat = "HH:mm"

    func duration(_ seconds: Int32) -> String {
        if seconds < 60 {
            return strings.t("< 1 мин", "< 1 min")
        }
        let minutes = seconds / 60
        if minutes < 60 {
            return strings.t("\(minutes) мин", "\(minutes) min")
        }
        return strings.t("\(minutes / 60) ч \(minutes % 60) мин", "\(minutes / 60) h \(minutes % 60) min")
    }

    let list = IlvSimpleList(context: context, title: title, header: strings.t("ЗАХОДЫ В СЕТЬ И ПО ЧАСАМ", "SESSIONS AND HOURS"), footer: strings.t("Сначала — сколько раз человек был в сети в каждый час суток, ниже — последние заходы.", "First, how often the person was online in each hour of the day; below, the latest sessions."), addTitle: strings.t("Очистить историю", "Clear history"), rows: {
        return IlvTracking.sessions(peerId)
        |> map { sessions -> [IlvSimpleRow] in
            if sessions.isEmpty {
                return [IlvSimpleRow(id: "empty", title: strings.t("Пока ничего не записано", "Nothing logged yet"), label: "", selectable: false)]
            }
            var rows: [IlvSimpleRow] = []
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone.current
            var hours = [Int](repeating: 0, count: 24)
            for session in sessions {
                hours[calendar.component(.hour, from: Date(timeIntervalSince1970: TimeInterval(session.start)))] += 1
            }
            let maxHour = max(1, hours.max() ?? 1)
            for hour in 0 ..< 24 where hours[hour] > 0 {
                let bar = String(repeating: "▇", count: max(1, Int((Double(hours[hour]) / Double(maxHour) * 10.0).rounded())))
                rows.append(IlvSimpleRow(id: "h\(hour)", title: String(format: "%02d:00  ", hour) + bar, label: "\(hours[hour])", selectable: false))
            }
            for (index, session) in sessions.prefix(200).enumerated() {
                let start = dateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(session.start)))
                let label: String
                if let end = session.end {
                    label = "– " + timeFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(end))) + " · " + duration(end - session.start)
                } else {
                    label = strings.t("в сети сейчас", "online now")
                }
                rows.append(IlvSimpleRow(id: "s\(index)", title: start, label: label, selectable: false))
            }
            return rows
        }
    }, select: { _, _ in
    }, add: { list in
        IlvTracking.clearLog(peerId)
        Queue.mainQueue().after(0.3, {
            list.reload()
        })
    })
    return list.controller
}

// MARK: - Call recordings

private func ilvRecordingTitle(_ url: URL) -> String {
    let parser = DateFormatter()
    parser.locale = Locale(identifier: "en_US_POSIX")
    parser.dateFormat = "'call-'yyyy-MM-dd-HH-mm-ss"
    guard let date = parser.date(from: url.deletingPathExtension().lastPathComponent) else {
        return url.lastPathComponent
    }
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .short
    return formatter.string(from: date)
}

private func ilvRecordingLabel(_ url: URL) -> String {
    let seconds = CMTimeGetSeconds(AVURLAsset(url: url).duration)
    guard seconds.isFinite, seconds > 0.0 else {
        return ""
    }
    let total = Int(seconds.rounded())
    if total >= 3600 {
        return String(format: "%d:%02d:%02d", total / 3600, (total / 60) % 60, total % 60)
    }
    return String(format: "%d:%02d", total / 60, total % 60)
}

func ilvCallRecordingsController(context: AccountContext) -> ViewController {
    let strings = IlvStrings()
    let list = IlvSimpleList(context: context, title: strings.t("Записи звонков", "Call recordings"), header: strings.t("ЗАПИСИ", "RECORDINGS"), footer: strings.t(
        "Записи появляются здесь, когда включена «Запись звонков». Нажмите на запись, чтобы послушать, сохранить, отправить или удалить её. Записи хранятся только на этом телефоне.",
        "Recordings appear here while Record calls is on. Tap one to listen, save, send or delete it. They are kept only on this phone."
    ), addTitle: nil, rows: {
        return Signal { subscriber in
            Queue.concurrentDefaultQueue().async {
                let rows = IlvCallRecordings.all().map { url in
                    return IlvSimpleRow(id: url.lastPathComponent, title: ilvRecordingTitle(url), label: ilvRecordingLabel(url), selectable: true)
                }
                subscriber.putNext(rows)
                subscriber.putCompletion()
            }
            return EmptyDisposable
        }
    }, select: { row, list in
        guard let url = IlvCallRecordings.all().first(where: { $0.lastPathComponent == row.id }) else {
            list.reload()
            return
        }
        ilvActionSheet(context: context, title: row.title, actions: [
            (strings.t("Послушать", "Listen"), .default, {
                let _ = try? AVAudioSession.sharedInstance().setCategory(.playback)
                let player = AVPlayer(url: url)
                let controller = AVPlayerViewController()
                controller.player = player
                context.sharedContext.applicationBindings.presentNativeController(controller)
                player.play()
            }),
            (strings.t("Сохранить или отправить", "Save or send"), .default, {
                context.sharedContext.applicationBindings.presentNativeController(UIActivityViewController(activityItems: [url], applicationActivities: nil))
            }),
            (strings.t("Удалить", "Delete"), .destructive, {
                let _ = try? FileManager.default.removeItem(at: url)
                list.reload()
            })
        ])
    }, add: { _ in
    })
    return list.controller
}
