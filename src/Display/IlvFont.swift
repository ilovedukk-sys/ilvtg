// ilvtg — the app font (ilvtg → Appearance → Font).
// Copied into submodules/Display/Source/ by ci/prepare.py. Font.swift's helpers ask it first
// (edits "app-font-*"). The choice is read once per launch from UserDefaults, where IlvStore
// mirrors "ilvtg.appFont": fonts are cached all over the app, so a new choice applies after a
// restart. Code (Font.monospace…) and fonts that ask for a design or width of their own keep it.

import Foundation
import UIKit

public enum IlvFont {
    /// The font id this launch uses: "" is the system font.
    public static let currentId: String = UserDefaults.standard.string(forKey: "ilvtg.appFont") ?? ""

    /// The faces of an iOS font family (PostScript names). Families without light or medium faces
    /// use regular and bold for them.
    private struct Faces {
        let family: String
        let regular: String
        let italic: String
        let bold: String
        let boldItalic: String
        var light: String?
        var lightItalic: String?
        var medium: String?
        var mediumItalic: String?
    }

    /// iOS fonts with Cyrillic letters, so Russian text does not fall back to the system font.
    private static let faces: Faces? = {
        switch IlvFont.currentId {
        case "helveticaNeue":
            return Faces(family: "Helvetica Neue", regular: "HelveticaNeue", italic: "HelveticaNeue-Italic", bold: "HelveticaNeue-Bold", boldItalic: "HelveticaNeue-BoldItalic", light: "HelveticaNeue-Light", lightItalic: "HelveticaNeue-LightItalic", medium: "HelveticaNeue-Medium", mediumItalic: "HelveticaNeue-MediumItalic")
        case "georgia":
            return Faces(family: "Georgia", regular: "Georgia", italic: "Georgia-Italic", bold: "Georgia-Bold", boldItalic: "Georgia-BoldItalic")
        case "timesNewRoman":
            return Faces(family: "Times New Roman", regular: "TimesNewRomanPSMT", italic: "TimesNewRomanPS-ItalicMT", bold: "TimesNewRomanPS-BoldMT", boldItalic: "TimesNewRomanPS-BoldItalicMT")
        case "courierNew":
            return Faces(family: "Courier New", regular: "CourierNewPSMT", italic: "CourierNewPS-ItalicMT", bold: "CourierNewPS-BoldMT", boldItalic: "CourierNewPS-BoldItalicMT")
        case "verdana":
            return Faces(family: "Verdana", regular: "Verdana", italic: "Verdana-Italic", bold: "Verdana-Bold", boldItalic: "Verdana-BoldItalic")
        case "trebuchet":
            return Faces(family: "Trebuchet MS", regular: "TrebuchetMS", italic: "TrebuchetMS-Italic", bold: "TrebuchetMS-Bold", boldItalic: "Trebuchet-BoldItalic")
        default:
            return nil
        }
    }()

    private static func faceName(_ faces: Faces, weight: UIFont.Weight, italic: Bool) -> String {
        let value = weight.rawValue
        if value < UIFont.Weight.regular.rawValue {
            return (italic ? faces.lightItalic : faces.light) ?? (italic ? faces.italic : faces.regular)
        } else if value < UIFont.Weight.medium.rawValue {
            return italic ? faces.italic : faces.regular
        } else if value < UIFont.Weight.semibold.rawValue, let medium = italic ? faces.mediumItalic : faces.medium {
            return medium
        } else {
            return italic ? faces.boldItalic : faces.bold
        }
    }

    private static let design: UIFontDescriptor.SystemDesign? = {
        switch IlvFont.currentId {
        case "rounded":
            return .rounded
        case "serif":
            return .serif
        case "mono":
            return .monospaced
        default:
            return nil
        }
    }()

    public static let isActive: Bool = IlvFont.faces != nil || IlvFont.design != nil

    private static let lock = NSLock()
    private static var cache: [String: UIFont] = [:]

    /// The chosen font, or nil when it is the system font (the caller then makes its own).
    public static func font(size: CGFloat, weight: UIFont.Weight, italic: Bool = false, monospacedDigits: Bool = false) -> UIFont? {
        if !IlvFont.isActive {
            return nil
        }
        let key = "\(size)_\(weight.rawValue)_\(italic)_\(monospacedDigits)"
        IlvFont.lock.lock()
        let cached = IlvFont.cache[key]
        IlvFont.lock.unlock()
        if let cached = cached {
            return cached
        }

        var descriptor: UIFontDescriptor
        if let design = IlvFont.design {
            var traits: [UIFontDescriptor.TraitKey: Any] = [UIFontDescriptor.TraitKey.weight: weight]
            var base = UIFont.systemFont(ofSize: size).fontDescriptor
            if italic {
                traits[UIFontDescriptor.TraitKey.symbolic] = UIFontDescriptor.SymbolicTraits.traitItalic.rawValue
                if let italicBase = base.withSymbolicTraits(.traitItalic) {
                    base = italicBase
                }
            }
            descriptor = (base.withDesign(design) ?? base).addingAttributes([UIFontDescriptor.AttributeName.traits: traits])
        } else if let faces = IlvFont.faces {
            if let face = UIFont(name: IlvFont.faceName(faces, weight: weight, italic: italic), size: size) {
                descriptor = face.fontDescriptor
            } else {
                // A face iOS does not have: let it match the family by weight instead.
                var traits: [UIFontDescriptor.TraitKey: Any] = [UIFontDescriptor.TraitKey.weight: weight]
                if italic {
                    traits[UIFontDescriptor.TraitKey.symbolic] = UIFontDescriptor.SymbolicTraits.traitItalic.rawValue
                }
                descriptor = UIFontDescriptor(fontAttributes: [
                    UIFontDescriptor.AttributeName.family: faces.family,
                    UIFontDescriptor.AttributeName.traits: traits
                ])
            }
        } else {
            return nil
        }
        if monospacedDigits {
            let featureSettings: [[String: Any]] = [[
                UIFontDescriptor.FeatureKey.type.rawValue: kNumberSpacingType,
                UIFontDescriptor.FeatureKey.selector.rawValue: kMonospacedNumbersSelector
            ]]
            descriptor = descriptor.addingAttributes([UIFontDescriptor.AttributeName.featureSettings: featureSettings])
        }
        let font = UIFont(descriptor: descriptor, size: size)

        IlvFont.lock.lock()
        IlvFont.cache[key] = font
        IlvFont.lock.unlock()
        return font
    }
}
