// ilvtg — update check, notification permission and media quality defaults used by the ilvtg
// settings and at launch. Copied into submodules/SettingsUI/Sources/Ilv/ by ci/prepare.py.

import Foundation
import UIKit
import UserNotifications
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import PresentationDataUtils

private let ilvReleasesAPI = "https://api.github.com/repos/ilovedukk-sys/ilvtg/releases/latest"
private let ilvReleasesPage = "https://github.com/ilovedukk-sys/ilvtg/releases/latest"
private let ilvLastUpdateCheckKey = "ilvtg.updates.lastCheck"

private func ilvUpdatesT(_ ru: String, _ en: String) -> String {
    return (Locale.preferredLanguages.first ?? "").hasPrefix("ru") ? ru : en
}

/// The system question about notifications, when it was never asked.
func ilvRequestNotificationPermission() {
    let center = UNUserNotificationCenter.current()
    center.getNotificationSettings(completionHandler: { settings in
        if settings.authorizationStatus == .notDetermined {
            center.requestAuthorization(options: [.alert, .sound, .badge], completionHandler: { _, _ in })
        }
    })
}

/// "Best quality": the media picker starts with HD photos and the best video preset. Telegram keeps
/// both choices in UserDefaults; the picker also checks the switch (edits "hd-photo-default" and
/// "best-video-default"). HD is turned back off only when the switch is turned off: at launch an
/// HD choice made in the picker itself stays.
public func ilvApplyMediaQuality(switchChanged: Bool = false) {
    if IlvPrivacy.isEnabled(.highQualityMedia) {
        UserDefaults.standard.set(true, forKey: "TG_photoHighQuality_v0")
        // TGMediaVideoConversionPresetCompressedVeryHigh
        UserDefaults.standard.set(5 as NSNumber, forKey: "TG_preferredVideoPreset_v0")
    } else if switchChanged {
        UserDefaults.standard.set(false, forKey: "TG_photoHighQuality_v0")
    }
}

/// "1.2.3" > "1.2": compares the numbers one by one, a missing number counts as 0.
private func ilvIsNewer(_ candidate: String, than current: String) -> Bool {
    func parts(_ value: String) -> [Int] {
        var value = value
        if value.hasPrefix("v") || value.hasPrefix("V") {
            value.removeFirst()
        }
        return value.split(separator: ".").map { Int($0.prefix(while: { $0.isNumber })) ?? 0 }
    }
    let a = parts(candidate)
    let b = parts(current)
    for i in 0 ..< max(a.count, b.count) {
        let x = i < a.count ? a[i] : 0
        let y = i < b.count ? b[i] : 0
        if x != y {
            return x > y
        }
    }
    return false
}

private enum IlvLatestRelease {
    case found(version: String, page: String)
    case failed
}

private func ilvLatestRelease() -> Signal<IlvLatestRelease, NoError> {
    return Signal { subscriber in
        guard let url = URL(string: ilvReleasesAPI) else {
            subscriber.putNext(.failed)
            subscriber.putCompletion()
            return EmptyDisposable
        }
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20.0)
        request.httpMethod = "GET"
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ilvtg", forHTTPHeaderField: "User-Agent")
        // No cookies, no cache: the request carries nothing but the address.
        let session = URLSession(configuration: .ephemeral)
        let task = session.dataTask(with: request) { data, response, error in
            var result: IlvLatestRelease = .failed
            if error == nil, let response = response as? HTTPURLResponse, response.statusCode == 200, let data = data,
               let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
               let tag = json["tag_name"] as? String, !tag.isEmpty {
                let page = (json["html_url"] as? String) ?? ilvReleasesPage
                result = .found(version: tag, page: page)
            }
            subscriber.putNext(result)
            subscriber.putCompletion()
        }
        task.resume()
        session.finishTasksAndInvalidate()
        return ActionDisposable {
            task.cancel()
        }
    }
}

/// At launch (at most once a day, only with the switch on) or from the settings ("Check now").
public func ilvCheckForUpdates(context: AccountContext, manual: Bool) {
    if !manual {
        guard IlvPrivacy.isEnabled(.checkUpdates) else {
            return
        }
        let now = Date().timeIntervalSince1970
        let last = UserDefaults.standard.double(forKey: ilvLastUpdateCheckKey)
        if now - last < 24.0 * 60.0 * 60.0 && now >= last {
            return
        }
        UserDefaults.standard.set(now, forKey: ilvLastUpdateCheckKey)
    }
    let _ = (ilvLatestRelease()
    |> deliverOnMainQueue).start(next: { result in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        switch result {
        case let .found(version, page):
            if ilvIsNewer(version, than: ilvVersion) {
                let shown = version.hasPrefix("v") ? String(version.dropFirst()) : version
                let alert = textAlertController(context: context, title: ilvUpdatesT("Вышла ilvtg \(shown)", "ilvtg \(shown) is out"), text: ilvUpdatesT("У вас версия \(ilvVersion). Откройте страницу релиза, чтобы скачать новую, или обновите через AltStore/SideStore.", "You have \(ilvVersion). Open the release page to download it, or update in AltStore/SideStore."), actions: [
                    TextAlertAction(type: .genericAction, title: ilvUpdatesT("Позже", "Later"), action: {}),
                    TextAlertAction(type: .defaultAction, title: ilvUpdatesT("Открыть", "Open"), action: {
                        context.sharedContext.applicationBindings.openUrl(page)
                    })
                ])
                context.sharedContext.presentGlobalController(alert, nil)
            } else if manual {
                let alert = textAlertController(context: context, title: nil, text: ilvUpdatesT("У вас последняя версия ilvtg (\(ilvVersion)).", "You have the latest ilvtg (\(ilvVersion))."), actions: [
                    TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})
                ])
                context.sharedContext.presentGlobalController(alert, nil)
            }
        case .failed:
            if manual {
                let alert = textAlertController(context: context, title: nil, text: ilvUpdatesT("Не удалось проверить обновления. Проверьте интернет и попробуйте позже.", "Couldn't check for updates. Check your connection and try again later."), actions: [
                    TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})
                ])
                context.sharedContext.presentGlobalController(alert, nil)
            }
        }
    })
}
