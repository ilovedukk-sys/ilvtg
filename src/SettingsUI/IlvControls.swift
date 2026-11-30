// ilvtg — list rows for the ilvtg settings: a slider with a value label and a row of color circles.
// Copied into submodules/SettingsUI/Sources/Ilv/ by ci/prepare.py.

import Foundation
import UIKit
import Display
import SwiftSignalKit
import ItemListUI
import TelegramCore

/// The rounded card behind a custom row, as in the grouped lists.
private func ilvCardFrame(params: ListViewItemLayoutParams, height: CGFloat) -> CGRect {
    let inset = max(16.0, params.leftInset + 16.0)
    return CGRect(x: inset, y: 0.0, width: max(1.0, params.width - inset - max(16.0, params.rightInset + 16.0)), height: height)
}

// MARK: - Slider

final class IlvSliderItem: ListViewItem, ItemListItem {
    let presentationData: ItemListPresentationData
    let title: String
    let value: Double
    let minValue: Double
    let maxValue: Double
    let valueText: (Double) -> String
    let sectionId: ItemListSectionId
    let updated: (Double) -> Void

    init(presentationData: ItemListPresentationData, title: String, value: Double, minValue: Double, maxValue: Double, valueText: @escaping (Double) -> String, sectionId: ItemListSectionId, updated: @escaping (Double) -> Void) {
        self.presentationData = presentationData
        self.title = title
        self.value = value
        self.minValue = minValue
        self.maxValue = maxValue
        self.valueText = valueText
        self.sectionId = sectionId
        self.updated = updated
    }

    var isAlwaysPlain: Bool {
        return true
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        Queue.mainQueue().async {
            let node = IlvSliderItemNode()
            let layout = node.update(item: self, params: params)
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            completion(node, {
                return (nil, { _ in })
            })
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let node = node() as? IlvSliderItemNode else {
                return
            }
            let layout = node.update(item: self, params: params)
            completion(layout, { _ in })
        }
    }
}

private final class IlvSliderItemNode: ListViewItemNode {
    private let card = UIView()
    private let titleLabel = UILabel()
    private let valueLabel = UILabel()
    private let slider = UISlider()
    private var item: IlvSliderItem?

    init() {
        super.init(layerBacked: false)
        self.card.layer.cornerRadius = 26.0
        self.card.layer.cornerCurve = .continuous
        self.titleLabel.font = .systemFont(ofSize: 17.0)
        self.valueLabel.font = .monospacedDigitSystemFont(ofSize: 17.0, weight: .regular)
        self.valueLabel.textAlignment = .right
        self.slider.isContinuous = true
        self.slider.addTarget(self, action: #selector(self.sliderChanged), for: .valueChanged)
        self.slider.addTarget(self, action: #selector(self.sliderReleased), for: [.touchUpInside, .touchUpOutside, .touchCancel])
    }

    override func didLoad() {
        super.didLoad()
        self.view.addSubview(self.card)
        self.card.addSubview(self.titleLabel)
        self.card.addSubview(self.valueLabel)
        self.card.addSubview(self.slider)
    }

    @objc private func sliderChanged() {
        guard let item = self.item else {
            return
        }
        self.valueLabel.text = item.valueText(Double(self.slider.value))
    }

    @objc private func sliderReleased() {
        self.item?.updated(Double(self.slider.value))
    }

    func update(item: IlvSliderItem, params: ListViewItemLayoutParams) -> ListViewItemNodeLayout {
        self.item = item
        let theme = item.presentationData.theme
        self.card.backgroundColor = theme.list.itemBlocksBackgroundColor
        self.titleLabel.text = item.title
        self.titleLabel.textColor = theme.list.itemPrimaryTextColor
        self.valueLabel.textColor = theme.list.itemSecondaryTextColor
        self.slider.minimumTrackTintColor = theme.list.itemAccentColor
        self.slider.minimumValue = Float(item.minValue)
        self.slider.maximumValue = Float(item.maxValue)
        if !self.slider.isTracking {
            self.slider.value = Float(item.value)
            self.valueLabel.text = item.valueText(item.value)
        }

        let height: CGFloat = 96.0
        let cardFrame = ilvCardFrame(params: params, height: height)
        self.card.frame = cardFrame
        self.titleLabel.frame = CGRect(x: 20.0, y: 14.0, width: cardFrame.width - 120.0, height: 24.0)
        self.valueLabel.frame = CGRect(x: cardFrame.width - 120.0, y: 14.0, width: 100.0, height: 24.0)
        self.slider.frame = CGRect(x: 20.0, y: 48.0, width: cardFrame.width - 40.0, height: 34.0)
        return ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: height + 10.0), insets: UIEdgeInsets())
    }
}

// MARK: - Color circles

struct IlvColorOption: Equatable {
    let id: String
    let color: UIColor
}

final class IlvColorRowItem: ListViewItem, ItemListItem {
    let presentationData: ItemListPresentationData
    let options: [IlvColorOption]
    let selected: String
    let sectionId: ItemListSectionId
    let select: (String) -> Void

    init(presentationData: ItemListPresentationData, options: [IlvColorOption], selected: String, sectionId: ItemListSectionId, select: @escaping (String) -> Void) {
        self.presentationData = presentationData
        self.options = options
        self.selected = selected
        self.sectionId = sectionId
        self.select = select
    }

    var isAlwaysPlain: Bool {
        return true
    }

    func nodeConfiguredForParams(async: @escaping (@escaping () -> Void) -> Void, params: ListViewItemLayoutParams, synchronousLoads: Bool, neighbors: ListViewItemNeighbors, completion: @escaping (ListViewItemNode, @escaping () -> (Signal<Void, NoError>?, (ListViewItemApply) -> Void)) -> Void) {
        Queue.mainQueue().async {
            let node = IlvColorRowItemNode()
            let layout = node.update(item: self, params: params)
            node.contentSize = layout.contentSize
            node.insets = layout.insets
            completion(node, {
                return (nil, { _ in })
            })
        }
    }

    func updateNode(async: @escaping (@escaping () -> Void) -> Void, node: @escaping () -> ListViewItemNode, params: ListViewItemLayoutParams, neighbors: ListViewItemNeighbors, animation: ListViewItemUpdateAnimation, completion: @escaping (ListViewItemNodeLayout, @escaping (ListViewItemApply) -> Void) -> Void) {
        Queue.mainQueue().async {
            guard let node = node() as? IlvColorRowItemNode else {
                return
            }
            let layout = node.update(item: self, params: params)
            completion(layout, { _ in })
        }
    }
}

private final class IlvColorRowItemNode: ListViewItemNode {
    private let card = UIView()
    private var buttons: [UIButton] = []
    private var item: IlvColorRowItem?

    init() {
        super.init(layerBacked: false)
        self.card.layer.cornerRadius = 26.0
        self.card.layer.cornerCurve = .continuous
    }

    override func didLoad() {
        super.didLoad()
        self.view.addSubview(self.card)
    }

    @objc private func buttonPressed(_ sender: UIButton) {
        guard let item = self.item, sender.tag >= 0, sender.tag < item.options.count else {
            return
        }
        item.select(item.options[sender.tag].id)
    }

    func update(item: IlvColorRowItem, params: ListViewItemLayoutParams) -> ListViewItemNodeLayout {
        self.item = item
        let theme = item.presentationData.theme
        self.card.backgroundColor = theme.list.itemBlocksBackgroundColor

        while self.buttons.count < item.options.count {
            let button = UIButton(type: .custom)
            button.tag = self.buttons.count
            button.addTarget(self, action: #selector(self.buttonPressed(_:)), for: .touchUpInside)
            self.card.addSubview(button)
            self.buttons.append(button)
        }
        while self.buttons.count > item.options.count {
            self.buttons.removeLast().removeFromSuperview()
        }

        let diameter: CGFloat = 36.0
        let height: CGFloat = 68.0
        let cardFrame = ilvCardFrame(params: params, height: height)
        self.card.frame = cardFrame
        let count = CGFloat(max(1, item.options.count))
        let spacing = max(4.0, (cardFrame.width - 32.0 - diameter * count) / max(1.0, count - 1.0))
        for (index, option) in item.options.enumerated() {
            let button = self.buttons[index]
            let isSelected = option.id == item.selected
            button.frame = CGRect(x: 16.0 + CGFloat(index) * (diameter + spacing), y: (height - diameter) / 2.0, width: diameter, height: diameter)
            button.backgroundColor = option.color
            button.layer.cornerRadius = diameter / 2.0
            button.layer.borderColor = theme.list.itemBlocksBackgroundColor.cgColor
            button.layer.borderWidth = isSelected ? 3.0 : 0.0
            button.layer.shadowColor = option.color.cgColor
            button.layer.shadowOpacity = isSelected ? 1.0 : 0.0
            button.layer.shadowRadius = 0.0
            button.layer.shadowOffset = .zero
            button.layer.shadowPath = isSelected ? UIBezierPath(ovalIn: button.bounds.insetBy(dx: -3.0, dy: -3.0)).cgPath : nil
        }
        return ListViewItemNodeLayout(contentSize: CGSize(width: params.width, height: height + 10.0), insets: UIEdgeInsets())
    }
}

// MARK: - Chat preview

/// Attributes of a sample message in the settings preview (edit "preview-edited"): an edited one
/// shows "edited" next to its time.
func ilvPreviewAttributes(_ base: [EngineMessage.Attribute], edited: Bool) -> [EngineMessage.Attribute] {
    var result = base
    if edited {
        result.append(EditedMessageAttribute(date: 66000, isHidden: false))
    }
    return result
}
