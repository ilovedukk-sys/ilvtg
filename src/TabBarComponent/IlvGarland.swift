// ilvtg — the New Year garland along the top of the tab bar (New Year mode, 1.3).
// Copied into submodules/TelegramUI/Components/TabBarComponent/Sources/ by ci/prepare.py.
// TabBarComponent's view lays it over its glass bar (edits "garland-*"). The module has no
// TelegramCore, so the switch is read from UserDefaults, where IlvStore mirrors "ilvtg.newYear",
// and followed through the "ilvtg.newYearChanged" notification.
//
// A wire in swags with colored bulbs. The bulbs twinkle with Core Animation on the GPU, at 15
// frames a second: the tab bar is on screen most of the time, and the twinkle asked a ProMotion
// screen for all of its 120. In Low Power Mode, with Reduce Motion and while the phone is hot they
// glow without twinkling.

import Foundation
import UIKit

final class IlvGarlandView: UIView {
    private static let enabledKey = "ilvtg.newYear"

    private let wireLayer = CAShapeLayer()
    private var bulbLayers: [CALayer] = []
    private var observers: [NSObjectProtocol] = []
    private var configuration: (width: CGFloat, isDark: Bool, enabled: Bool, animated: Bool)?
    private var requestedWidth: CGFloat = 0.0
    private var requestedIsDark = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.isUserInteractionEnabled = false
        self.backgroundColor = .clear
        self.wireLayer.fillColor = nil
        self.wireLayer.lineWidth = 1.5
        self.wireLayer.lineCap = .round
        self.layer.addSublayer(self.wireLayer)

        let names: [Notification.Name] = [
            Notification.Name("ilvtg.newYearChanged"),
            .NSProcessInfoPowerStateDidChange,
            UIAccessibility.reduceMotionStatusDidChangeNotification,
            ProcessInfo.thermalStateDidChangeNotification
        ]
        for name in names {
            self.observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main, using: { [weak self] _ in
                self?.rebuildIfNeeded()
            }))
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        for observer in self.observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        return nil
    }

    /// The garland for a bar `width` points wide; hidden while New Year mode is off.
    func update(width: CGFloat, isDark: Bool) {
        self.requestedWidth = width
        self.requestedIsDark = isDark
        self.rebuildIfNeeded()
    }

    private func rebuildIfNeeded() {
        let enabled = UserDefaults.standard.bool(forKey: IlvGarlandView.enabledKey)
        let isHot = ProcessInfo.processInfo.thermalState == .serious || ProcessInfo.processInfo.thermalState == .critical
        let animated = !ProcessInfo.processInfo.isLowPowerModeEnabled && !UIAccessibility.isReduceMotionEnabled && !isHot
        if let configuration = self.configuration, configuration.width == self.requestedWidth, configuration.isDark == self.requestedIsDark, configuration.enabled == enabled, configuration.animated == animated {
            return
        }
        self.configuration = (self.requestedWidth, self.requestedIsDark, enabled, animated)

        for bulb in self.bulbLayers {
            bulb.removeFromSuperlayer()
        }
        self.bulbLayers.removeAll()
        self.wireLayer.path = nil
        self.isHidden = !enabled

        let width = self.requestedWidth
        guard enabled, width > 80.0 else {
            return
        }

        // Clear of the bar's rounded ends.
        let inset: CGFloat = 24.0
        let span = width - inset * 2.0
        let swagCount = max(2, Int((span / 54.0).rounded()))
        let swagWidth = span / CGFloat(swagCount)
        let top: CGFloat = 2.5
        let sag: CGFloat = 6.0

        let path = UIBezierPath()
        path.move(to: CGPoint(x: inset, y: top))
        for i in 0 ..< swagCount {
            let x0 = inset + CGFloat(i) * swagWidth
            path.addQuadCurve(to: CGPoint(x: x0 + swagWidth, y: top), controlPoint: CGPoint(x: x0 + swagWidth * 0.5, y: top + sag * 2.0))
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.wireLayer.frame = CGRect(x: 0.0, y: 0.0, width: width, height: 20.0)
        self.wireLayer.path = path.cgPath
        self.wireLayer.strokeColor = (self.requestedIsDark ? UIColor(white: 0.62, alpha: 0.9) : UIColor(red: 0.12, green: 0.33, blue: 0.2, alpha: 0.9)).cgColor

        let colors: [UIColor] = [
            UIColor(red: 1.0, green: 0.23, blue: 0.27, alpha: 1.0),
            UIColor(red: 1.0, green: 0.8, blue: 0.2, alpha: 1.0),
            UIColor(red: 0.2, green: 0.85, blue: 0.4, alpha: 1.0),
            UIColor(red: 0.25, green: 0.6, blue: 1.0, alpha: 1.0),
            UIColor(red: 1.0, green: 0.4, blue: 0.75, alpha: 1.0)
        ]
        let bulbSize = CGSize(width: 5.0, height: 7.0)
        let bulbBounds = CGRect(origin: CGPoint(), size: bulbSize)
        let bulbShadow = UIBezierPath(roundedRect: bulbBounds, cornerRadius: bulbSize.width * 0.5).cgPath
        var index = 0
        let now = CACurrentMediaTime()
        for i in 0 ..< swagCount {
            let x0 = inset + CGFloat(i) * swagWidth
            for t: CGFloat in [0.2, 0.5, 0.8] {
                // The point on the swag's curve, the bulb hanging just under it.
                let x = x0 + swagWidth * t
                let y = (1.0 - t) * (1.0 - t) * top + 2.0 * (1.0 - t) * t * (top + sag * 2.0) + t * t * top
                let color = colors[index % colors.count]
                index += 1

                let bulb = CALayer()
                bulb.bounds = bulbBounds
                bulb.position = CGPoint(x: x, y: y + bulbSize.height * 0.5)
                bulb.cornerRadius = bulbSize.width * 0.5
                bulb.backgroundColor = color.cgColor
                bulb.shadowColor = color.cgColor
                bulb.shadowOpacity = 0.9
                bulb.shadowRadius = 3.0
                bulb.shadowOffset = CGSize()
                bulb.shadowPath = bulbShadow
                if animated {
                    let twinkle = CABasicAnimation(keyPath: "opacity")
                    twinkle.fromValue = 1.0
                    twinkle.toValue = 0.3
                    twinkle.duration = Double.random(in: 0.7 ... 1.4)
                    twinkle.autoreverses = true
                    twinkle.repeatCount = .infinity
                    twinkle.beginTime = now - Double.random(in: 0.0 ... 1.4)
                    twinkle.isRemovedOnCompletion = false
                    if #available(iOS 15.0, *) {
                        twinkle.preferredFrameRateRange = CAFrameRateRange(minimum: 10.0, maximum: 15.0, preferred: 15.0)
                    }
                    bulb.add(twinkle, forKey: "twinkle")
                }
                self.layer.addSublayer(bulb)
                self.bulbLayers.append(bulb)
            }
        }
        CATransaction.commit()
    }
}
