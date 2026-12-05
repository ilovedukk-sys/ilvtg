// ilvtg — chat effects: snow, rain, cherry petals, autumn leaves, hearts or stars over the chat
// wallpaper and behind the messages (Settings → ilvtg → Appearance → Chat Effects).
// Copied into submodules/TelegramUI/Sources/Ilv/ by ci/prepare.py; ChatControllerNode places the
// node above its wallpaper (edits "chat-effects-*").
//
// The particles are a CAEmitterLayer, drawn by Core Animation on the GPU. The effect stays off in
// Low Power Mode and with Reduce Motion, and outside the regular chat screen.

import Foundation
import UIKit
import AsyncDisplayKit
import Display
import TelegramCore

final class IlvChatEffectNode: ASDisplayNode {
    private var emitterLayer: CAEmitterLayer?
    private var currentEffect: IlvChatEffect = .off
    private var currentSize = CGSize()
    private var isVisibleHere = false
    private var observers: [NSObjectProtocol] = []

    override init() {
        super.init()
        self.isUserInteractionEnabled = false
    }

    deinit {
        for observer in self.observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    override func didLoad() {
        super.didLoad()
        self.view.isUserInteractionEnabled = false
        let names: [Notification.Name] = [
            .NSProcessInfoPowerStateDidChange,
            UIAccessibility.reduceMotionStatusDidChangeNotification
        ]
        for name in names {
            self.observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main, using: { [weak self] _ in
                self?.refresh()
            }))
        }
    }

    /// The choice is read again whenever the chat comes back on screen, so a change in the
    /// settings shows up without reopening the chat.
    override func didEnterHierarchy() {
        super.didEnterHierarchy()
        self.refresh()
    }

    func update(size: CGSize, isVisible: Bool) {
        self.currentSize = size
        self.isVisibleHere = isVisible
        self.refresh()
    }

    private func refresh() {
        var effect = IlvChatEffect.current
        if !self.isVisibleHere || self.currentSize.width < 1.0 || self.currentSize.height < 1.0 || ProcessInfo.processInfo.isLowPowerModeEnabled || UIAccessibility.isReduceMotionEnabled {
            effect = .off
        }
        if effect == self.currentEffect {
            if let emitterLayer = self.emitterLayer {
                ilvLayoutEmitter(emitterLayer, effect: effect, size: self.currentSize)
            }
            return
        }
        self.currentEffect = effect
        self.emitterLayer?.removeFromSuperlayer()
        self.emitterLayer = nil

        let cells = ilvEmitterCells(effect, width: self.currentSize.width)
        if cells.isEmpty {
            return
        }
        let emitterLayer = CAEmitterLayer()
        emitterLayer.emitterCells = cells
        ilvLayoutEmitter(emitterLayer, effect: effect, size: self.currentSize)
        self.layer.addSublayer(emitterLayer)
        self.emitterLayer = emitterLayer
    }
}

private func ilvLayoutEmitter(_ layer: CAEmitterLayer, effect: IlvChatEffect, size: CGSize) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.frame = CGRect(origin: CGPoint(), size: size)
    switch effect {
    case .off:
        break
    case .snow, .rain, .petals, .leaves:
        // A line just above the top edge, a bit wider than the screen so that sideways drift
        // also fills the edges.
        layer.emitterShape = .line
        layer.emitterPosition = CGPoint(x: size.width / 2.0, y: -16.0)
        layer.emitterSize = CGSize(width: size.width * 1.2, height: 1.0)
    case .hearts:
        layer.emitterShape = .line
        layer.emitterPosition = CGPoint(x: size.width / 2.0, y: size.height + 16.0)
        layer.emitterSize = CGSize(width: size.width, height: 1.0)
    case .stars:
        layer.emitterShape = .rectangle
        layer.emitterMode = .surface
        layer.emitterPosition = CGPoint(x: size.width / 2.0, y: size.height / 2.0)
        layer.emitterSize = size
    }
    CATransaction.commit()
}

private func ilvEmitterCells(_ effect: IlvChatEffect, width: CGFloat) -> [CAEmitterCell] {
    // Particle counts follow the screen width (390 pt is a regular iPhone).
    let density = Float(max(0.5, min(3.0, width / 390.0)))

    func cell(_ image: UIImage?) -> CAEmitterCell {
        let result = CAEmitterCell()
        result.contents = image?.cgImage
        result.contentsScale = image?.scale ?? 1.0
        return result
    }

    switch effect {
    case .off:
        return []
    case .snow:
        let flake = cell(IlvEffectImages.snowflake)
        flake.birthRate = 7.0 * density
        flake.lifetime = 30.0
        flake.velocity = 34.0
        flake.velocityRange = 16.0
        flake.yAcceleration = 3.0
        flake.emissionLongitude = .pi / 2.0
        flake.emissionRange = .pi / 7.0
        flake.scale = 0.7
        flake.scaleRange = 0.45
        flake.alphaRange = 0.35
        flake.spinRange = 0.6
        return [flake]
    case .rain:
        let drop = cell(IlvEffectImages.raindrop)
        drop.birthRate = 38.0 * density
        drop.lifetime = 3.0
        drop.velocity = 520.0
        drop.velocityRange = 120.0
        drop.yAcceleration = 160.0
        drop.emissionLongitude = .pi / 2.0
        drop.emissionRange = 0.0
        drop.scale = 1.0
        drop.scaleRange = 0.3
        drop.alphaRange = 0.3
        return [drop]
    case .petals:
        let petal = cell(IlvEffectImages.emoji("🌸"))
        petal.birthRate = 2.4 * density
        petal.lifetime = 32.0
        petal.velocity = 32.0
        petal.velocityRange = 14.0
        petal.yAcceleration = 5.0
        petal.xAcceleration = 4.0
        petal.emissionLongitude = .pi / 2.0
        petal.emissionRange = .pi / 6.0
        petal.scale = 0.55
        petal.scaleRange = 0.25
        petal.spin = 0.5
        petal.spinRange = 1.6
        return [petal]
    case .leaves:
        var cells: [CAEmitterCell] = []
        for emoji in ["🍂", "🍁"] {
            let leaf = cell(IlvEffectImages.emoji(emoji))
            leaf.birthRate = 1.2 * density
            leaf.lifetime = 30.0
            leaf.velocity = 38.0
            leaf.velocityRange = 18.0
            leaf.yAcceleration = 6.0
            leaf.xAcceleration = -3.0
            leaf.emissionLongitude = .pi / 2.0
            leaf.emissionRange = .pi / 5.0
            leaf.scale = 0.6
            leaf.scaleRange = 0.25
            leaf.spin = -0.4
            leaf.spinRange = 1.8
            cells.append(leaf)
        }
        return cells
    case .hearts:
        let heart = cell(IlvEffectImages.emoji("❤️"))
        heart.birthRate = 1.6 * density
        heart.lifetime = 22.0
        heart.velocity = 46.0
        heart.velocityRange = 20.0
        heart.yAcceleration = -4.0
        heart.emissionLongitude = -CGFloat.pi / 2.0
        heart.emissionRange = .pi / 8.0
        heart.scale = 0.45
        heart.scaleRange = 0.2
        heart.alphaSpeed = -0.045
        heart.spinRange = 0.5
        return [heart]
    case .stars:
        let star = cell(IlvEffectImages.sparkle)
        star.birthRate = 5.0 * density
        star.lifetime = 2.6
        star.lifetimeRange = 1.0
        star.velocity = 0.0
        star.scale = 0.55
        star.scaleRange = 0.35
        star.scaleSpeed = -0.12
        star.alphaSpeed = -0.38
        star.spinRange = 0.4
        return [star]
    }
}

/// Particle images, drawn once.
private enum IlvEffectImages {
    static let snowflake: UIImage? = {
        let size = CGSize(width: 14.0, height: 14.0)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            let colors = [
                UIColor(white: 1.0, alpha: 1.0).cgColor,
                UIColor(white: 1.0, alpha: 0.85).cgColor,
                // A faint blue-grey rim keeps the flakes visible on light wallpapers.
                UIColor(red: 0.72, green: 0.80, blue: 0.90, alpha: 0.45).cgColor,
                UIColor(red: 0.72, green: 0.80, blue: 0.90, alpha: 0.0).cgColor
            ] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.45, 0.75, 1.0]) else {
                return
            }
            let center = CGPoint(x: size.width / 2.0, y: size.height / 2.0)
            context.cgContext.drawRadialGradient(gradient, startCenter: center, startRadius: 0.0, endCenter: center, endRadius: size.width / 2.0, options: [])
        }
        return image
    }()

    static let raindrop: UIImage? = {
        let size = CGSize(width: 2.0, height: 22.0)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            let colors = [
                UIColor(red: 0.62, green: 0.72, blue: 0.85, alpha: 0.0).cgColor,
                UIColor(red: 0.62, green: 0.72, blue: 0.85, alpha: 0.75).cgColor
            ] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 1.0]) else {
                return
            }
            let path = UIBezierPath(roundedRect: CGRect(origin: CGPoint(), size: size), cornerRadius: 1.0)
            context.cgContext.addPath(path.cgPath)
            context.cgContext.clip()
            context.cgContext.drawLinearGradient(gradient, start: CGPoint(x: 1.0, y: 0.0), end: CGPoint(x: 1.0, y: size.height), options: [])
        }
        return image
    }()

    static let sparkle: UIImage? = {
        let size = CGSize(width: 18.0, height: 18.0)
        let image = UIGraphicsImageRenderer(size: size).image { context in
            // A four-pointed star with a soft glow.
            let center = CGPoint(x: size.width / 2.0, y: size.height / 2.0)
            let outer = size.width / 2.0
            let inner = outer * 0.22
            let path = UIBezierPath()
            for i in 0 ..< 8 {
                let angle = CGFloat(i) * .pi / 4.0 - .pi / 2.0
                let radius = i % 2 == 0 ? outer : inner
                let point = CGPoint(x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius)
                if i == 0 {
                    path.move(to: point)
                } else {
                    path.addLine(to: point)
                }
            }
            path.close()
            context.cgContext.setShadow(offset: CGSize(), blur: 3.0, color: UIColor(red: 1.0, green: 0.92, blue: 0.6, alpha: 0.9).cgColor)
            UIColor(red: 1.0, green: 0.97, blue: 0.85, alpha: 1.0).setFill()
            path.fill()
        }
        return image
    }()

    private static var emojiCache: [String: UIImage] = [:]

    static func emoji(_ emoji: String) -> UIImage? {
        if let cached = emojiCache[emoji] {
            return cached
        }
        let side: CGFloat = 32.0
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            let string = NSAttributedString(string: emoji, attributes: [.font: UIFont.systemFont(ofSize: side * 0.78)])
            let bounds = string.size()
            string.draw(at: CGPoint(x: (side - bounds.width) / 2.0, y: (side - bounds.height) / 2.0))
        }
        emojiCache[emoji] = image
        return image
    }
}
