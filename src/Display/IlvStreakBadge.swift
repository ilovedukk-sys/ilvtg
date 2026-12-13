// ilvtg — the streak mark beside a person's name (1.3): a flame and the number of days in a row, as
// TikTok draws it. The flame is in color, with a pink number, once today counts, and gray while the
// streak still waits for today. Copied into submodules/Display/Source/ by ci/prepare.py; the chat
// list row and the profile header draw the flame with the number, the chat's title only the flame,
// where room is short (IlvStreaks in TelegramCore has the numbers). The flame takes the colors
// chosen on its screen (`Palette`, IlvStreakPet in PeerInfoScreen), which draws a big one too.

import Foundation
import UIKit

public enum IlvStreakBadge {
    public enum Style: String {
        /// On a light background.
        case light
        /// On a dark background.
        case dark
        /// Over a photo, next to white text.
        case onMedia
    }

    /// The flame's colors, chosen on its screen.
    public enum Palette: String, CaseIterable {
        case classic
        case cherry
        case ice
        case violet
        case emerald
        case gold
        case rainbow
    }

    /// A palette's outer flame from top to bottom, its core, and the number beside it.
    public struct Colors {
        public let outer: [UIColor]
        public let outerLocations: [CGFloat]
        public let core: [UIColor]
        public let number: UIColor
    }

    public static func colors(_ palette: Palette) -> Colors {
        func rgb(_ value: UInt32) -> UIColor {
            return UIColor(red: CGFloat((value >> 16) & 0xff) / 255.0, green: CGFloat((value >> 8) & 0xff) / 255.0, blue: CGFloat(value & 0xff) / 255.0, alpha: 1.0)
        }
        switch palette {
        case .classic:
            return Colors(outer: [rgb(0xFF2E5E), rgb(0xFF5E3A), rgb(0xFFAB29)], outerLocations: [0.0, 0.55, 1.0], core: [rgb(0xFFD64F), rgb(0xFFF5AB)], number: rgb(0xFF3361))
        case .cherry:
            return Colors(outer: [rgb(0xC2185B), rgb(0xE0446A), rgb(0xFF8FB1)], outerLocations: [0.0, 0.5, 1.0], core: [rgb(0xFFC2D4), rgb(0xFFF0F5)], number: rgb(0xE0446A))
        case .ice:
            return Colors(outer: [rgb(0x2F5BFF), rgb(0x3D9BFF), rgb(0x7FE3FF)], outerLocations: [0.0, 0.5, 1.0], core: [rgb(0xB8F1FF), rgb(0xF2FDFF)], number: rgb(0x3D8BFF))
        case .violet:
            return Colors(outer: [rgb(0x6A2BFF), rgb(0xA23DFF), rgb(0xFF6FD8)], outerLocations: [0.0, 0.55, 1.0], core: [rgb(0xF0B8FF), rgb(0xFFF0FF)], number: rgb(0x9B4DFF))
        case .emerald:
            return Colors(outer: [rgb(0x0E9F6E), rgb(0x2BD18B), rgb(0xB5F25A)], outerLocations: [0.0, 0.5, 1.0], core: [rgb(0xD9FF9E), rgb(0xF6FFE6)], number: rgb(0x16B877))
        case .gold:
            return Colors(outer: [rgb(0xE07B00), rgb(0xFFB300), rgb(0xFFE066)], outerLocations: [0.0, 0.5, 1.0], core: [rgb(0xFFF1A8), rgb(0xFFFDEB)], number: rgb(0xF29A00))
        case .rainbow:
            return Colors(outer: [rgb(0xFF3B6B), rgb(0xFF9F1C), rgb(0xFFE14D), rgb(0x3DDC97), rgb(0x4DA3FF)], outerLocations: [0.0, 0.3, 0.5, 0.72, 1.0], core: [rgb(0xFFFFFF), rgb(0xFFF6D6)], number: rgb(0xFF3B6B))
        }
    }

    /// The flame in a 24 × 28 box: the outer flame with a small tongue on the left, and a lighter
    /// core at its foot.
    public static func flamePaths() -> (outer: UIBezierPath, core: UIBezierPath) {
        let outer = UIBezierPath()
        outer.move(to: CGPoint(x: 12.0, y: 27.5))
        outer.addCurve(to: CGPoint(x: 2.5, y: 18.6), controlPoint1: CGPoint(x: 6.0, y: 27.5), controlPoint2: CGPoint(x: 2.5, y: 23.6))
        outer.addCurve(to: CGPoint(x: 7.0, y: 8.6), controlPoint1: CGPoint(x: 2.5, y: 14.2), controlPoint2: CGPoint(x: 4.6, y: 11.2))
        outer.addCurve(to: CGPoint(x: 9.9, y: 13.3), controlPoint1: CGPoint(x: 7.1, y: 11.0), controlPoint2: CGPoint(x: 8.2, y: 12.6))
        outer.addCurve(to: CGPoint(x: 15.6, y: 0.6), controlPoint1: CGPoint(x: 9.6, y: 8.6), controlPoint2: CGPoint(x: 11.6, y: 4.0))
        outer.addCurve(to: CGPoint(x: 19.0, y: 10.6), controlPoint1: CGPoint(x: 15.4, y: 4.6), controlPoint2: CGPoint(x: 17.0, y: 7.6))
        outer.addCurve(to: CGPoint(x: 21.5, y: 18.6), controlPoint1: CGPoint(x: 20.6, y: 13.0), controlPoint2: CGPoint(x: 21.5, y: 15.6))
        outer.addCurve(to: CGPoint(x: 12.0, y: 27.5), controlPoint1: CGPoint(x: 21.5, y: 23.6), controlPoint2: CGPoint(x: 18.0, y: 27.5))
        outer.close()

        let core = UIBezierPath()
        core.move(to: CGPoint(x: 12.0, y: 27.5))
        core.addCurve(to: CGPoint(x: 7.1, y: 22.9), controlPoint1: CGPoint(x: 9.1, y: 27.5), controlPoint2: CGPoint(x: 7.1, y: 25.5))
        core.addCurve(to: CGPoint(x: 10.3, y: 16.6), controlPoint1: CGPoint(x: 7.1, y: 20.3), controlPoint2: CGPoint(x: 8.8, y: 18.6))
        core.addCurve(to: CGPoint(x: 12.7, y: 19.8), controlPoint1: CGPoint(x: 10.7, y: 18.3), controlPoint2: CGPoint(x: 11.5, y: 19.4))
        core.addCurve(to: CGPoint(x: 15.1, y: 14.3), controlPoint1: CGPoint(x: 12.6, y: 17.6), controlPoint2: CGPoint(x: 13.6, y: 15.6))
        core.addCurve(to: CGPoint(x: 16.9, y: 22.6), controlPoint1: CGPoint(x: 15.9, y: 16.7), controlPoint2: CGPoint(x: 16.9, y: 18.8))
        core.addCurve(to: CGPoint(x: 12.0, y: 27.5), controlPoint1: CGPoint(x: 16.9, y: 25.4), controlPoint2: CGPoint(x: 14.9, y: 27.5))
        core.close()
        return (outer, core)
    }

    private static let lock = NSLock()
    private static var cache: [String: UIImage] = [:]

    /// The flame and the number, `fontSize` points high, ready to put next to the name; only the
    /// flame without `showsCount`. The images are kept, so asking again while laying out is cheap.
    /// Safe off the main thread.
    public static func image(count: Int, active: Bool, fontSize: CGFloat, style: Style, palette: Palette = .classic, showsCount: Bool = true) -> UIImage? {
        let font = Font.semibold(fontSize)
        let key = "\(showsCount ? count : -1)/\(active)/\(fontSize)/\(style.rawValue)/\(palette.rawValue)/\(font.fontName)"
        lock.lock()
        if let cached = cache[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let numberColor: UIColor
        if active {
            numberColor = colors(palette).number
        } else {
            switch style {
            case .light:
                numberColor = UIColor(red: 0.54, green: 0.54, blue: 0.57, alpha: 1.0)
            case .dark:
                numberColor = UIColor(red: 0.56, green: 0.56, blue: 0.59, alpha: 1.0)
            case .onMedia:
                numberColor = UIColor(white: 1.0, alpha: 0.78)
            }
        }
        let text: NSAttributedString? = showsCount ? NSAttributedString(string: "\(count)", attributes: [.font: font, .foregroundColor: numberColor]) : nil
        var textSize = CGSize()
        if let text = text {
            let textBounds = text.boundingRect(with: CGSize(width: 1000.0, height: 1000.0), options: .usesLineFragmentOrigin, context: nil)
            textSize = CGSize(width: ceil(textBounds.width), height: ceil(textBounds.height))
        }

        let flameHeight = ceil(fontSize * 1.1)
        let flameWidth = ceil(flameHeight * 24.0 / 28.0)
        let spacing = text == nil ? 0.0 : max(1.0, floor(fontSize * 0.1))
        let height = max(flameHeight, textSize.height)
        let size = CGSize(width: flameWidth + spacing + textSize.width, height: height)

        let image = generateImage(size, rotatedContext: { size, context in
            context.clear(CGRect(origin: CGPoint(), size: size))
            context.saveGState()
            // The flame sits a little low, on the text's baseline side.
            context.translateBy(x: 0.0, y: floor((height - flameHeight) / 2.0))
            context.scaleBy(x: flameWidth / 24.0, y: flameHeight / 28.0)
            drawFlame(context, active: active, style: style, palette: palette)
            context.restoreGState()

            if let text = text {
                UIGraphicsPushContext(context)
                text.draw(at: CGPoint(x: flameWidth + spacing, y: floor((height - textSize.height) / 2.0)))
                UIGraphicsPopContext()
            }
        })
        if let image = image {
            lock.lock()
            if cache.count > 200 {
                cache.removeAll()
            }
            cache[key] = image
            lock.unlock()
        }
        return image
    }

    /// Draws the flame in a 24 × 28 box: in the palette's colors when today counts, gray when not.
    private static func drawFlame(_ context: CGContext, active: Bool, style: Style, palette: Palette) {
        let (outer, core) = flamePaths()
        let outerColors: [UIColor]
        let outerLocations: [CGFloat]
        let coreColors: [UIColor]
        if active {
            let colors = IlvStreakBadge.colors(palette)
            outerColors = colors.outer
            outerLocations = colors.outerLocations
            coreColors = colors.core
        } else {
            switch style {
            case .light:
                outerColors = [UIColor(red: 0.62, green: 0.62, blue: 0.65, alpha: 1.0), UIColor(red: 0.74, green: 0.74, blue: 0.77, alpha: 1.0)]
                coreColors = [UIColor(red: 0.84, green: 0.84, blue: 0.86, alpha: 1.0), UIColor(red: 0.92, green: 0.92, blue: 0.94, alpha: 1.0)]
            case .dark:
                outerColors = [UIColor(red: 0.50, green: 0.50, blue: 0.53, alpha: 1.0), UIColor(red: 0.64, green: 0.64, blue: 0.67, alpha: 1.0)]
                coreColors = [UIColor(red: 0.76, green: 0.76, blue: 0.79, alpha: 1.0), UIColor(red: 0.85, green: 0.85, blue: 0.87, alpha: 1.0)]
            case .onMedia:
                outerColors = [UIColor(white: 0.78, alpha: 0.9), UIColor(white: 0.88, alpha: 0.9)]
                coreColors = [UIColor(white: 0.95, alpha: 1.0), UIColor(white: 1.0, alpha: 1.0)]
            }
            outerLocations = [0.0, 1.0]
        }

        fill(context, path: outer, colors: outerColors, locations: outerLocations, from: 0.6, to: 27.5)
        fill(context, path: core, colors: coreColors, locations: [0.0, 1.0], from: 14.3, to: 27.5)
    }

    /// Fills the path with a gradient from top to bottom.
    private static func fill(_ context: CGContext, path: UIBezierPath, colors: [UIColor], locations: [CGFloat], from top: CGFloat, to bottom: CGFloat) {
        guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors.map { $0.cgColor } as CFArray, locations: locations) else {
            return
        }
        context.saveGState()
        context.addPath(path.cgPath)
        context.clip()
        context.drawLinearGradient(gradient, start: CGPoint(x: 0.0, y: top), end: CGPoint(x: 0.0, y: bottom), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        context.restoreGState()
    }
}
