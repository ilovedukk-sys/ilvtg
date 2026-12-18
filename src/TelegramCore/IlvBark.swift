// ilvtg — notifications through Bark (1.3). A sideloaded app gets no pushes from Telegram: they
// are signed for the official app. Instead ilvtg asks Telegram to send web pushes
// (account.registerDevice, token type 10) to the user's Bark address, so a notification arrives
// within seconds even while ilvtg is closed.
//
// Privacy: Telegram encrypts every web push for a key that ilvtg makes and throws away at once, so
// nobody can read them, not Bark, not Apple, not ilvtg. Bark ignores the encrypted body and shows
// the fixed text in the address ("ilvtg: New messages"), one notification that each new one
// replaces. Telegram learns the Bark address; Bark (or the user's own Bark server) learns when a
// notification comes, and nothing else.
//
// Copied into submodules/TelegramCore/Sources/Ilv/ by ci/prepare.py. SharedAccountContext calls
// IlvBark.apply for the logged-in accounts at launch and when they change (edit "bark-register"),
// and the settings call it when Bark is switched on or off or its address changes.

import Foundation
import Postbox
import SwiftSignalKit
import MtProtoKit
import CryptoKit
internal import TelegramApi

public enum IlvBark {
    private static let enabledKey = "ilvtg.bark.enabled"
    private static let addressKey = "ilvtg.bark.address"
    /// The token registered with Telegram now, to register the same one again and to remove it.
    private static let tokenKey = "ilvtg.bark.token"
    /// Tokens to remove from Telegram that could not be removed yet (no network, say).
    private static let staleKey = "ilvtg.bark.stale"

    private static let lock = NSLock()
    private static var lastResult: Result?

    /// How the last registration went, for the settings.
    public enum Result: Equatable {
        case registered(accounts: Int)
        case failed(String)
    }

    public static var isEnabled: Bool {
        get {
            return IlvStore.shared.bool(forKey: enabledKey)
        }
        set {
            IlvStore.shared.set(newValue, forKey: enabledKey)
        }
    }

    /// What the user entered: the address the Bark app shows, a self-hosted server's, or the key.
    public static var address: String {
        get {
            return IlvStore.shared.string(forKey: addressKey) ?? ""
        }
        set {
            IlvStore.shared.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: addressKey)
        }
    }

    /// The last registration's outcome, nil while none ran in this launch.
    public static var result: Result? {
        lock.lock()
        defer {
            lock.unlock()
        }
        return lastResult
    }

    private static func setResult(_ value: Result?) {
        lock.lock()
        lastResult = value
        lock.unlock()
    }

    private static func isKey(_ value: String) -> Bool {
        if value.isEmpty || value.count > 100 {
            return false
        }
        return value.unicodeScalars.allSatisfy { scalar in
            return (scalar.value < 128 && CharacterSet.alphanumerics.contains(scalar)) || scalar == "-" || scalar == "_"
        }
    }

    /// "https://api.day.app/KEY" from the address the Bark app shows ("https://api.day.app/KEY/…"),
    /// from a self-hosted server's ("https://bark.example.com/KEY"), or from the key alone. Only
    /// https: Telegram's servers send pushes only there.
    public static func baseURL(_ address: String) -> URL? {
        let trimmed = address.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return nil
        }
        if !trimmed.contains("://") {
            return isKey(trimmed) ? URL(string: "https://api.day.app/" + trimmed) : nil
        }
        guard let components = URLComponents(string: trimmed), components.scheme?.lowercased() == "https", let host = components.host, !host.isEmpty else {
            return nil
        }
        guard let key = components.path.split(separator: "/").first.map(String.init), isKey(key) else {
            return nil
        }
        var base = URLComponents()
        base.scheme = "https"
        base.host = host
        base.port = components.port
        base.path = "/" + key
        return base.url
    }

    private static var isRussian: Bool {
        return (Locale.preferredLanguages.first ?? "").hasPrefix("ru")
    }

    /// Bark's address for one notification: a fixed title and text, one notification that the next
    /// one replaces ("id"), kept out of Bark's history ("isArchive"), and a tap opens ilvtg through its
    /// own URL scheme, which then opens the newest unread chat (IlvBarkOpen in TelegramUI).
    private static func endpoint(base: URL) -> String? {
        let url = base.appendingPathComponent("ilvtg").appendingPathComponent(isRussian ? "Новые сообщения" : "New messages")
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.queryItems = [
            URLQueryItem(name: "group", value: "ilvtg"),
            URLQueryItem(name: "id", value: "ilvtg"),
            URLQueryItem(name: "isArchive", value: "0"),
            URLQueryItem(name: "url", value: "ilvtg://bark")
        ]
        return components.url?.absoluteString
    }

    private static func base64URL(_ data: Data) -> String {
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    /// A web push subscription for Telegram. The key pair exists only so that Telegram encrypts the
    /// pushes: its private half is not kept anywhere, so they cannot be read by anyone.
    private static func makeToken(endpoint: String) -> String? {
        let publicKey = P256.KeyAgreement.PrivateKey().publicKey.x963Representation
        let auth = Data((0 ..< 16).map { _ in UInt8.random(in: 0 ... 255) })
        let object: [String: Any] = [
            "endpoint": endpoint,
            "keys": [
                "p256dh": base64URL(publicKey),
                "auth": base64URL(auth)
            ]
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    private static func endpoint(ofToken token: String) -> String? {
        guard let data = token.data(using: .utf8), let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        return object["endpoint"] as? String
    }

    private static func register(network: Network, token: String) -> Signal<String?, NoError> {
        // no_muted: no silent background pushes, which Bark would show as messages too.
        return network.request(Api.functions.account.registerDevice(flags: 1 << 0, tokenType: 10, token: token, appSandbox: .boolFalse, secret: Buffer(data: Data()), otherUids: []))
        |> map { _ -> String? in
            return nil
        }
        |> `catch` { error -> Signal<String?, NoError> in
            return .single(error.errorDescription)
        }
    }

    private static func unregister(network: Network, token: String) -> Signal<Bool, NoError> {
        return network.request(Api.functions.account.unregisterDevice(tokenType: 10, token: token, otherUids: []))
        |> map { _ -> Bool in
            return true
        }
        |> `catch` { _ -> Signal<Bool, NoError> in
            return .single(false)
        }
    }

    /// Registers the Bark address with Telegram for these accounts (again: Telegram asks clients
    /// to repeat it now and then), or removes the registration when Bark is off or its address
    /// changed. Delivers what went wrong, or nil; the settings read the outcome from `result`.
    public static func apply(accounts: [Account]) -> Signal<String?, NoError> {
        var stale = IlvStore.shared.stringArray(forKey: staleKey) ?? []
        var desired: String?
        if isEnabled, let base = baseURL(address) {
            desired = endpoint(base: base)
        }
        var token = IlvStore.shared.string(forKey: tokenKey)
        if let current = token, desired == nil || endpoint(ofToken: current) != desired {
            if !stale.contains(current) {
                stale.append(current)
            }
            token = nil
            IlvStore.shared.removeObject(forKey: tokenKey)
        }
        IlvStore.shared.set(stale, forKey: staleKey)

        if accounts.isEmpty {
            return .single(nil)
        }

        var removals: [Signal<Void, NoError>] = []
        for staleToken in stale {
            let removal = combineLatest(accounts.map { unregister(network: $0.network, token: staleToken) })
            |> map { results -> Void in
                if !results.contains(false) {
                    var remaining = IlvStore.shared.stringArray(forKey: staleKey) ?? []
                    remaining.removeAll(where: { $0 == staleToken })
                    IlvStore.shared.set(remaining, forKey: staleKey)
                }
                return Void()
            }
            removals.append(removal)
        }
        let removed: Signal<Void, NoError> = removals.isEmpty ? .single(Void()) : (combineLatest(removals) |> map { _ in Void() })

        guard let desiredEndpoint = desired else {
            setResult(nil)
            return removed |> map { _ -> String? in
                return nil
            }
        }
        if token == nil {
            token = makeToken(endpoint: desiredEndpoint)
            if let newToken = token {
                IlvStore.shared.set(newToken, forKey: tokenKey)
            }
        }
        guard let registeredToken = token else {
            let failure = "key"
            setResult(.failed(failure))
            return .single(failure)
        }
        let count = accounts.count
        let registered = combineLatest(accounts.map { register(network: $0.network, token: registeredToken) })
        |> map { results -> String? in
            if let failure = results.compactMap({ $0 }).first {
                setResult(.failed(failure))
                return failure
            }
            setResult(.registered(accounts: count))
            return nil
        }
        return combineLatest(removed, registered)
        |> map { _, failure -> String? in
            return failure
        }
        |> take(1)
    }

    /// Sends a test notification straight to the Bark address, from the phone. Delivers what went
    /// wrong, or nil.
    public static func sendTest(address: String) -> Signal<String?, NoError> {
        guard let base = baseURL(address) else {
            return .single(isRussian ? "неверный адрес" : "invalid address")
        }
        let url = base.appendingPathComponent("ilvtg").appendingPathComponent(isRussian ? "Проверка: уведомления через Bark работают" : "Test: notifications through Bark work")
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return .single(isRussian ? "неверный адрес" : "invalid address")
        }
        components.queryItems = [
            URLQueryItem(name: "group", value: "ilvtg"),
            URLQueryItem(name: "isArchive", value: "0")
        ]
        guard let requestURL = components.url else {
            return .single(isRussian ? "неверный адрес" : "invalid address")
        }
        return Signal { subscriber in
            var request = URLRequest(url: requestURL)
            request.timeoutInterval = 20.0
            request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
            let configuration = URLSessionConfiguration.ephemeral
            let session = URLSession(configuration: configuration)
            let task = session.dataTask(with: request, completionHandler: { data, response, error in
                var failure: String?
                if let error = error {
                    failure = error.localizedDescription
                } else if let response = response as? HTTPURLResponse, response.statusCode != 200 {
                    var message = "HTTP \(response.statusCode)"
                    if let data = data, let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let text = object["message"] as? String, !text.isEmpty {
                        message += ": " + text
                    }
                    failure = message
                }
                subscriber.putNext(failure)
                subscriber.putCompletion()
                session.finishTasksAndInvalidate()
            })
            task.resume()
            return ActionDisposable {
                task.cancel()
            }
        }
    }
}
