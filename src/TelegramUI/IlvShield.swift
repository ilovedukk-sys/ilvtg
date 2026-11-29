// ilvtg — the app switcher shows the ilvtg logo instead of the open chat. Installed from the
// AppDelegate (edit "panic-shake").
// Copied into submodules/TelegramUI/Sources/Ilv/ by ci/prepare.py.

import Foundation
import UIKit
import TelegramCore
import AppBundle

final class IlvPrivacyShield {
    static let shared = IlvPrivacyShield()

    private var window: UIWindow?
    private var observers: [NSObjectProtocol] = []

    func install() {
        if !self.observers.isEmpty {
            return
        }
        let center = NotificationCenter.default
        self.observers.append(center.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main, using: { [weak self] _ in
            self?.show()
        }))
        self.observers.append(center.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main, using: { [weak self] _ in
            self?.hide()
        }))
    }

    private func show() {
        guard IlvPrivacy.isEnabled(.appSwitcherShield), self.window == nil else {
            return
        }
        let window: UIWindow
        if #available(iOS 13.0, *), let scene = UIApplication.shared.connectedScenes.first(where: { $0 is UIWindowScene }) as? UIWindowScene {
            window = UIWindow(windowScene: scene)
        } else {
            window = UIWindow(frame: UIScreen.main.bounds)
        }
        window.windowLevel = UIWindow.Level.alert + 100.0
        let controller = UIViewController()
        controller.view.backgroundColor = UIColor(red: 0.07, green: 0.02, blue: 0.035, alpha: 1.0)
        let logo = UIImageView(image: UIImage(bundleImageName: "IlvLogo"))
        logo.contentMode = .scaleAspectFill
        logo.clipsToBounds = true
        logo.layer.cornerRadius = 27.0
        logo.translatesAutoresizingMaskIntoConstraints = false
        controller.view.addSubview(logo)
        NSLayoutConstraint.activate([
            logo.widthAnchor.constraint(equalToConstant: 120.0),
            logo.heightAnchor.constraint(equalToConstant: 120.0),
            logo.centerXAnchor.constraint(equalTo: controller.view.centerXAnchor),
            logo.centerYAnchor.constraint(equalTo: controller.view.centerYAnchor)
        ])
        window.rootViewController = controller
        window.isHidden = false
        self.window = window
    }

    private func hide() {
        self.window?.isHidden = true
        self.window = nil
    }
}
