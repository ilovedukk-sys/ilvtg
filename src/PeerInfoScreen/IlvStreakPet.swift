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
            return (CGPoint(x: 12.0, y: 16.6), 0.6, 0.0)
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

/// The big flame with a face, and what it wears. It breathes and blinks unless Reduce Motion is
/// on; asleep, with closed eyes, while today does not count yet.
private final class IlvFlamePetView: UIView {
    private let shadowView = UIView()
    private let bodyView = UIView()
    private let outerGradient = CAGradientLayer()
    private let outerMask = CAShapeLayer()
    private let coreGradient = CAGradientLayer()
    private let coreMask = CAShapeLayer()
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
        self.shadowView.backgroundColor = UIColor(white: 0.0, alpha: 0.12)
        self.addSubview(self.shadowView)
        self.addSubview(self.bodyView)
        self.outerGradient.mask = self.outerMask
        self.coreGradient.mask = self.coreMask
        self.bodyView.layer.addSublayer(self.outerGradient)
        self.bodyView.layer.addSublayer(self.coreGradient)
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

        // The flame keeps its 24 × 28 proportions, standing on the bottom with room for a hat.
        let height = min(size.height * 0.8, size.width * 0.62 * 28.0 / 24.0)
        let width = height * 24.0 / 28.0
        let bodyFrame = CGRect(x: floor((size.width - width) / 2.0), y: size.height - height - 14.0, width: width, height: height)
        self.bodyView.layer.removeAllAnimations()
        self.bodyView.transform = .identity
        // Breathing scales it from its feet.
        self.bodyView.layer.anchorPoint = CGPoint(x: 0.5, y: 1.0)
        self.bodyView.frame = bodyFrame
        let unit = width / 24.0
        let scale = CGAffineTransform(scaleX: unit, y: height / 28.0)

        self.shadowView.frame = CGRect(x: bodyFrame.midX - width * 0.32, y: bodyFrame.maxY - 6.0, width: width * 0.64, height: 14.0)
        self.shadowView.layer.cornerRadius = 7.0

        let palette = IlvStreakBadge.Palette(rawValue: self.pet.color) ?? .classic
        let colors = IlvStreakBadge.colors(palette)
        let (outer, core) = IlvStreakBadge.flamePaths()
        outer.apply(scale)
        core.apply(scale)
        let bounds = CGRect(origin: CGPoint(), size: bodyFrame.size)
        self.outerGradient.frame = bounds
        self.outerGradient.colors = colors.outer.map { $0.cgColor }
        self.outerGradient.locations = colors.outerLocations.map { NSNumber(value: Double($0)) }
        self.outerMask.frame = bounds
        self.outerMask.path = outer.cgPath
        self.coreGradient.frame = bounds
        self.coreGradient.colors = colors.core.map { $0.cgColor }
        self.coreGradient.startPoint = CGPoint(x: 0.5, y: 14.3 / 28.0)
        self.coreGradient.endPoint = CGPoint(x: 0.5, y: 1.0)
        self.coreMask.frame = bounds
        self.coreMask.path = core.cgPath

        self.buildFace(unit: unit, size: bodyFrame.size)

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

    /// Eyes, cheeks and a smile, in the flame's box.
    private func buildFace(unit: CGFloat, size: CGSize) {
        self.faceLayer.sublayers?.forEach { $0.removeFromSuperlayer() }
        self.faceLayer.frame = CGRect(origin: CGPoint(), size: size)
        self.eyeLayers = []
        let dark = UIColor(red: 0.27, green: 0.12, blue: 0.08, alpha: 1.0).cgColor
        let vertical = size.height / 28.0

        // Solid dark ovals with two highlights, the usual cute look; no whites, so the pet never
        // looks cross-eyed whatever its size.
        let eyeColor = UIColor(red: 0.14, green: 0.06, blue: 0.05, alpha: 1.0).cgColor
        let eyeSize = CGSize(width: 2.6 * unit, height: 3.4 * unit)
        for x in [9.2, 14.8] as [CGFloat] {
            let eye = CALayer()
            eye.bounds = CGRect(origin: CGPoint(), size: eyeSize)
            eye.position = CGPoint(x: x * unit, y: 16.4 * vertical)
            if self.isAwake {
                let iris = CAShapeLayer()
                iris.path = UIBezierPath(ovalIn: eye.bounds).cgPath
                iris.fillColor = eyeColor
                eye.addSublayer(iris)
                let big = eyeSize.width * 0.44
                let small = eyeSize.width * 0.2
                for rect in [
                    CGRect(x: eyeSize.width * 0.46, y: eyeSize.height * 0.12, width: big, height: big),
                    CGRect(x: eyeSize.width * 0.2, y: eyeSize.height * 0.62, width: small, height: small)
                ] {
                    let shine = CAShapeLayer()
                    shine.path = UIBezierPath(ovalIn: rect).cgPath
                    shine.fillColor = UIColor.white.cgColor
                    eye.addSublayer(shine)
                }
            } else {
                // Asleep: closed eyes, curved down.
                let lid = CAShapeLayer()
                let path = UIBezierPath()
                let middle = eyeSize.height * 0.5
                path.move(to: CGPoint(x: 0.0, y: middle))
                path.addQuadCurve(to: CGPoint(x: eyeSize.width, y: middle), controlPoint: CGPoint(x: eyeSize.width * 0.5, y: middle + eyeSize.width * 0.6))
                lid.path = path.cgPath
                lid.strokeColor = eyeColor
                lid.fillColor = UIColor.clear.cgColor
                lid.lineWidth = max(2.0, unit * 0.55)
                lid.lineCap = .round
                eye.addSublayer(lid)
            }
            self.faceLayer.addSublayer(eye)
            self.eyeLayers.append(eye)
        }

        for x in [6.4, 17.6] as [CGFloat] {
            let cheek = CAShapeLayer()
            let rect = CGRect(x: x * unit - 1.5 * unit, y: 19.6 * vertical - 0.9 * unit, width: 3.0 * unit, height: 1.8 * unit)
            cheek.path = UIBezierPath(ovalIn: rect).cgPath
            cheek.fillColor = UIColor(red: 1.0, green: 0.45, blue: 0.55, alpha: 0.45).cgColor
            self.faceLayer.addSublayer(cheek)
        }

        let mouth = CAShapeLayer()
        let path = UIBezierPath()
        if self.isAwake {
            path.move(to: CGPoint(x: 10.0 * unit, y: 20.4 * vertical))
            path.addQuadCurve(to: CGPoint(x: 14.0 * unit, y: 20.4 * vertical), controlPoint: CGPoint(x: 12.0 * unit, y: 23.4 * vertical))
            path.close()
            mouth.fillColor = dark
            mouth.strokeColor = dark
        } else {
            path.move(to: CGPoint(x: 11.0 * unit, y: 21.0 * vertical))
            path.addQuadCurve(to: CGPoint(x: 13.0 * unit, y: 21.0 * vertical), controlPoint: CGPoint(x: 12.0 * unit, y: 21.8 * vertical))
            mouth.fillColor = UIColor.clear.cgColor
            mouth.strokeColor = dark
        }
        mouth.path = path.cgPath
        mouth.lineWidth = max(1.5, unit * 0.4)
        mouth.lineCap = .round
        mouth.lineJoin = .round
        self.faceLayer.addSublayer(mouth)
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
