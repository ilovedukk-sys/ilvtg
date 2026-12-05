// ilvtg — chat effects: snow, rain, cherry petals, autumn leaves, hearts, stars, confetti or
// fireflies (Settings → ilvtg → Appearance → Chat Effects).
// Copied into submodules/TelegramUI/Sources/Ilv/ by ci/prepare.py. ChatControllerNode places
// IlvChatEffectNode above its wallpaper, behind the messages (edits "chat-effects-*"). With "Over
// the whole app" on, AppDelegate's IlvAppEffectView draws the effect over the whole window
// instead (edit "app-effects-attach").
//
// The particles are a CAEmitterLayer, drawn by Core Animation on the GPU. The effect stays off in
// Low Power Mode and with Reduce Motion. It starts already in full swing: a second emitter scatters
// the first particles over the whole screen at once, instead of waiting for them to cross it.

import Foundation
import UIKit
import AsyncDisplayKit
import Display
import TelegramCore

/// The effect inside a chat, above the wallpaper and behind the messages.
final class IlvChatEffectNode: ASDisplayNode {
    private var renderer: IlvEffectRenderer?
    private var observer: IlvEffectObserver?
    private var currentSize = CGSize()
    private var isVisibleHere = false

    override init() {
        super.init()
        self.isUserInteractionEnabled = false
    }

    override func didLoad() {
        super.didLoad()
        self.view.isUserInteractionEnabled = false
        self.renderer = IlvEffectRenderer(host: self.layer)
        self.observer = IlvEffectObserver(handler: { [weak self] in
            self?.refresh()
        })
        self.refresh()
    }

    /// The settings are read again whenever the chat comes back on screen.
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
        let effect: IlvChatEffect = self.isVisibleHere && !IlvChatEffect.everywhere ? IlvChatEffect.current : .off
        self.renderer?.update(effect: effect, size: self.currentSize)
    }
}

/// The effect over the whole app. It lies on top of the window's content and never takes touches:
/// Window1 hit-tests only its controllers, and this view is not interactive anyway.
final class IlvAppEffectView: UIView {
    private var renderer: IlvEffectRenderer?
    private var observer: IlvEffectObserver?

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.isUserInteractionEnabled = false
        self.backgroundColor = .clear
        self.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        self.renderer = IlvEffectRenderer(host: self.layer)
        self.observer = IlvEffectObserver(handler: { [weak self] in
            self?.refresh()
        })
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        return nil
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        self.refresh()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        self.refresh()
    }

    private func refresh() {
        let effect: IlvChatEffect = IlvChatEffect.everywhere && self.window != nil ? IlvChatEffect.current : .off
        self.renderer?.update(effect: effect, size: self.bounds.size)
    }
}

/// Puts the app-wide effect view on top of the window's content, once.
func ilvAttachAppEffects(to containerView: UIView) {
    if containerView.subviews.contains(where: { $0 is IlvAppEffectView }) {
        return
    }
    containerView.addSubview(IlvAppEffectView(frame: containerView.bounds))
}

/// Calls the handler on the main queue whenever the visible effect may change: its settings,
/// Low Power Mode or Reduce Motion.
private final class IlvEffectObserver {
    private var observers: [NSObjectProtocol] = []

    init(handler: @escaping () -> Void) {
        let names: [Notification.Name] = [
            IlvChatEffect.didChangeNotification,
            .NSProcessInfoPowerStateDidChange,
            UIAccessibility.reduceMotionStatusDidChangeNotification
        ]
        for name in names {
            self.observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main, using: { _ in
                handler()
            }))
        }
    }

    deinit {
        for observer in self.observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

/// One running effect inside a host layer. It is rebuilt when the effect or its settings change
/// and only laid out again when just the size changes.
private final class IlvEffectRenderer {
    private weak var host: CALayer?
    private var emitter: CAEmitterLayer?
    private var seed: CAEmitterLayer?
    private var configuration = ""

    init(host: CALayer) {
        self.host = host
    }

    func update(effect requested: IlvChatEffect, size: CGSize) {
        var effect = requested
        if size.width < 1.0 || size.height < 1.0 || ProcessInfo.processInfo.isLowPowerModeEnabled || UIAccessibility.isReduceMotionEnabled {
            effect = .off
        }
        let amount = IlvChatEffect.amount
        let speed = IlvChatEffect.speed
        let look = IlvChatEffect.snowLook
        let configuration = effect == .off ? "off" : "\(effect.rawValue)/\(amount.rawValue)/\(speed.rawValue)/\(look.rawValue)"
        if configuration == self.configuration {
            if let emitter = self.emitter {
                ilvLayoutEmitter(emitter, effect: effect, size: size)
            }
            if let seed = self.seed {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                seed.frame = CGRect(origin: CGPoint(), size: size)
                CATransaction.commit()
            }
            return
        }
        self.configuration = configuration
        self.emitter?.removeFromSuperlayer()
        self.emitter = nil
        self.seed?.removeFromSuperlayer()
        self.seed = nil

        guard let host = self.host else {
            return
        }
        let cells = ilvEmitterCells(effect, width: size.width, speed: CGFloat(speed.factor), look: look)
        if cells.isEmpty {
            return
        }
        let emitter = CAEmitterLayer()
        emitter.emitterCells = cells
        // A multiplier on every cell's birth rate.
        emitter.birthRate = amount.factor
        ilvLayoutEmitter(emitter, effect: effect, size: size)
        host.addSublayer(emitter)
        self.emitter = emitter

        // The particles a running effect would already have on screen, scattered over it in one
        // short burst. They fade in, then fall (or rise) like the rest.
        if let seed = ilvSeedEmitter(effect, cells: cells, size: size) {
            seed.birthRate = amount.factor
            host.addSublayer(seed)
            self.seed = seed
            DispatchQueue.main.asyncAfter(deadline: .now() + ilvSeedBurst, execute: { [weak seed] in
                seed?.birthRate = 0.0
            })
        }
    }
}

/// How long the seed emitter emits.
private let ilvSeedBurst: Double = 0.3

/// An emitter over the whole screen that scatters, at once, the particles that a falling or rising
/// effect has on screen while it runs. Nil for effects that appear anywhere on the screen anyway.
private func ilvSeedEmitter(_ effect: IlvChatEffect, cells: [CAEmitterCell], size: CGSize) -> CAEmitterLayer? {
    switch effect {
    case .snow, .petals, .leaves, .hearts, .confetti:
        break
    case .off, .rain, .stars, .fireflies:
        return nil
    }
    var seeds: [CAEmitterCell] = []
    for cell in cells {
        // While running, about birthRate × (time to cross the screen) particles are on it.
        let count = Double(cell.birthRate) * ilvCrossingTime(cell, distance: size.height)
        let seed = CAEmitterCell()
        seed.contents = cell.contents
        seed.contentsScale = cell.contentsScale
        seed.birthRate = Float(count / ilvSeedBurst)
        seed.lifetime = cell.lifetime
        seed.lifetimeRange = cell.lifetimeRange
        seed.velocity = cell.velocity
        seed.velocityRange = cell.velocityRange
        seed.xAcceleration = cell.xAcceleration
        seed.yAcceleration = cell.yAcceleration
        seed.emissionLongitude = cell.emissionLongitude
        seed.emissionRange = cell.emissionRange
        seed.scale = cell.scale
        seed.scaleRange = cell.scaleRange
        seed.spin = cell.spin
        seed.spinRange = cell.spinRange
        seed.alphaRange = cell.alphaRange
        // Transparent at first, fully visible after about half a second.
        seed.color = (cell.color ?? UIColor.white.cgColor).copy(alpha: 0.0)
        seed.alphaSpeed = 2.5
        seeds.append(seed)
    }
    let layer = CAEmitterLayer()
    layer.emitterCells = seeds
    layer.emitterShape = .rectangle
    layer.emitterMode = .surface
    layer.frame = CGRect(origin: CGPoint(), size: size)
    layer.emitterPosition = CGPoint(x: size.width / 2.0, y: size.height / 2.0)
    layer.emitterSize = size
    return layer
}

private func ilvLayoutEmitter(_ layer: CAEmitterLayer, effect: IlvChatEffect, size: CGSize) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    layer.frame = CGRect(origin: CGPoint(), size: size)
    switch effect {
    case .off:
        break
    case .snow, .rain, .petals, .leaves, .confetti:
        // A line just above the top edge, a bit wider than the screen so that sideways drift
        // also fills the edges.
        layer.emitterShape = .line
        layer.emitterPosition = CGPoint(x: size.width / 2.0, y: -16.0)
        layer.emitterSize = CGSize(width: size.width * 1.2, height: 1.0)
    case .hearts:
        layer.emitterShape = .line
        layer.emitterPosition = CGPoint(x: size.width / 2.0, y: size.height + 16.0)
        layer.emitterSize = CGSize(width: size.width, height: 1.0)
    case .stars, .fireflies:
        layer.emitterShape = .rectangle
        layer.emitterMode = .surface
        layer.emitterPosition = CGPoint(x: size.width / 2.0, y: size.height / 2.0)
        layer.emitterSize = size
    }
    CATransaction.commit()
}

/// How long a typical particle of the cell needs to cross the screen, at most its lifetime.
private func ilvCrossingTime(_ cell: CAEmitterCell, distance: CGFloat) -> Double {
    let lifetime = Double(cell.lifetime)
    let velocity = max(1.0, Double(cell.velocity))
    let acceleration = abs(Double(cell.yAcceleration))
    let time: Double
    if acceleration > 0.01 {
        time = (-velocity + (velocity * velocity + 2.0 * acceleration * Double(distance)).squareRoot()) / acceleration
    } else {
        time = Double(distance) / velocity
    }
    return min(lifetime, time)
}

/// Makes a cell move `factor` times faster with the same number of particles on screen.
private func ilvApplySpeed(_ cell: CAEmitterCell, factor: CGFloat) {
    if abs(factor - 1.0) < 0.001 {
        return
    }
    cell.velocity *= factor
    cell.velocityRange *= factor
    cell.xAcceleration *= factor * factor
    cell.yAcceleration *= factor * factor
    cell.lifetime /= Float(factor)
    cell.lifetimeRange /= Float(factor)
    cell.birthRate *= Float(factor)
    cell.spin *= factor
    cell.spinRange *= factor
    cell.alphaSpeed *= Float(factor)
    cell.scaleSpeed *= factor
}

private func ilvEmitterCells(_ effect: IlvChatEffect, width: CGFloat, speed: CGFloat, look: IlvChatEffect.SnowLook) -> [CAEmitterCell] {
    // Particle counts follow the screen width (390 pt is a regular iPhone).
    let density = Float(max(0.5, min(3.0, width / 390.0)))

    func cell(_ image: UIImage?) -> CAEmitterCell {
        let result = CAEmitterCell()
        result.contents = image?.cgImage
        result.contentsScale = image?.scale ?? 1.0
        return result
    }

    var cells: [CAEmitterCell] = []
    switch effect {
    case .off:
        break
    case .snow:
        switch look {
        case .flakes:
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
            cells.append(flake)
        case .crystals:
            let crystal = cell(IlvEffectImages.crystal)
            crystal.birthRate = 4.5 * density
            crystal.lifetime = 30.0
            crystal.velocity = 30.0
            crystal.velocityRange = 14.0
            crystal.yAcceleration = 3.0
            crystal.xAcceleration = 1.5
            crystal.emissionLongitude = .pi / 2.0
            crystal.emissionRange = .pi / 7.0
            crystal.scale = 0.55
            crystal.scaleRange = 0.3
            crystal.alphaRange = 0.3
            crystal.spin = 0.3
            crystal.spinRange = 1.0
            cells.append(crystal)
        }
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
        cells.append(drop)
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
        cells.append(petal)
    case .leaves:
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
        cells.append(heart)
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
        cells.append(star)
    case .confetti:
        // Strips and dots in five colors, tumbling as they fall.
        let colors: [UInt32] = [0xE0446A, 0xFFC83D, 0x3DDC97, 0x4DA3FF, 0x9775FA]
        for (index, rgb) in colors.enumerated() {
            for image in [IlvEffectImages.confettiStrip, IlvEffectImages.confettiDot] {
                let piece = cell(image)
                piece.color = UIColor(rgb: rgb).cgColor
                piece.birthRate = 0.55 * density
                piece.lifetime = 16.0
                piece.velocity = 70.0
                piece.velocityRange = 30.0
                piece.yAcceleration = 30.0
                piece.xAcceleration = index % 2 == 0 ? 5.0 : -5.0
                piece.emissionLongitude = .pi / 2.0
                piece.emissionRange = .pi / 5.0
                piece.scale = 1.0
                piece.scaleRange = 0.3
                piece.spin = 2.5
                piece.spinRange = 5.0
                cells.append(piece)
            }
        }
    case .fireflies:
        // Warm glowing dots that drift slowly in every direction and fade out.
        let firefly = cell(IlvEffectImages.firefly)
        firefly.birthRate = 2.2 * density
        firefly.lifetime = 7.0
        firefly.lifetimeRange = 2.0
        firefly.velocity = 12.0
        firefly.velocityRange = 8.0
        firefly.emissionRange = 2.0 * .pi
        firefly.yAcceleration = -1.5
        firefly.scale = 0.8
        firefly.scaleRange = 0.4
        firefly.alphaSpeed = -0.13
        cells.append(firefly)
    }
    for item in cells {
        ilvApplySpeed(item, factor: speed)
    }
    return cells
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

    /// A six-armed ice crystal: every arm ends in a small fork, with a dot in the middle.
    static let crystal: UIImage? = {
        let side: CGFloat = 28.0
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            let c = context.cgContext
            c.translateBy(x: side / 2.0, y: side / 2.0)
            // A soft blue-grey outline keeps the crystals visible on light wallpapers.
            c.setShadow(offset: CGSize(), blur: 1.5, color: UIColor(red: 0.5, green: 0.6, blue: 0.75, alpha: 0.7).cgColor)
            c.setStrokeColor(UIColor.white.cgColor)
            c.setLineWidth(1.6)
            c.setLineCap(.round)
            c.setLineJoin(.round)
            let arm = side / 2.0 - 2.5
            for index in 0 ..< 6 {
                c.saveGState()
                c.rotate(by: CGFloat(index) * .pi / 3.0)
                c.move(to: CGPoint(x: 0.0, y: -2.5))
                c.addLine(to: CGPoint(x: 0.0, y: -arm))
                c.move(to: CGPoint(x: -3.4, y: -arm + 1.2))
                c.addLine(to: CGPoint(x: 0.0, y: -arm + 4.6))
                c.addLine(to: CGPoint(x: 3.4, y: -arm + 1.2))
                c.strokePath()
                c.restoreGState()
            }
            c.setFillColor(UIColor.white.cgColor)
            c.fillEllipse(in: CGRect(x: -1.9, y: -1.9, width: 3.8, height: 3.8))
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

    /// White, so that the cell's color tints it.
    static let confettiStrip: UIImage? = {
        let size = CGSize(width: 9.0, height: 4.0)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.white.setFill()
            UIBezierPath(roundedRect: CGRect(origin: CGPoint(), size: size), cornerRadius: 1.0).fill()
        }
    }()

    static let confettiDot: UIImage? = {
        let size = CGSize(width: 5.0, height: 5.0)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.white.setFill()
            UIBezierPath(ovalIn: CGRect(origin: CGPoint(), size: size)).fill()
        }
    }()

    static let firefly: UIImage? = {
        let size = CGSize(width: 16.0, height: 16.0)
        return UIGraphicsImageRenderer(size: size).image { context in
            let colors = [
                UIColor(red: 1.0, green: 0.99, blue: 0.8, alpha: 1.0).cgColor,
                UIColor(red: 0.85, green: 1.0, blue: 0.45, alpha: 0.6).cgColor,
                UIColor(red: 0.75, green: 0.95, blue: 0.3, alpha: 0.0).cgColor
            ] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.3, 1.0]) else {
                return
            }
            let center = CGPoint(x: size.width / 2.0, y: size.height / 2.0)
            context.cgContext.drawRadialGradient(gradient, startCenter: center, startRadius: 0.0, endCenter: center, endRadius: size.width / 2.0, options: [])
        }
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
