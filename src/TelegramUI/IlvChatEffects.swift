// ilvtg — chat effects: snow, rain, cherry petals, autumn leaves, hearts, stars, confetti or
// fireflies (Settings → ilvtg → Appearance → Chat Effects).
// Copied into submodules/TelegramUI/Sources/Ilv/ by ci/prepare.py. ChatControllerNode places
// IlvChatEffectNode above its wallpaper, behind the messages (edits "chat-effects-*"). With "Over
// the whole app" on, AppDelegate's IlvAppEffectView draws the effect over the whole window
// instead (edit "app-effects-attach").
//
// Falling and rising effects are plain layers, each crossing the screen again and again on its own
// Core Animation path, started at a random point of it: the effect covers the whole screen from
// the first frame and stays that way, run by Core Animation on the GPU with nothing to do for the
// app. They used to be a CAEmitterLayer, but iOS throws an emitter's particles away and starts it
// over from the top edge whenever it renders the layer afresh (returning to the app, unlocking,
// going between screens), so the snow came down only near the top. Stars and fireflies, which
// appear anywhere on the screen, are still an emitter.
//
// Battery: the particle layers are made once, and Core Animation moves them outside the app, so
// the app itself does nothing while the effect runs. What costs is redrawing the screen, so the
// effect asks for 30 frames a second (60 for rain, confetti and the fast speed) instead of the 120
// of a ProMotion screen, and keeps at most a few hundred particles. It stays off in Low Power
// Mode, with Reduce Motion and while the phone is hot.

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
        self.observer = IlvEffectObserver(handler: { [weak self] restart in
            if restart {
                self?.renderer?.restart()
            }
            self?.refresh()
        })
        self.refresh()
    }

    /// The settings are read again whenever the chat comes back on screen.
    override func didEnterHierarchy() {
        super.didEnterHierarchy()
        self.renderer?.restart()
        self.refresh()
    }

    func update(size: CGSize, isVisible: Bool) {
        self.currentSize = size
        self.isVisibleHere = isVisible
        self.refresh()
    }

    private func refresh() {
        let effect: IlvChatEffect = self.isVisibleHere && !IlvChatEffect.shownEverywhere ? IlvChatEffect.shown : .off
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
        self.observer = IlvEffectObserver(handler: { [weak self] restart in
            if restart {
                self?.renderer?.restart()
            }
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
        if self.window != nil {
            self.renderer?.restart()
        }
        self.refresh()
    }

    private func refresh() {
        let effect: IlvChatEffect = IlvChatEffect.shownEverywhere && self.window != nil ? IlvChatEffect.shown : .off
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
/// Low Power Mode, Reduce Motion or the phone heating up and cooling off. With true when the app
/// comes back from the background, where the effect is checked for animations iOS may have
/// dropped.
private final class IlvEffectObserver {
    private var observers: [NSObjectProtocol] = []

    init(handler: @escaping (Bool) -> Void) {
        let names: [Notification.Name] = [
            IlvChatEffect.didChangeNotification,
            .NSProcessInfoPowerStateDidChange,
            UIAccessibility.reduceMotionStatusDidChangeNotification,
            ProcessInfo.thermalStateDidChangeNotification
        ]
        for name in names {
            self.observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main, using: { _ in
                handler(false)
            }))
        }
        self.observers.append(NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main, using: { _ in
            handler(true)
        }))
    }

    deinit {
        for observer in self.observers {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

/// One running effect inside a host layer. It is rebuilt when the effect or its settings change,
/// and when the screen gets wider or taller than its paths; a smaller screen only clips them.
private final class IlvEffectRenderer {
    private weak var host: CALayer?
    /// The falling or rising effects: plain layers, each looping across the screen.
    private var loop: CALayer?
    /// Stars and fireflies, which appear anywhere on the screen.
    private var emitter: CAEmitterLayer?
    private var configuration = ""
    private var size = CGSize()
    private var builtSize = CGSize()

    init(host: CALayer) {
        self.host = host
    }

    /// Builds the effect again on the next update if iOS has dropped its animations, which it
    /// should not do: they are kept on completion and never complete.
    func restart() {
        if let loop = self.loop, !ilvLoopIsRunning(loop) {
            self.configuration = ""
        }
    }

    func update(effect requested: IlvChatEffect, size: CGSize) {
        var effect = requested
        if size.width < 1.0 || size.height < 1.0 || ProcessInfo.processInfo.isLowPowerModeEnabled || UIAccessibility.isReduceMotionEnabled || ilvIsTooHot() {
            effect = .off
        }
        let amount = IlvChatEffect.amount
        let speed = IlvChatEffect.speed
        let look = IlvChatEffect.snowLook
        let configuration = effect == .off ? "off" : "\(effect.rawValue)/\(amount.rawValue)/\(speed.rawValue)/\(look.rawValue)"
        if configuration == self.configuration {
            if size == self.size {
                return
            }
            if let loop = self.loop {
                if abs(size.width - self.builtSize.width) < 1.0 && size.height <= self.builtSize.height + 1.0 {
                    self.size = size
                    CATransaction.begin()
                    CATransaction.setDisableActions(true)
                    loop.frame = CGRect(origin: CGPoint(), size: size)
                    CATransaction.commit()
                    return
                }
            } else {
                self.size = size
                if let emitter = self.emitter {
                    ilvLayoutEmitter(emitter, effect: effect, size: size)
                }
                return
            }
        }
        self.configuration = configuration
        self.size = size
        self.loop?.removeFromSuperlayer()
        self.loop = nil
        self.emitter?.removeFromSuperlayer()
        self.emitter = nil

        guard let host = self.host, effect != .off else {
            return
        }
        let particles = ilvEmitterCells(effect, width: size.width, speed: CGFloat(speed.factor), look: look)
        if particles.isEmpty {
            return
        }
        if let loop = ilvLoopLayer(effect, particles: particles, amount: amount.factor, speed: CGFloat(speed.factor), spins: !(effect == .snow && look == .flakes), size: size) {
            host.addSublayer(loop)
            self.loop = loop
            self.builtSize = size
            return
        }
        let emitter = CAEmitterLayer()
        emitter.emitterCells = particles.map { $0.cell }
        // A multiplier on every cell's birth rate.
        emitter.birthRate = amount.factor
        ilvLayoutEmitter(emitter, effect: effect, size: size)
        host.addSublayer(emitter)
        self.emitter = emitter
    }
}

/// An emitter cell with the image it draws and, for confetti, the color that tints it.
private struct IlvParticle {
    let cell: CAEmitterCell
    let image: UIImage?
    let tint: UIColor?
}

/// The most particle layers one effect keeps on screen.
private let ilvLoopLimit = 250

/// Whether the phone is hot enough for iOS to start slowing it down; the effect waits until it
/// cools off.
private func ilvIsTooHot() -> Bool {
    switch ProcessInfo.processInfo.thermalState {
    case .serious, .critical:
        return true
    default:
        return false
    }
}

/// A falling or rising effect as plain layers, each crossing the screen again and again on its own
/// path, at the speed, drift, spin and fading of its cell. Every one starts at a random point of
/// its path, so the effect covers the whole screen from the first frame. As many are on screen as
/// a running emitter of the cells would have. Nil for effects whose particles appear anywhere on
/// the screen.
private func ilvLoopLayer(_ effect: IlvChatEffect, particles: [IlvParticle], amount: Float, speed speedFactor: CGFloat, spins: Bool, size: CGSize) -> CALayer? {
    let rising: Bool
    // How far the particles sway from side to side.
    let sway: CGFloat
    // Slow particles look the same at 30 frames a second; fast ones need 60.
    var framesPerSecond: Float = speedFactor > 1.2 ? 60.0 : 30.0
    switch effect {
    case .snow:
        rising = false
        sway = 1.0
    case .petals, .leaves:
        rising = false
        sway = 1.6
    case .confetti:
        rising = false
        sway = 0.6
        framesPerSecond = 60.0
    case .rain:
        rising = false
        sway = 0.0
        framesPerSecond = 60.0
    case .hearts:
        rising = true
        sway = 0.8
    case .off, .stars, .fireflies:
        return nil
    }

    // While running, about birthRate × (time on screen) particles of a cell are on it.
    var counts = particles.map { particle -> Int in
        let expected = Double(particle.cell.birthRate) * Double(amount) * ilvCrossingTime(particle.cell, distance: size.height)
        return max(0, Int(expected.rounded()))
    }
    let total = counts.reduce(0, +)
    if total > ilvLoopLimit {
        counts = counts.map { Int((Double($0) * Double(ilvLoopLimit) / Double(total)).rounded()) }
    }

    // Asks Core Animation to redraw for the animation no more often than that.
    func paced(_ animation: CAAnimation) {
        if #available(iOS 15.0, *) {
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: min(24.0, framesPerSecond), maximum: framesPerSecond, preferred: framesPerSecond)
        }
    }

    let container = CALayer()
    container.frame = CGRect(origin: CGPoint(), size: size)
    container.masksToBounds = true

    CATransaction.begin()
    CATransaction.setDisableActions(true)
    for (particle, count) in zip(particles, counts) {
        let cell = particle.cell
        guard count > 0, let image = particle.image, let cgImage = image.cgImage else {
            continue
        }
        for _ in 0 ..< count {
            let scale = max(0.1, cell.scale + CGFloat.random(in: -cell.scaleRange ... cell.scaleRange))
            let side = CGSize(width: image.size.width * scale, height: image.size.height * scale)
            let layer = CALayer()
            layer.bounds = CGRect(origin: CGPoint(), size: side)
            if let tint = particle.tint {
                layer.backgroundColor = tint.cgColor
                layer.cornerRadius = abs(side.width - side.height) < 0.5 ? side.width / 2.0 : 1.0
            } else {
                layer.contents = cgImage
                layer.contentsScale = image.scale
            }

            // From just past one edge to just past the other, as long as the cell's particles
            // take for that distance, their acceleration included.
            let margin = max(side.width, side.height) + 10.0
            let distance = size.height + 2.0 * margin
            let velocity = max(8.0, cell.velocity + CGFloat.random(in: -cell.velocityRange ... cell.velocityRange) * 0.5)
            let angle = CGFloat.random(in: -cell.emissionRange ... cell.emissionRange)
            let vertical = max(1.0, velocity * cos(angle))
            let acceleration = abs(cell.yAcceleration)
            let time: CGFloat
            if acceleration > 0.01 {
                time = (-vertical + (vertical * vertical + 2.0 * acceleration * distance).squareRoot()) / acceleration
            } else {
                time = distance / vertical
            }
            let duration = Double(time)
            let drift = velocity * sin(angle) * time + 0.5 * cell.xAcceleration * time * time
            let middleX = CGFloat.random(in: 0.0 ... size.width)
            let start = CGPoint(x: middleX - drift / 2.0, y: rising ? size.height + margin : -margin)
            let end = CGPoint(x: middleX + drift / 2.0, y: rising ? -margin : size.height + margin)
            let phase = Double.random(in: 0.0 ..< duration)

            func looped(_ animation: CABasicAnimation) -> CABasicAnimation {
                animation.duration = duration
                animation.repeatCount = .infinity
                animation.isRemovedOnCompletion = false
                animation.timeOffset = phase
                paced(animation)
                return animation
            }

            // Placed at the start, out of sight, should the animations ever be gone.
            layer.position = start
            let alpha = Float(1.0 - Double.random(in: 0.0 ... Double(cell.alphaRange)))
            layer.opacity = alpha

            // Distance over time is v·t + a·t²/2: on the unit square u ↦ k·u + (1 − k)·u², with
            // k the share of the distance covered at the starting speed. As a cubic Bézier, that
            // parabola has the control points (1/3, k/3) and (2/3, (k + 1)/3).
            let k = Float(min(1.0, max(0.0, vertical * time / distance)))
            let move = looped(CABasicAnimation(keyPath: "position"))
            move.fromValue = NSValue(cgPoint: start)
            move.toValue = NSValue(cgPoint: end)
            move.timingFunction = CAMediaTimingFunction(controlPoints: 1.0 / 3.0, k / 3.0, 2.0 / 3.0, (k + 1.0) / 3.0)
            layer.add(move, forKey: "position")

            if sway > 0.0 {
                let amplitude = CGFloat.random(in: 4.0 ... 12.0) * sway
                let swing = CABasicAnimation(keyPath: "position.x")
                swing.fromValue = -amplitude
                swing.toValue = amplitude
                swing.isAdditive = true
                swing.autoreverses = true
                swing.duration = Double.random(in: 1.6 ... 3.2) / Double(max(0.3, speedFactor))
                swing.repeatCount = .infinity
                swing.isRemovedOnCompletion = false
                swing.timeOffset = Double.random(in: 0.0 ..< 2.0 * swing.duration)
                swing.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                paced(swing)
                layer.add(swing, forKey: "sway")
            }

            let turn = (cell.spin + CGFloat.random(in: -cell.spinRange ... cell.spinRange)) * time
            if spins && abs(turn) > 0.05 {
                let startAngle = CGFloat.random(in: 0.0 ... 2.0 * .pi)
                layer.transform = CATransform3DMakeRotation(startAngle, 0.0, 0.0, 1.0)
                let spin = looped(CABasicAnimation(keyPath: "transform.rotation.z"))
                spin.fromValue = startAngle
                spin.toValue = startAngle + turn
                spin.timingFunction = CAMediaTimingFunction(name: .linear)
                layer.add(spin, forKey: "spin")
            }

            if cell.alphaSpeed < 0.0 {
                let fade = looped(CABasicAnimation(keyPath: "opacity"))
                fade.fromValue = alpha
                fade.toValue = max(0.0, alpha + cell.alphaSpeed * Float(time))
                fade.timingFunction = CAMediaTimingFunction(name: .linear)
                layer.add(fade, forKey: "fade")
            }

            container.addSublayer(layer)
        }
    }
    CATransaction.commit()

    if container.sublayers?.isEmpty ?? true {
        return nil
    }
    let appear = CABasicAnimation(keyPath: "opacity")
    appear.fromValue = 0.0
    appear.toValue = 1.0
    appear.duration = 0.6
    paced(appear)
    container.add(appear, forKey: "appear")
    return container
}

/// Whether the particle layers of an effect still have their animations.
private func ilvLoopIsRunning(_ loop: CALayer) -> Bool {
    guard let first = loop.sublayers?.first else {
        return true
    }
    return first.animation(forKey: "position") != nil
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

private func ilvEmitterCells(_ effect: IlvChatEffect, width: CGFloat, speed: CGFloat, look: IlvChatEffect.SnowLook) -> [IlvParticle] {
    // Particle counts follow the screen width (390 pt is a regular iPhone).
    let density = Float(max(0.5, min(3.0, width / 390.0)))

    var images: [ObjectIdentifier: UIImage] = [:]
    var tints: [ObjectIdentifier: UIColor] = [:]

    func cell(_ image: UIImage?) -> CAEmitterCell {
        let result = CAEmitterCell()
        result.contents = image?.cgImage
        result.contentsScale = image?.scale ?? 1.0
        if let image = image {
            images[ObjectIdentifier(result)] = image
        }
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
                tints[ObjectIdentifier(piece)] = UIColor(rgb: rgb)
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
    return cells.map { item in
        return IlvParticle(cell: item, image: images[ObjectIdentifier(item)], tint: tints[ObjectIdentifier(item)])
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
