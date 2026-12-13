// ilvtg — the streak's flame as a little pet (1.3): its own screen, opened by tapping the flame
// next to the name in a profile or from the profile's "More" menu (edits "streak-pet-*"). It shows
// the days in a row and a level that grows with them, whether each of you wrote today, and lets
// you name the flame, pick its colors (the flame next to the name takes them too) and dress it up;
// more colors and things to wear unlock as the streak grows.
// Copied into submodules/TelegramUI/Components/PeerInfo/PeerInfoScreen/Sources/ by ci/prepare.py.
// The look is kept by IlvStreaks in TelegramCore, per person, only on this phone, and the fake
// passcode wipes it with the streaks. Nothing is sent: the other person never sees it.

import Foundation
import UIKit
import Display
import AsyncDisplayKit
import TelegramCore
import TelegramPresentationData
import AccountContext

private func ilvPetT(_ ru: String, _ en: String) -> String {
    return (Locale.preferredLanguages.first ?? "").hasPrefix("ru") ? ru : en
}

/// The item in the profile's "More" menu.
var ilvStreakPetMenuTitle: String {
    return ilvPetT("Огонёк", "Flame")
}

/// The flame's colors for a person, for the flame next to the name.
func ilvStreakPalette(_ peerId: EnginePeer.Id) -> IlvStreakBadge.Palette {
    return IlvStreakBadge.Palette(rawValue: IlvStreaks.pet(peerId: peerId).color) ?? .classic
}

extension PeerInfoScreenNode {
    /// Opens the flame's screen for the person whose profile this is, when you have a streak.
    func ilvOpenStreakPet() {
        guard let controller = self.controller, let peer = self.data?.peer, case let .user(user) = peer, user.botInfo == nil, user.id != self.context.account.peerId else {
            return
        }
        controller.push(IlvStreakPetController(context: self.context, peerId: user.id, peerName: user.firstName ?? ""))
    }
}

/// The days in a row each level starts at.
private let ilvPetLevelDays: [Int] = [0, 3, 7, 14, 30, 50, 100, 150, 200, 365]

/// The level for a streak, from 1.
private func ilvPetLevel(days: Int) -> Int {
    return max(1, ilvPetLevelDays.filter { $0 <= days }.count)
}

/// One thing to choose: a color or something to wear. `days`: the streak it unlocks at.
private struct IlvPetChoice {
    let id: String
    let symbol: String
    let title: String
    let days: Int
}

private enum IlvPetCategory: Int, CaseIterable {
    case color
    case hat
    case face
    case item

    var title: String {
        switch self {
        case .color:
            return ilvPetT("Цвет", "Color")
        case .hat:
            return ilvPetT("Голова", "Head")
        case .face:
            return ilvPetT("Лицо", "Face")
        case .item:
            return ilvPetT("Рядом", "Beside")
        }
    }

    var choices: [IlvPetChoice] {
        switch self {
        case .color:
            return [
                IlvPetChoice(id: IlvStreakBadge.Palette.classic.rawValue, symbol: "", title: ilvPetT("Классика", "Classic"), days: 0),
                IlvPetChoice(id: IlvStreakBadge.Palette.cherry.rawValue, symbol: "", title: ilvPetT("Вишня", "Cherry"), days: 0),
                IlvPetChoice(id: IlvStreakBadge.Palette.ice.rawValue, symbol: "", title: ilvPetT("Лёд", "Ice"), days: 7),
                IlvPetChoice(id: IlvStreakBadge.Palette.violet.rawValue, symbol: "", title: ilvPetT("Фиалка", "Violet"), days: 14),
                IlvPetChoice(id: IlvStreakBadge.Palette.emerald.rawValue, symbol: "", title: ilvPetT("Изумруд", "Emerald"), days: 30),
                IlvPetChoice(id: IlvStreakBadge.Palette.gold.rawValue, symbol: "", title: ilvPetT("Золото", "Gold"), days: 60),
                IlvPetChoice(id: IlvStreakBadge.Palette.rainbow.rawValue, symbol: "", title: ilvPetT("Радуга", "Rainbow"), days: 100)
            ]
        case .hat:
            return [
                IlvPetChoice(id: "", symbol: "", title: ilvPetT("Ничего", "None"), days: 0),
                IlvPetChoice(id: "bow", symbol: "🎀", title: ilvPetT("Бантик", "Bow"), days: 0),
                IlvPetChoice(id: "flower", symbol: "🌸", title: ilvPetT("Цветок", "Flower"), days: 3),
                IlvPetChoice(id: "cap", symbol: "🧢", title: ilvPetT("Кепка", "Cap"), days: 7),
                IlvPetChoice(id: "tophat", symbol: "🎩", title: ilvPetT("Цилиндр", "Top hat"), days: 14),
                IlvPetChoice(id: "grad", symbol: "🎓", title: ilvPetT("Выпускник", "Graduate"), days: 30),
                IlvPetChoice(id: "sunhat", symbol: "👒", title: ilvPetT("Шляпка", "Sun hat"), days: 50),
                IlvPetChoice(id: "crown", symbol: "👑", title: ilvPetT("Корона", "Crown"), days: 100)
            ]
        case .face:
            return [
                IlvPetChoice(id: "", symbol: "", title: ilvPetT("Ничего", "None"), days: 0),
                IlvPetChoice(id: "shades", symbol: "🕶️", title: ilvPetT("Тёмные очки", "Shades"), days: 0),
                IlvPetChoice(id: "glasses", symbol: "👓", title: ilvPetT("Очки", "Glasses"), days: 7),
                IlvPetChoice(id: "goggles", symbol: "🥽", title: ilvPetT("Маска", "Goggles"), days: 30)
            ]
        case .item:
            return [
                IlvPetChoice(id: "", symbol: "", title: ilvPetT("Ничего", "None"), days: 0),
                IlvPetChoice(id: "balloon", symbol: "🎈", title: ilvPetT("Шарик", "Balloon"), days: 0),
                IlvPetChoice(id: "rose", symbol: "🌹", title: ilvPetT("Роза", "Rose"), days: 3),
                IlvPetChoice(id: "bear", symbol: "🧸", title: ilvPetT("Мишка", "Teddy"), days: 7),
                IlvPetChoice(id: "icecream", symbol: "🍦", title: ilvPetT("Мороженое", "Ice cream"), days: 14),
                IlvPetChoice(id: "gift", symbol: "🎁", title: ilvPetT("Подарок", "Gift"), days: 21),
                IlvPetChoice(id: "coffee", symbol: "☕️", title: ilvPetT("Кофе", "Coffee"), days: 30),
                IlvPetChoice(id: "tree", symbol: "🎄", title: ilvPetT("Ёлка", "Tree"), days: 50),
                IlvPetChoice(id: "diamond", symbol: "💎", title: ilvPetT("Алмаз", "Diamond"), days: 100)
            ]
        }
    }

    func value(_ pet: IlvStreaks.Pet) -> String {
        switch self {
        case .color:
            return pet.color.isEmpty ? IlvStreakBadge.Palette.classic.rawValue : pet.color
        case .hat:
            return pet.hat
        case .face:
            return pet.face
        case .item:
            return pet.item
        }
    }

    func set(_ value: String, in pet: inout IlvStreaks.Pet) {
        switch self {
        case .color:
            pet.color = value == IlvStreakBadge.Palette.classic.rawValue ? "" : value
        case .hat:
            pet.hat = value
        case .face:
            pet.face = value
        case .item:
            pet.item = value
        }
    }

    /// Where a thing sits on the flame (in the flame's 24 × 28 box), how big it is as a share of
    /// the flame's width, and how it is turned.
    static func placement(_ category: IlvPetCategory, id: String) -> (center: CGPoint, size: CGFloat, angle: CGFloat) {
        switch (category, id) {
        case (.hat, "bow"):
            return (CGPoint(x: 17.5, y: 10.0), 0.3, 0.3)
        case (.hat, "flower"):
            return (CGPoint(x: 7.0, y: 11.0), 0.28, -0.3)
        case (.hat, "crown"):
            return (CGPoint(x: 13.0, y: 6.5), 0.42, 0.08)
        case (.hat, _):
            return (CGPoint(x: 13.0, y: 7.0), 0.5, 0.1)
        case (.face, _):
            return (CGPoint(x: 12.0, y: 17.4), 0.6, 0.0)
        case (.item, "balloon"):
            return (CGPoint(x: 23.5, y: 13.0), 0.36, 0.15)
        case (.item, _):
            return (CGPoint(x: 22.5, y: 23.5), 0.32, 0.0)
        default:
            return (CGPoint(x: 12.0, y: 14.0), 0.3, 0.0)
        }
    }
}

// MARK: - The flame

/// An ellipse around a center, in the pet's 24 × 28 box.
private func ilvOval(_ x: CGFloat, _ y: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ unit: CGFloat) -> CGRect {
    return CGRect(x: (x - rx) * unit, y: (y - ry) * unit, width: rx * 2.0 * unit, height: ry * 2.0 * unit)
}

private func ilvRGB(_ value: UInt32, alpha: CGFloat = 1.0) -> UIColor {
    return UIColor(red: CGFloat((value >> 16) & 0xff) / 255.0, green: CGFloat((value >> 8) & 0xff) / 255.0, blue: CGFloat(value & 0xff) / 255.0, alpha: alpha)
}

private func ilvDarker(_ color: UIColor, _ factor: CGFloat) -> UIColor {
    var red: CGFloat = 0.0
    var green: CGFloat = 0.0
    var blue: CGFloat = 0.0
    var alpha: CGFloat = 0.0
    if !color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) {
        return color
    }
    return UIColor(red: red * factor, green: green * factor, blue: blue * factor, alpha: alpha)
}

/// The pet's round body with a flame on top and a small tongue of flame on the left, in a 24 × 28
/// box; the feet stand a little below it.
private func ilvPetBodyPath(_ unit: CGFloat) -> UIBezierPath {
    func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        return CGPoint(x: x * unit, y: y * unit)
    }
    let path = UIBezierPath()
    path.move(to: p(12.0, 27.0))
    path.addCurve(to: p(3.4, 19.2), controlPoint1: p(6.6, 27.0), controlPoint2: p(3.4, 23.6))
    path.addCurve(to: p(5.8, 10.6), controlPoint1: p(3.4, 15.8), controlPoint2: p(4.4, 13.0))
    path.addCurve(to: p(8.3, 12.9), controlPoint1: p(6.1, 11.9), controlPoint2: p(7.0, 12.8))
    path.addCurve(to: p(14.6, 3.0), controlPoint1: p(8.4, 9.2), controlPoint2: p(10.6, 5.8))
    path.addCurve(to: p(16.6, 9.6), controlPoint1: p(14.2, 5.4), controlPoint2: p(15.0, 7.6))
    path.addCurve(to: p(20.6, 19.2), controlPoint1: p(19.0, 12.4), controlPoint2: p(20.6, 15.2))
    path.addCurve(to: p(12.0, 27.0), controlPoint1: p(20.6, 23.6), controlPoint2: p(17.4, 27.0))
    path.close()
    return path
}

/// The pet: a round little flame with arms, legs and a face, shaded so it looks soft and round,
/// and what it wears. It breathes and blinks unless Reduce Motion is on; asleep, with closed eyes,
/// while today does not count yet. All of it is drawn here, in the chosen colors.
private final class IlvFlamePetView: UIView {
    private let shadowLayer = CAGradientLayer()
    private let bodyView = UIView()
    private let limbsLayer = CALayer()
    private let fillLayer = CALayer()
    private let fillMask = CAShapeLayer()
    private let faceLayer = CALayer()
    private var eyeLayers: [CALayer] = []
    private let sleepLabel = UILabel()
    private var accessoryLabels: [IlvPetCategory: UILabel] = [:]

    private var pet = IlvStreaks.Pet()
    private var isAwake = true
    private var builtSize = CGSize()

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.isUserInteractionEnabled = false
        self.shadowLayer.type = .radial
        self.shadowLayer.colors = [UIColor(white: 0.0, alpha: 0.32).cgColor, UIColor(white: 0.0, alpha: 0.0).cgColor]
        self.shadowLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        self.shadowLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        self.layer.addSublayer(self.shadowLayer)
        self.addSubview(self.bodyView)
        self.fillLayer.mask = self.fillMask
        self.bodyView.layer.addSublayer(self.limbsLayer)
        self.bodyView.layer.addSublayer(self.fillLayer)
        self.bodyView.layer.addSublayer(self.faceLayer)
        for category in [IlvPetCategory.item, .face, .hat] {
            let label = UILabel()
            label.textAlignment = .center
            label.isHidden = true
            self.bodyView.addSubview(label)
            self.accessoryLabels[category] = label
        }
        self.sleepLabel.text = "💤"
        self.sleepLabel.textAlignment = .center
        self.bodyView.addSubview(self.sleepLabel)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(pet: IlvStreaks.Pet, isAwake: Bool) {
        let changed = pet != self.pet || isAwake != self.isAwake
        self.pet = pet
        self.isAwake = isAwake
        if changed || self.builtSize != self.bounds.size {
            self.rebuild()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if self.builtSize != self.bounds.size {
            self.rebuild()
        }
    }

    /// A little hop, when something new is put on.
    func hop() {
        if UIAccessibility.isReduceMotionEnabled {
            return
        }
        let hop = CAKeyframeAnimation(keyPath: "transform.translation.y")
        hop.values = [0.0, -18.0, 0.0, -6.0, 0.0]
        hop.keyTimes = [0.0, 0.3, 0.6, 0.8, 1.0]
        hop.duration = 0.5
        hop.isAdditive = true
        self.bodyView.layer.add(hop, forKey: "hop")
    }

    private func rebuild() {
        let size = self.bounds.size
        self.builtSize = size
        guard size.width > 1.0, size.height > 1.0 else {
            return
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)

        // The pet keeps its 24 × 28 proportions, standing on its feet at the bottom with room for
        // a hat.
        let height = min(size.height * 0.8, size.width * 0.62 * 28.0 / 24.0)
        let width = height * 24.0 / 28.0
        let unit = width / 24.0
        let bodyFrame = CGRect(x: floor((size.width - width) / 2.0), y: floor(size.height - height - 2.0 * unit), width: width, height: height)
        self.bodyView.layer.removeAllAnimations()
        self.bodyView.transform = .identity
        // Breathing scales it from its feet.
        self.bodyView.layer.anchorPoint = CGPoint(x: 0.5, y: 1.0)
        self.bodyView.frame = bodyFrame
        self.shadowLayer.frame = CGRect(x: bodyFrame.minX + 5.5 * unit, y: bodyFrame.minY + 28.1 * unit, width: 13.0 * unit, height: 1.8 * unit)

        let palette = IlvStreakBadge.Palette(rawValue: self.pet.color) ?? .classic
        let colors = IlvStreakBadge.colors(palette)
        let bounds = CGRect(origin: CGPoint(), size: bodyFrame.size)
        let limbColor = ilvDarker(colors.outer[colors.outer.count / 2], 0.9)
        let ink = ilvDarker(colors.outer[0], 0.5)
        self.buildLimbs(unit: unit, bounds: bounds, color: limbColor.cgColor)
        self.buildFill(unit: unit, bounds: bounds, colors: colors)
        self.buildFace(unit: unit, bounds: bounds, ink: ink)

        for (category, label) in self.accessoryLabels {
            let id = category.value(self.pet)
            guard let choice = category.choices.first(where: { $0.id == id }), !choice.symbol.isEmpty else {
                label.isHidden = true
                continue
            }
            let place = IlvPetCategory.placement(category, id: id)
            let side = width * place.size
            label.isHidden = false
            label.text = choice.symbol
            label.font = UIFont.systemFont(ofSize: side * 0.86)
            label.transform = .identity
            label.frame = CGRect(x: place.center.x * unit - side / 2.0, y: place.center.y * height / 28.0 - side / 2.0, width: side, height: side)
            label.transform = CGAffineTransform(rotationAngle: place.angle)
        }
        // Things are drawn over the face, the hat over everything.
        if let face = self.accessoryLabels[.face], let hat = self.accessoryLabels[.hat] {
            self.bodyView.bringSubviewToFront(face)
            self.bodyView.bringSubviewToFront(hat)
        }

        self.sleepLabel.isHidden = self.isAwake
        self.sleepLabel.font = UIFont.systemFont(ofSize: width * 0.22)
        self.sleepLabel.frame = CGRect(x: width * 0.72, y: -width * 0.05, width: width * 0.3, height: width * 0.3)
        CATransaction.commit()

        self.startAnimations()
    }

    /// Arms and legs, behind the body.
    private func buildLimbs(unit: CGFloat, bounds: CGRect, color: CGColor) {
        self.limbsLayer.sublayers?.forEach { $0.removeFromSuperlayer() }
        self.limbsLayer.frame = bounds
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            return CGPoint(x: x * unit, y: y * unit)
        }
        func add(_ path: UIBezierPath, fill: CGColor?, lineWidth: CGFloat) {
            let layer = CAShapeLayer()
            layer.frame = bounds
            layer.path = path.cgPath
            layer.fillColor = fill ?? UIColor.clear.cgColor
            layer.strokeColor = fill == nil ? color : nil
            layer.lineWidth = lineWidth * unit
            layer.lineCap = .round
            self.limbsLayer.addSublayer(layer)
        }
        for side in [-1.0, 1.0] as [CGFloat] {
            // An arm hanging down, with a round hand.
            let arm = UIBezierPath()
            arm.move(to: p(12.0 + side * 7.4, 19.6))
            arm.addQuadCurve(to: p(12.0 + side * 9.7, 23.0), controlPoint: p(12.0 + side * 9.4, 21.0))
            add(arm, fill: nil, lineWidth: 1.7)
            add(UIBezierPath(ovalIn: ilvOval(12.0 + side * 9.7, 23.1, 1.05, 1.05, unit)), fill: color, lineWidth: 0.0)
            // A short leg and a foot, with a little shine on the toe.
            let x = 12.0 + side * 2.6
            let leg = UIBezierPath()
            leg.move(to: p(x, 25.0))
            leg.addLine(to: p(x, 28.0))
            add(leg, fill: nil, lineWidth: 2.1)
            add(UIBezierPath(ovalIn: ilvOval(x + side * 0.35, 28.6, 1.55, 0.85, unit)), fill: color, lineWidth: 0.0)
            add(UIBezierPath(ovalIn: ilvOval(x + side * 0.6, 28.35, 0.7, 0.3, unit)), fill: UIColor(white: 1.0, alpha: 0.25).cgColor, lineWidth: 0.0)
        }
    }

    /// The body: its colors from top to bottom, a light belly, darker edges and a shine on the
    /// upper left, so it looks round.
    private func buildFill(unit: CGFloat, bounds: CGRect, colors: IlvStreakBadge.Colors) {
        self.fillLayer.sublayers?.forEach { $0.removeFromSuperlayer() }
        self.fillLayer.frame = bounds
        self.fillMask.frame = bounds
        self.fillMask.path = ilvPetBodyPath(unit).cgPath

        let base = CAGradientLayer()
        base.frame = bounds
        base.colors = colors.outer.map { $0.cgColor }
        base.locations = colors.outerLocations.map { NSNumber(value: Double($0)) }
        self.fillLayer.addSublayer(base)

        let core = colors.core[0]
        let belly = CAGradientLayer()
        belly.type = .radial
        belly.frame = bounds
        belly.colors = [core.cgColor, core.withAlphaComponent(0.55).cgColor, core.withAlphaComponent(0.0).cgColor]
        belly.locations = [NSNumber(value: 0.0), NSNumber(value: 0.55), NSNumber(value: 1.0)]
        belly.startPoint = CGPoint(x: 0.5, y: 0.7)
        belly.endPoint = CGPoint(x: 0.9, y: 1.1)
        self.fillLayer.addSublayer(belly)

        // The whole body is well inside this ellipse, so its edge never shows.
        let shade = CAGradientLayer()
        shade.type = .radial
        shade.frame = bounds
        shade.colors = [UIColor(white: 0.0, alpha: 0.0).cgColor, UIColor(white: 0.0, alpha: 0.0).cgColor, UIColor(white: 0.0, alpha: 0.2).cgColor]
        shade.locations = [NSNumber(value: 0.0), NSNumber(value: 0.6), NSNumber(value: 1.0)]
        shade.startPoint = CGPoint(x: 0.42, y: 0.58)
        shade.endPoint = CGPoint(x: 1.02, y: 1.18)
        self.fillLayer.addSublayer(shade)

        let tilt = CATransform3DMakeRotation(-0.31, 0.0, 0.0, 1.0)
        let gloss = CAGradientLayer()
        gloss.type = .radial
        gloss.bounds = CGRect(x: 0.0, y: 0.0, width: 3.8 * unit, height: 6.4 * unit)
        gloss.position = CGPoint(x: 7.0 * unit, y: 15.8 * unit)
        gloss.transform = tilt
        gloss.colors = [UIColor(white: 1.0, alpha: 0.7).cgColor, UIColor(white: 1.0, alpha: 0.0).cgColor]
        gloss.startPoint = CGPoint(x: 0.5, y: 0.5)
        gloss.endPoint = CGPoint(x: 1.0, y: 1.0)
        self.fillLayer.addSublayer(gloss)

        let sparkle = CAShapeLayer()
        sparkle.bounds = CGRect(x: 0.0, y: 0.0, width: 0.9 * unit, height: 1.3 * unit)
        sparkle.position = CGPoint(x: 6.4 * unit, y: 14.6 * unit)
        sparkle.transform = tilt
        sparkle.path = UIBezierPath(ovalIn: sparkle.bounds).cgPath
        sparkle.fillColor = UIColor(white: 1.0, alpha: 0.75).cgColor
        self.fillLayer.addSublayer(sparkle)
    }

    /// Cheeks, brows, eyes and mouth.
    private func buildFace(unit: CGFloat, bounds: CGRect, ink: UIColor) {
        self.faceLayer.sublayers?.forEach { $0.removeFromSuperlayer() }
        self.faceLayer.frame = bounds
        self.eyeLayers = []
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            return CGPoint(x: x * unit, y: y * unit)
        }
        func shape(_ path: UIBezierPath, frame: CGRect, fill: CGColor?, stroke: CGColor?, lineWidth: CGFloat) -> CAShapeLayer {
            let layer = CAShapeLayer()
            layer.frame = frame
            layer.path = path.cgPath
            layer.fillColor = fill ?? UIColor.clear.cgColor
            layer.strokeColor = stroke
            layer.lineWidth = lineWidth * unit
            layer.lineCap = .round
            layer.lineJoin = .round
            return layer
        }

        for x in [6.6, 17.4] as [CGFloat] {
            let cheek = CAGradientLayer()
            cheek.type = .radial
            cheek.frame = ilvOval(x, 21.0, 1.7, 1.1, unit)
            cheek.colors = [ilvRGB(0xFF4F7A, alpha: 0.55).cgColor, ilvRGB(0xFF4F7A, alpha: 0.0).cgColor]
            cheek.startPoint = CGPoint(x: 0.5, y: 0.5)
            cheek.endPoint = CGPoint(x: 1.0, y: 1.0)
            self.faceLayer.addSublayer(cheek)
        }

        // Brows, a little higher at the inner ends: friendly, not cross.
        for side in [-1.0, 1.0] as [CGFloat] {
            let brow = UIBezierPath()
            brow.move(to: p(12.0 + side * 4.1, 13.9))
            brow.addQuadCurve(to: p(12.0 + side * 1.3, 13.5), controlPoint: p(12.0 + side * 2.7, 12.7))
            self.faceLayer.addSublayer(shape(brow, frame: bounds, fill: nil, stroke: ink.cgColor, lineWidth: 0.75))
        }

        // Each eye in its own box, 4.4 × 5.1 units around its middle, so it can blink.
        let eyeBox = CGRect(x: 0.0, y: 0.0, width: 4.4 * unit, height: 5.1 * unit)
        func inEye(_ dx: CGFloat, _ dy: CGFloat, _ rx: CGFloat, _ ry: CGFloat) -> CGRect {
            return ilvOval(2.2 + dx, 2.55 + dy, rx, ry, unit)
        }
        for side in [-1.0, 1.0] as [CGFloat] {
            let eye = CALayer()
            eye.bounds = eyeBox
            eye.position = p(12.0 + side * 2.5, 17.4)
            if self.isAwake {
                let whiteMask = CAShapeLayer()
                whiteMask.frame = eyeBox
                whiteMask.path = UIBezierPath(ovalIn: eyeBox).cgPath
                let white = CAGradientLayer()
                white.frame = eyeBox
                white.colors = [ilvRGB(0xE6DDEB).cgColor, UIColor.white.cgColor]
                white.locations = [NSNumber(value: 0.0), NSNumber(value: 0.45)]
                white.mask = whiteMask
                eye.addSublayer(white)
                eye.addSublayer(shape(UIBezierPath(ovalIn: eyeBox), frame: eyeBox, fill: nil, stroke: ink.withAlphaComponent(0.35).cgColor, lineWidth: 0.15))

                // Looking a little inwards, at you.
                let inward = -side * 0.25
                let irisFrame = inEye(inward, 0.5, 1.55, 1.7)
                let irisBox = CGRect(origin: CGPoint(), size: irisFrame.size)
                let irisMask = CAShapeLayer()
                irisMask.frame = irisBox
                irisMask.path = UIBezierPath(ovalIn: irisBox).cgPath
                let iris = CAGradientLayer()
                iris.type = .radial
                iris.frame = irisFrame
                // Wide enough to cover the whole iris; the outer stops keep its dark rim.
                iris.colors = [ilvRGB(0xC98A45).cgColor, ilvRGB(0x7A3E17).cgColor, ilvRGB(0x3A1608).cgColor, ilvRGB(0x3A1608).cgColor]
                iris.locations = [NSNumber(value: 0.0), NSNumber(value: 0.465), NSNumber(value: 0.846), NSNumber(value: 1.0)]
                iris.startPoint = CGPoint(x: 0.5, y: 0.62)
                iris.endPoint = CGPoint(x: 1.15, y: 1.27)
                iris.mask = irisMask
                eye.addSublayer(iris)

                eye.addSublayer(shape(UIBezierPath(ovalIn: inEye(inward, 0.6, 0.85, 0.92)), frame: eyeBox, fill: ilvRGB(0x140603).cgColor, stroke: nil, lineWidth: 0.0))
                eye.addSublayer(shape(UIBezierPath(ovalIn: inEye(inward - 0.55, -0.15, 0.5, 0.55)), frame: eyeBox, fill: UIColor.white.cgColor, stroke: nil, lineWidth: 0.0))
                eye.addSublayer(shape(UIBezierPath(ovalIn: inEye(inward + 0.6, 1.35, 0.2, 0.2)), frame: eyeBox, fill: UIColor(white: 1.0, alpha: 0.9).cgColor, stroke: nil, lineWidth: 0.0))
            } else {
                // Asleep: closed eyes, curved down.
                let lid = UIBezierPath()
                lid.move(to: CGPoint(x: 0.7 * unit, y: 2.75 * unit))
                lid.addQuadCurve(to: CGPoint(x: 3.7 * unit, y: 2.75 * unit), controlPoint: CGPoint(x: 2.2 * unit, y: 4.35 * unit))
                eye.addSublayer(shape(lid, frame: eyeBox, fill: nil, stroke: ink.cgColor, lineWidth: 0.6))
            }
            self.faceLayer.addSublayer(eye)
            self.eyeLayers.append(eye)
        }

        let mouthColor = ilvRGB(0x5B1219).cgColor
        if self.isAwake {
            // Open and smiling, with the tongue showing.
            let mouth = UIBezierPath()
            mouth.move(to: p(10.0, 21.2))
            mouth.addQuadCurve(to: p(14.0, 21.2), controlPoint: p(12.0, 21.7))
            mouth.addCurve(to: p(12.0, 24.4), controlPoint1: p(14.1, 23.2), controlPoint2: p(13.1, 24.4))
            mouth.addCurve(to: p(10.0, 21.2), controlPoint1: p(10.9, 24.4), controlPoint2: p(9.9, 23.2))
            mouth.close()
            self.faceLayer.addSublayer(shape(mouth, frame: bounds, fill: mouthColor, stroke: mouthColor, lineWidth: 0.25))
            let tongueMask = CAShapeLayer()
            tongueMask.frame = bounds
            tongueMask.path = mouth.cgPath
            let tongue = shape(UIBezierPath(ovalIn: ilvOval(12.3, 24.0, 1.35, 1.0, unit)), frame: bounds, fill: ilvRGB(0xFF6B84).cgColor, stroke: nil, lineWidth: 0.0)
            tongue.mask = tongueMask
            self.faceLayer.addSublayer(tongue)
        } else {
            self.faceLayer.addSublayer(shape(UIBezierPath(ovalIn: ilvOval(12.0, 22.4, 0.55, 0.65, unit)), frame: bounds, fill: mouthColor, stroke: nil, lineWidth: 0.0))
        }
    }

    private func paced(_ animation: CAAnimation) {
        if #available(iOS 15.0, *) {
            animation.preferredFrameRateRange = CAFrameRateRange(minimum: 20.0, maximum: 30.0, preferred: 30.0)
        }
    }

    private func startAnimations() {
        if UIAccessibility.isReduceMotionEnabled {
            return
        }
        let breathe = CABasicAnimation(keyPath: "transform.scale.y")
        breathe.fromValue = 1.0
        breathe.toValue = self.isAwake ? 1.04 : 1.02
        breathe.duration = self.isAwake ? 1.3 : 2.2
        breathe.autoreverses = true
        breathe.repeatCount = .infinity
        breathe.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        breathe.isRemovedOnCompletion = false
        self.paced(breathe)
        self.bodyView.layer.add(breathe, forKey: "breathe")

        let sway = CABasicAnimation(keyPath: "transform.rotation.z")
        sway.fromValue = -0.025
        sway.toValue = 0.025
        sway.duration = 2.1
        sway.autoreverses = true
        sway.repeatCount = .infinity
        sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        sway.isRemovedOnCompletion = false
        self.paced(sway)
        self.bodyView.layer.add(sway, forKey: "sway")

        if self.isAwake {
            for eye in self.eyeLayers {
                let blink = CAKeyframeAnimation(keyPath: "transform.scale.y")
                blink.values = [1.0, 1.0, 0.1, 1.0]
                blink.keyTimes = [0.0, 0.93, 0.965, 1.0]
                blink.duration = 4.2
                blink.repeatCount = .infinity
                blink.isRemovedOnCompletion = false
                self.paced(blink)
                eye.add(blink, forKey: "blink")
            }
        }
    }
}

// MARK: - A choice tile

private final class IlvPetChoiceButton: UIButton {
    let choice: IlvPetChoice
    let category: IlvPetCategory
    private let symbolView = UIImageView()
    private let symbolLabel = UILabel()
    private let nameLabel = UILabel()
    private let lockLabel = UILabel()

    init(choice: IlvPetChoice, category: IlvPetCategory) {
        self.choice = choice
        self.category = category
        super.init(frame: CGRect())
        self.layer.cornerRadius = 16.0
        self.layer.borderWidth = 2.0
        self.symbolView.contentMode = .center
        self.symbolLabel.textAlignment = .center
        self.symbolLabel.font = UIFont.systemFont(ofSize: 30.0)
        self.nameLabel.textAlignment = .center
        self.nameLabel.font = UIFont.systemFont(ofSize: 12.0, weight: .medium)
        self.nameLabel.adjustsFontSizeToFitWidth = true
        self.nameLabel.minimumScaleFactor = 0.7
        self.lockLabel.textAlignment = .center
        self.lockLabel.font = UIFont.systemFont(ofSize: 11.0, weight: .semibold)
        self.lockLabel.layer.cornerRadius = 8.0
        self.lockLabel.layer.masksToBounds = true
        for view in [self.symbolView, self.symbolLabel, self.nameLabel, self.lockLabel] as [UIView] {
            view.isUserInteractionEnabled = false
            self.addSubview(view)
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func update(theme: PresentationTheme, selected: Bool, days: Int) {
        let locked = days < self.choice.days
        self.backgroundColor = theme.list.itemBlocksBackgroundColor
        self.layer.borderColor = selected ? theme.list.itemAccentColor.cgColor : UIColor.clear.cgColor
        self.nameLabel.text = self.choice.title
        self.nameLabel.textColor = theme.list.itemPrimaryTextColor
        if self.category == .color {
            let palette = IlvStreakBadge.Palette(rawValue: self.choice.id) ?? .classic
            self.symbolView.image = IlvStreakBadge.image(count: 0, active: true, fontSize: 30.0, style: theme.overallDarkAppearance ? .dark : .light, palette: palette, showsCount: false)
            self.symbolLabel.text = nil
        } else {
            self.symbolView.image = nil
            self.symbolLabel.text = self.choice.symbol.isEmpty ? "—" : self.choice.symbol
            self.symbolLabel.textColor = theme.list.itemSecondaryTextColor
        }
        self.symbolView.alpha = locked ? 0.35 : 1.0
        self.symbolLabel.alpha = locked ? 0.35 : 1.0
        self.lockLabel.isHidden = !locked
        self.lockLabel.text = "🔒 " + ilvPetT("с \(self.choice.days) дн.", "day \(self.choice.days)")
        self.lockLabel.textColor = theme.list.itemSecondaryTextColor
        self.lockLabel.backgroundColor = theme.list.blocksBackgroundColor
        self.accessibilityLabel = self.choice.title
        self.accessibilityTraits = selected ? [.button, .selected] : (locked ? [.button, .notEnabled] : .button)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = self.bounds.size
        self.symbolView.frame = CGRect(x: 0.0, y: 8.0, width: size.width, height: size.height - 34.0)
        self.symbolLabel.frame = self.symbolView.frame
        self.nameLabel.frame = CGRect(x: 4.0, y: size.height - 24.0, width: size.width - 8.0, height: 16.0)
        let lockWidth = min(size.width - 8.0, 70.0)
        self.lockLabel.frame = CGRect(x: floor((size.width - lockWidth) / 2.0), y: floor(size.height * 0.36 - 8.0), width: lockWidth, height: 16.0)
    }

    func shake() {
        let shake = CAKeyframeAnimation(keyPath: "transform.translation.x")
        shake.values = [0.0, -6.0, 6.0, -4.0, 4.0, 0.0]
        shake.duration = 0.35
        shake.isAdditive = true
        self.layer.add(shake, forKey: "shake")
    }
}

// MARK: - The screen

final class IlvStreakPetController: ViewController {
    private let context: AccountContext
    private let peerId: EnginePeer.Id
    private let peerName: String
    private var presentationData: PresentationData

    private var node: IlvStreakPetNode {
        return self.displayNode as! IlvStreakPetNode
    }

    init(context: AccountContext, peerId: EnginePeer.Id, peerName: String) {
        self.context = context
        self.peerId = peerId
        self.peerName = peerName
        self.presentationData = context.sharedContext.currentPresentationData.with { $0 }
        super.init(navigationBarPresentationData: NavigationBarPresentationData(presentationData: self.presentationData))
        self.statusBar.statusBarStyle = self.presentationData.theme.rootController.statusBarStyle.style
        self.title = ilvPetT("Огонёк", "Flame")
    }

    required init(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func loadDisplayNode() {
        self.displayNode = IlvStreakPetNode(context: self.context, presentationData: self.presentationData, peerId: self.peerId, peerName: self.peerName, rename: { [weak self] in
            self?.rename()
        })
        self.displayNodeDidLoad()
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        self.node.update(layout: layout, navigationHeight: self.navigationLayout(layout: layout).navigationFrame.maxY)
    }

    private func rename() {
        let peerId = self.peerId
        let current = IlvStreaks.pet(peerId: peerId)
        let alert = UIAlertController(title: ilvPetT("Имя огонька", "Flame's name"), message: ilvPetT("Видно только вам.", "Only you see it."), preferredStyle: .alert)
        alert.addTextField(configurationHandler: { field in
            field.text = current.name
            field.placeholder = ilvPetT("Огонёк", "Flame")
            field.autocapitalizationType = .sentences
            field.clearButtonMode = .whileEditing
        })
        alert.addAction(UIAlertAction(title: self.presentationData.strings.Common_Cancel, style: .cancel, handler: nil))
        alert.addAction(UIAlertAction(title: self.presentationData.strings.Common_Done, style: .default, handler: { [weak alert] _ in
            var pet = IlvStreaks.pet(peerId: peerId)
            let text = (alert?.textFields?.first?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            pet.name = String(text.prefix(24))
            IlvStreaks.setPet(pet, peerId: peerId)
        }))
        self.context.sharedContext.applicationBindings.presentNativeController(alert)
    }
}

private final class IlvStreakPetNode: ASDisplayNode {
    private let context: AccountContext
    private let presentationData: PresentationData
    private let peerId: EnginePeer.Id
    private let peerName: String
    private let rename: () -> Void

    private let scrollView = UIScrollView()
    private let glowLayer = CAGradientLayer()
    private let daysTitleLabel = UILabel()
    private let daysLabel = UILabel()
    private let levelBadge = UILabel()
    private let nameButton = UIButton(type: .system)
    private let bubbleLabel = IlvPaddedLabel()
    private let petView = IlvFlamePetView()
    private let levelCard = UIView()
    private let levelTitleLabel = UILabel()
    private let levelProgressTrack = UIView()
    private let levelProgressFill = CAGradientLayer()
    private let levelHintLabel = UILabel()
    private let todayCard = UIView()
    private let todayTitleLabel = UILabel()
    private var todayRows: [(mark: UILabel, title: UILabel, subtitle: UILabel)] = []
    private let segmented = UISegmentedControl()
    private var choiceButtons: [IlvPetChoiceButton] = []
    private let footerLabel = UILabel()

    private var category: IlvPetCategory = .color
    private var days = 0
    private var isActiveToday = false
    private var wrote: (mine: Bool, theirs: Bool) = (false, false)
    private var pet = IlvStreaks.Pet()
    private var layoutState: (layout: ContainerViewLayout, navigationHeight: CGFloat)?
    private var observer: NSObjectProtocol?

    init(context: AccountContext, presentationData: PresentationData, peerId: EnginePeer.Id, peerName: String, rename: @escaping () -> Void) {
        self.context = context
        self.presentationData = presentationData
        self.peerId = peerId
        self.peerName = peerName
        self.rename = rename
        super.init()
        self.backgroundColor = presentationData.theme.list.blocksBackgroundColor
    }

    deinit {
        if let observer = self.observer {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    override func didLoad() {
        super.didLoad()
        let theme = self.presentationData.theme

        self.scrollView.alwaysBounceVertical = true
        self.scrollView.showsVerticalScrollIndicator = false
        self.scrollView.contentInsetAdjustmentBehavior = .never
        self.view.addSubview(self.scrollView)

        self.glowLayer.type = .radial
        self.glowLayer.startPoint = CGPoint(x: 0.5, y: 0.5)
        self.glowLayer.endPoint = CGPoint(x: 1.0, y: 1.0)
        self.scrollView.layer.addSublayer(self.glowLayer)

        self.daysTitleLabel.text = ilvPetT("Дней подряд", "Streak days")
        self.daysTitleLabel.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
        self.daysTitleLabel.textColor = theme.list.itemPrimaryTextColor
        self.daysLabel.font = UIFont.systemFont(ofSize: 64.0, weight: .heavy)
        self.daysLabel.textColor = theme.list.itemPrimaryTextColor
        self.levelBadge.font = UIFont.systemFont(ofSize: 14.0, weight: .bold)
        self.levelBadge.textColor = .white
        self.levelBadge.textAlignment = .center
        self.levelBadge.layer.cornerRadius = 14.0
        self.levelBadge.layer.masksToBounds = true

        self.nameButton.titleLabel?.font = UIFont.systemFont(ofSize: 20.0, weight: .bold)
        self.nameButton.setTitleColor(theme.list.itemPrimaryTextColor, for: .normal)
        self.nameButton.backgroundColor = theme.list.itemBlocksBackgroundColor
        self.nameButton.layer.cornerRadius = 20.0
        self.nameButton.addTarget(self, action: #selector(self.namePressed), for: .touchUpInside)

        self.bubbleLabel.font = UIFont.systemFont(ofSize: 15.0, weight: .semibold)
        self.bubbleLabel.textColor = theme.list.itemPrimaryTextColor
        self.bubbleLabel.backgroundColor = theme.list.itemBlocksBackgroundColor
        self.bubbleLabel.textAlignment = .center
        self.bubbleLabel.numberOfLines = 2
        self.bubbleLabel.layer.cornerRadius = 18.0
        self.bubbleLabel.layer.masksToBounds = true

        for card in [self.levelCard, self.todayCard] {
            card.backgroundColor = theme.list.itemBlocksBackgroundColor
            card.layer.cornerRadius = 20.0
        }
        self.levelTitleLabel.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
        self.levelTitleLabel.textColor = theme.list.itemPrimaryTextColor
        self.levelProgressTrack.backgroundColor = theme.list.blocksBackgroundColor
        self.levelProgressTrack.layer.cornerRadius = 7.0
        self.levelProgressTrack.layer.masksToBounds = true
        self.levelProgressFill.startPoint = CGPoint(x: 0.0, y: 0.5)
        self.levelProgressFill.endPoint = CGPoint(x: 1.0, y: 0.5)
        self.levelProgressFill.cornerRadius = 7.0
        self.levelProgressTrack.layer.addSublayer(self.levelProgressFill)
        self.levelHintLabel.font = UIFont.systemFont(ofSize: 14.0)
        self.levelHintLabel.textColor = theme.list.itemSecondaryTextColor
        self.levelHintLabel.numberOfLines = 2
        for view in [self.levelTitleLabel, self.levelProgressTrack, self.levelHintLabel] as [UIView] {
            self.levelCard.addSubview(view)
        }

        self.todayTitleLabel.text = ilvPetT("Сегодня", "Today")
        self.todayTitleLabel.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
        self.todayTitleLabel.textColor = theme.list.itemPrimaryTextColor
        self.todayCard.addSubview(self.todayTitleLabel)
        for _ in 0 ..< 2 {
            let mark = UILabel()
            mark.textAlignment = .center
            mark.font = UIFont.systemFont(ofSize: 15.0, weight: .bold)
            mark.layer.cornerRadius = 14.0
            mark.layer.masksToBounds = true
            let title = UILabel()
            title.font = UIFont.systemFont(ofSize: 16.0, weight: .medium)
            title.textColor = theme.list.itemPrimaryTextColor
            let subtitle = UILabel()
            subtitle.font = UIFont.systemFont(ofSize: 14.0)
            subtitle.textColor = theme.list.itemSecondaryTextColor
            for view in [mark, title, subtitle] {
                self.todayCard.addSubview(view)
            }
            self.todayRows.append((mark, title, subtitle))
        }

        for (index, category) in IlvPetCategory.allCases.enumerated() {
            self.segmented.insertSegment(withTitle: category.title, at: index, animated: false)
        }
        self.segmented.selectedSegmentIndex = 0
        self.segmented.addTarget(self, action: #selector(self.categoryChanged), for: .valueChanged)

        self.footerLabel.text = ilvPetT("Огонёк, его имя и наряды видны только вам: всё хранится на этом телефоне и никуда не отправляется. Новые цвета и наряды открываются, пока стрик растёт.", "The flame, its name and outfits are only visible to you: everything stays on this phone and is never sent. New colors and outfits unlock as the streak grows.")
        self.footerLabel.font = UIFont.systemFont(ofSize: 13.0)
        self.footerLabel.textColor = theme.list.itemSecondaryTextColor
        self.footerLabel.numberOfLines = 0

        for view in [self.daysTitleLabel, self.daysLabel, self.levelBadge, self.bubbleLabel, self.petView, self.nameButton, self.levelCard, self.todayCard, self.segmented, self.footerLabel] as [UIView] {
            self.scrollView.addSubview(view)
        }

        self.rebuildChoices()
        self.reload()
        self.observer = NotificationCenter.default.addObserver(forName: IlvStreaks.didChangeNotification, object: nil, queue: .main, using: { [weak self] _ in
            self?.reload()
        })
    }

    @objc private func namePressed() {
        self.rename()
    }

    @objc private func categoryChanged() {
        self.category = IlvPetCategory(rawValue: self.segmented.selectedSegmentIndex) ?? .color
        self.rebuildChoices()
        self.updateChoices()
        self.relayout()
    }

    @objc private func choicePressed(_ sender: IlvPetChoiceButton) {
        if self.days < sender.choice.days {
            sender.shake()
            return
        }
        var pet = IlvStreaks.pet(peerId: self.peerId)
        sender.category.set(sender.choice.id, in: &pet)
        IlvStreaks.setPet(pet, peerId: self.peerId)
        self.pet = pet
        self.updateChoices()
        self.updatePet()
        self.petView.hop()
    }

    private func rebuildChoices() {
        for button in self.choiceButtons {
            button.removeFromSuperview()
        }
        self.choiceButtons = self.category.choices.map { choice in
            let button = IlvPetChoiceButton(choice: choice, category: self.category)
            button.addTarget(self, action: #selector(self.choicePressed(_:)), for: .touchUpInside)
            self.scrollView.addSubview(button)
            return button
        }
    }

    private func reload() {
        let info = IlvStreaks.info(account: self.context.account, peerId: self.peerId)
        self.days = info?.count ?? 0
        self.isActiveToday = info?.isActiveToday ?? false
        self.wrote = IlvStreaks.wroteToday(peerId: self.peerId)
        self.pet = IlvStreaks.pet(peerId: self.peerId)
        self.updateTexts()
        self.updateChoices()
        self.updatePet()
        self.relayout()
    }

    private func updatePet() {
        let palette = IlvStreakBadge.Palette(rawValue: self.pet.color) ?? .classic
        let colors = IlvStreakBadge.colors(palette)
        self.petView.update(pet: self.pet, isAwake: self.isActiveToday)
        self.glowLayer.colors = [colors.outer[colors.outer.count / 2].withAlphaComponent(0.32).cgColor, colors.outer[colors.outer.count / 2].withAlphaComponent(0.0).cgColor]
        self.levelBadge.backgroundColor = colors.number
        self.levelProgressFill.colors = [colors.outer[0].cgColor, colors.outer[colors.outer.count - 1].cgColor]
        let name = self.pet.name.isEmpty ? ilvPetT("Огонёк", "Flame") : self.pet.name
        self.nameButton.setTitle(name + " ✏️", for: .normal)
    }

    private func updateTexts() {
        let theme = self.presentationData.theme
        self.daysLabel.text = "\(self.days)"
        let level = ilvPetLevel(days: self.days)
        self.levelBadge.text = ilvPetT("Ур. \(level)", "Lv \(level)")
        self.levelTitleLabel.text = ilvPetT("Уровень \(level)", "Level \(level)")
        if level < ilvPetLevelDays.count {
            let from = ilvPetLevelDays[level - 1]
            let to = ilvPetLevelDays[level]
            self.levelHintLabel.text = ilvPetT("\(self.days) из \(to) дней · до уровня \(level + 1) осталось \(to - self.days) дн.", "\(self.days) of \(to) days · \(to - self.days) more to level \(level + 1)")
            self.levelProgress = CGFloat(self.days - from) / CGFloat(max(1, to - from))
        } else {
            self.levelHintLabel.text = ilvPetT("Высший уровень. Так держать!", "Top level. Keep it going!")
            self.levelProgress = 1.0
        }

        if self.days == 0 {
            self.bubbleLabel.text = ilvPetT("Стрик закончился. Пишите друг другу каждый день, чтобы зажечь новый", "The streak is over. Write to each other every day to light a new one")
        } else if self.isActiveToday {
            self.bubbleLabel.text = ilvPetT("Сегодня вы оба написали, огонёк горит!", "You both wrote today, the flame is burning!")
        } else {
            self.bubbleLabel.text = ilvPetT("Напишите друг другу до полуночи, или огонёк погаснет", "Write to each other before midnight or the flame goes out")
        }

        let name = self.peerName.isEmpty ? ilvPetT("Собеседник", "Them") : self.peerName
        let rows: [(String, Bool)] = [(ilvPetT("Вы", "You"), self.wrote.mine), (name, self.wrote.theirs)]
        for (row, value) in zip(self.todayRows, rows) {
            row.title.text = value.0
            row.subtitle.text = value.1 ? ilvPetT("есть сообщение", "wrote today") : ilvPetT("сообщений ещё нет", "nothing yet")
            row.mark.text = value.1 ? "✓" : ""
            row.mark.textColor = .white
            row.mark.backgroundColor = value.1 ? theme.list.itemAccentColor : theme.list.blocksBackgroundColor
        }
    }

    private var levelProgress: CGFloat = 0.0

    private func updateChoices() {
        let selected = self.category.value(self.pet)
        for button in self.choiceButtons {
            button.update(theme: self.presentationData.theme, selected: button.choice.id == selected, days: self.days)
        }
    }

    func update(layout: ContainerViewLayout, navigationHeight: CGFloat) {
        self.layoutState = (layout, navigationHeight)
        self.relayout()
    }

    private func relayout() {
        guard let state = self.layoutState, self.isNodeLoaded else {
            return
        }
        let layout = state.layout
        let navigationHeight = state.navigationHeight
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer {
            CATransaction.commit()
        }
        let size = layout.size
        self.scrollView.frame = CGRect(origin: CGPoint(), size: size)
        let inset = 16.0 + max(layout.safeInsets.left, layout.safeInsets.right)
        let width = min(size.width - inset * 2.0, 600.0)
        let left = floor((size.width - width) / 2.0)
        var y = navigationHeight + 12.0

        self.daysTitleLabel.frame = CGRect(x: left, y: y, width: width - 90.0, height: 22.0)
        let badgeWidth = (self.levelBadge.text as NSString?)?.size(withAttributes: [.font: self.levelBadge.font as Any]).width ?? 40.0
        self.levelBadge.frame = CGRect(x: left + width - ceil(badgeWidth) - 24.0, y: y + 20.0, width: ceil(badgeWidth) + 24.0, height: 28.0)
        y += 22.0
        self.daysLabel.frame = CGRect(x: left, y: y, width: width - 100.0, height: 72.0)
        y += 80.0

        let bubbleSize = self.bubbleLabel.sizeThatFits(CGSize(width: width - 40.0, height: 100.0))
        let bubbleWidth = min(width, ceil(bubbleSize.width))
        self.bubbleLabel.frame = CGRect(x: floor((size.width - bubbleWidth) / 2.0), y: y, width: bubbleWidth, height: max(36.0, ceil(bubbleSize.height)))
        y = self.bubbleLabel.frame.maxY + 4.0

        let petHeight: CGFloat = min(280.0, max(200.0, size.height * 0.3))
        self.petView.frame = CGRect(x: left, y: y, width: width, height: petHeight)
        self.glowLayer.frame = CGRect(x: size.width / 2.0 - petHeight * 0.75, y: y + petHeight * 0.5 - petHeight * 0.75, width: petHeight * 1.5, height: petHeight * 1.5)
        y += petHeight + 6.0

        // The title's own width and room around it.
        let nameTextWidth = self.nameButton.titleLabel?.sizeThatFits(CGSize(width: width, height: 40.0)).width ?? 100.0
        let nameWidth = min(width, max(120.0, ceil(nameTextWidth) + 32.0))
        self.nameButton.frame = CGRect(x: floor((size.width - nameWidth) / 2.0), y: y, width: nameWidth, height: 40.0)
        y += 40.0 + 20.0

        self.levelCard.frame = CGRect(x: left, y: y, width: width, height: 104.0)
        self.levelTitleLabel.frame = CGRect(x: 16.0, y: 14.0, width: width - 32.0, height: 22.0)
        self.levelProgressTrack.frame = CGRect(x: 16.0, y: 44.0, width: width - 32.0, height: 14.0)
        self.levelProgressFill.frame = CGRect(x: 0.0, y: 0.0, width: max(14.0, (width - 32.0) * min(1.0, max(0.0, self.levelProgress))), height: 14.0)
        self.levelHintLabel.frame = CGRect(x: 16.0, y: 64.0, width: width - 32.0, height: 36.0)
        y += 104.0 + 12.0

        self.todayCard.frame = CGRect(x: left, y: y, width: width, height: 148.0)
        self.todayTitleLabel.frame = CGRect(x: 16.0, y: 14.0, width: width - 32.0, height: 22.0)
        for (index, row) in self.todayRows.enumerated() {
            let rowY = 46.0 + CGFloat(index) * 48.0
            row.mark.frame = CGRect(x: 16.0, y: rowY + 6.0, width: 28.0, height: 28.0)
            row.title.frame = CGRect(x: 56.0, y: rowY, width: width - 72.0, height: 20.0)
            row.subtitle.frame = CGRect(x: 56.0, y: rowY + 20.0, width: width - 72.0, height: 18.0)
        }
        y += 148.0 + 20.0

        self.segmented.frame = CGRect(x: left, y: y, width: width, height: 34.0)
        y += 34.0 + 12.0

        let columns = width > 420.0 ? 5 : 4
        let spacing: CGFloat = 10.0
        let tileWidth = floor((width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
        let tileHeight = tileWidth + 18.0
        for (index, button) in self.choiceButtons.enumerated() {
            let column = index % columns
            let row = index / columns
            button.frame = CGRect(x: left + CGFloat(column) * (tileWidth + spacing), y: y + CGFloat(row) * (tileHeight + spacing), width: tileWidth, height: tileHeight)
        }
        let rows = (self.choiceButtons.count + columns - 1) / columns
        y += CGFloat(rows) * (tileHeight + spacing) + 8.0

        let footerSize = self.footerLabel.sizeThatFits(CGSize(width: width - 16.0, height: 400.0))
        self.footerLabel.frame = CGRect(x: left + 8.0, y: y, width: width - 16.0, height: ceil(footerSize.height))
        y += ceil(footerSize.height) + 24.0 + layout.intrinsicInsets.bottom

        self.scrollView.contentSize = CGSize(width: size.width, height: y)
    }
}

/// A label with room around its text, for the flame's speech bubble.
private final class IlvPaddedLabel: UILabel {
    private let padding = UIEdgeInsets(top: 8.0, left: 16.0, bottom: 8.0, right: 16.0)

    override func drawText(in rect: CGRect) {
        super.drawText(in: rect.inset(by: self.padding))
    }

    override func sizeThatFits(_ size: CGSize) -> CGSize {
        let inner = super.sizeThatFits(CGSize(width: max(0.0, size.width - self.padding.left - self.padding.right), height: size.height))
        return CGSize(width: inner.width + self.padding.left + self.padding.right, height: inner.height + self.padding.top + self.padding.bottom)
    }
}
