import ComponentFlow
import Display
import Foundation
import GlassBackgroundComponent
import RealGramCore
import RealGramIcons
import UIKit
import UIKitRuntimeUtils

/// The colours of the chat the pickers stand in.
public struct RealGramEffectsAppearance: Equatable {
    public let isDark: Bool
    public let foreground: UIColor

    public init(isDark: Bool, foreground: UIColor) {
        self.isDark = isDark
        self.foreground = foreground
    }
}

extension RealGramVoiceEffect {
    var icon: RealGramIcons.Voice {
        switch self {
        case .none:
            return .plain
        case .robot:
            return .robot
        case .demon:
            return .demon
        case .radio:
            return .radio
        case .helium:
            return .helium
        }
    }

    /// A chosen voice shows in its colour, so that nobody sends a demon to their boss by accident. The plain voice has
    /// none.
    var color: UIColor? {
        switch self {
        case .none:
            return nil
        case .robot:
            return UIColor(red: 0.07, green: 0.62, blue: 0.96, alpha: 1.0)
        case .demon:
            return UIColor(red: 0.93, green: 0.18, blue: 0.23, alpha: 1.0)
        case .radio:
            return UIColor(red: 0.16, green: 0.66, blue: 0.34, alpha: 1.0)
        case .helium:
            return UIColor(red: 0.98, green: 0.35, blue: 0.62, alpha: 1.0)
        }
    }
}

/// The voices in a glass capsule, the chosen one with its name on its own colour. Its parent gives it the room there is
/// (`bounds`); the capsule takes what it needs of it.
public final class RealGramVoiceStrip: UIView {
    public enum Style: Equatable {
        /// All the voices, in a row.
        case row
        /// The chosen voice alone, in a round button: a tap goes to the next one.
        case button
    }

    public enum Alignment {
        case leading
        case center
    }

    private final class Item: UIButton {
        let voice: RealGramVoiceEffect
        let iconView: UIImageView
        let label: UILabel
        let labelWidth: CGFloat

        init(voice: RealGramVoiceEffect, isRussian: Bool) {
            self.voice = voice
            self.iconView = UIImageView(image: RealGramIcons.voice(voice.icon, side: 22.0))
            self.label = UILabel()
            self.label.font = Font.semibold(15.0)
            self.label.text = voice.title(isRussian: isRussian)
            self.label.sizeToFit()
            self.labelWidth = ceil(self.label.bounds.width)

            super.init(frame: CGRect())

            self.isExclusiveTouch = false
            self.accessibilityLabel = (isRussian ? "Голос: " : "Voice: ") + voice.title(isRussian: isRussian)
            self.iconView.isUserInteractionEnabled = false
            self.label.isUserInteractionEnabled = false
            self.addSubview(self.iconView)
            self.addSubview(self.label)
        }

        required init?(coder: NSCoder) {
            preconditionFailure()
        }

        override var isHighlighted: Bool {
            didSet {
                if self.isHighlighted != oldValue {
                    let scale: CGFloat = self.isHighlighted ? 0.86 : 1.0
                    UIView.animate(withDuration: self.isHighlighted ? 0.12 : 0.35, delay: 0.0, usingSpringWithDamping: self.isHighlighted ? 1.0 : 0.55, initialSpringVelocity: 0.0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
                        self.iconView.transform = CGAffineTransform(scaleX: scale, y: scale)
                    })
                }
            }
        }
    }

    private struct LayoutState: Equatable {
        var size: CGSize
        var style: Style
        var alignment: Alignment
        var appearance: RealGramEffectsAppearance
    }

    public static let height: CGFloat = 40.0
    private static let itemWidth: CGFloat = 37.0
    /// The least that still leaves room for the chosen voice's name.
    private static let narrowItemWidth: CGFloat = 33.0
    private static let labelTrailing: CGFloat = 9.0
    private static let inset: CGFloat = 3.0

    public var onSelect: ((RealGramVoiceEffect) -> Void)?

    private let backgroundView: GlassBackgroundView
    private let highlightView: UIView
    private let items: [Item]
    private let hapticFeedback = HapticFeedback()
    private var voice: RealGramVoiceEffect
    private var layoutState: LayoutState?

    public init(voice: RealGramVoiceEffect, isRussian: Bool) {
        self.voice = voice
        self.backgroundView = GlassBackgroundView()
        self.highlightView = UIView()
        self.highlightView.isUserInteractionEnabled = false
        self.items = RealGramVoiceEffect.allCases.map { Item(voice: $0, isRussian: isRussian) }

        super.init(frame: CGRect())

        self.disablesInteractiveTransitionGestureRecognizer = true
        self.addSubview(self.backgroundView)
        self.backgroundView.contentView.clipsToBounds = true
        self.backgroundView.contentView.addSubview(self.highlightView)
        for item in self.items {
            item.addTarget(self, action: #selector(self.itemPressed(_:)), for: .touchUpInside)
            self.backgroundView.contentView.addSubview(item)
        }
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    override public func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if self.alpha < 0.01 || self.isHidden || !self.isUserInteractionEnabled {
            return nil
        }
        // The room around the capsule belongs to what is under it. The buttons are easier to hit than they look.
        guard self.backgroundView.frame.insetBy(dx: -4.0, dy: -6.0).contains(point) else {
            return nil
        }
        let frame = self.backgroundView.frame
        let inner = CGPoint(x: min(frame.maxX - 1.0, max(frame.minX, point.x)), y: min(frame.maxY - 1.0, max(frame.minY, point.y)))
        return super.hitTest(inner, with: event) ?? self
    }

    @objc private func itemPressed(_ item: Item) {
        guard let layoutState = self.layoutState else {
            return
        }
        let voice: RealGramVoiceEffect
        switch layoutState.style {
        case .row:
            // A tap on the chosen voice takes it off.
            voice = item.voice == self.voice ? .none : item.voice
        case .button:
            let voices = RealGramVoiceEffect.allCases
            let index = voices.firstIndex(of: self.voice) ?? 0
            voice = voices[(index + 1) % voices.count]
        }
        guard voice != self.voice else {
            return
        }
        self.hapticFeedback.tap()
        self.setVoice(voice, animated: true)
        self.onSelect?(voice)
    }

    public func setVoice(_ voice: RealGramVoiceEffect, animated: Bool) {
        guard self.voice != voice else {
            return
        }
        self.voice = voice
        self.layout(transition: animated ? .spring(duration: 0.38) : .immediate)
    }

    /// `size` is that of the view: its parent sets the frame.
    public func update(size: CGSize, style: Style, alignment: Alignment, appearance: RealGramEffectsAppearance, transition: ComponentTransition) {
        let layoutState = LayoutState(size: size, style: style, alignment: alignment, appearance: appearance)
        guard self.layoutState != layoutState else {
            return
        }
        let isFirstLayout = self.layoutState == nil
        self.layoutState = layoutState
        self.layout(transition: isFirstLayout ? .immediate : transition)
    }

    private func layout(transition itemTransition: ComponentTransition) {
        guard let layoutState = self.layoutState else {
            return
        }
        let size = layoutState.size
        let style = layoutState.style
        let appearance = layoutState.appearance

        let height = RealGramVoiceStrip.height
        let inset = RealGramVoiceStrip.inset
        let side = height - inset * 2.0
        let count = CGFloat(self.items.count)
        // Names only where there is room for the longest: the capsule must not lose its last voice to a name.
        let longestName = self.items.map { $0.labelWidth }.max() ?? 0.0
        let namedItemWidth = floor((size.width - inset * 2.0 - longestName - RealGramVoiceStrip.labelTrailing) / count)
        let showsNames = style == .row && namedItemWidth >= RealGramVoiceStrip.narrowItemWidth
        let itemWidth: CGFloat
        switch style {
        case .row:
            itemWidth = min(RealGramVoiceStrip.itemWidth, showsNames ? namedItemWidth : floor((size.width - inset * 2.0) / count))
        case .button:
            itemWidth = side
        }

        var x = inset
        var highlightFrame = CGRect()
        for item in self.items {
            let isSelected = item.voice == self.voice
            let width: CGFloat
            let itemX: CGFloat
            switch style {
            case .row:
                width = itemWidth + (isSelected && showsNames ? item.labelWidth + RealGramVoiceStrip.labelTrailing : 0.0)
                itemX = x
                x += width
            case .button:
                width = side
                itemX = inset
            }
            let frame = CGRect(x: itemX, y: inset, width: width, height: side)
            if isSelected {
                highlightFrame = frame
            }
            itemTransition.setFrame(view: item, frame: frame)
            itemTransition.setAlpha(view: item, alpha: style == .row || isSelected ? 1.0 : 0.0)
            item.isUserInteractionEnabled = style == .row || isSelected
            item.accessibilityTraits = isSelected ? [.button, .selected] : [.button]
            item.isAccessibilityElement = style == .row || isSelected

            // The view has the icon's size whatever its scale is while pressed.
            itemTransition.setPosition(view: item.iconView, position: CGPoint(x: itemWidth / 2.0 + (isSelected && showsNames ? 1.0 : 0.0), y: side / 2.0))
            // A name keeps its size: only its place and visibility change.
            itemTransition.setPosition(view: item.label, position: CGPoint(x: itemWidth + item.labelWidth / 2.0 - 1.0, y: side / 2.0))
            itemTransition.setAlpha(view: item.label, alpha: isSelected && showsNames ? 1.0 : 0.0)

            let color: UIColor = isSelected && item.voice.color != nil ? .white : appearance.foreground
            itemTransition.setTintColor(view: item.iconView, color: color)
            item.label.textColor = color
        }

        let width = style == .row ? x + inset : height
        let originX: CGFloat = layoutState.alignment == .leading ? 0.0 : floor((size.width - width) / 2.0)
        itemTransition.setFrame(view: self.backgroundView, frame: CGRect(x: originX, y: floor((size.height - height) / 2.0), width: width, height: height))
        self.backgroundView.update(size: CGSize(width: width, height: height), cornerRadius: height / 2.0, isDark: appearance.isDark, tintColor: .init(kind: .panel), isInteractive: true, transition: itemTransition)

        itemTransition.setFrame(view: self.highlightView, frame: highlightFrame)
        self.highlightView.layer.cornerRadius = side / 2.0
        itemTransition.setBackgroundColor(view: self.highlightView, color: self.voice.color ?? appearance.foreground.withMultipliedAlpha(style == .row ? 0.14 : 0.0))
    }

    /// Comes up out of the panel below it.
    public func animateIn() {
        self.backgroundView.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.2)
        self.backgroundView.layer.animateSpring(from: 0.6 as NSNumber, to: 1.0 as NSNumber, keyPath: "transform.scale", duration: 0.45, damping: 92.0)
        for (index, item) in self.items.enumerated() {
            item.iconView.layer.animateSpring(from: 0.2 as NSNumber, to: 1.0 as NSNumber, keyPath: "transform.scale", duration: 0.5, delay: 0.03 * Double(index), damping: 84.0)
        }
    }

    public func animateOut(completion: @escaping () -> Void) {
        self.isUserInteractionEnabled = false
        self.backgroundView.layer.animateScale(from: 1.0, to: 0.7, duration: 0.2, removeOnCompletion: false)
        self.layer.animateAlpha(from: self.alpha, to: 0.0, duration: 0.2, removeOnCompletion: false, completion: { _ in
            completion()
        })
    }
}
