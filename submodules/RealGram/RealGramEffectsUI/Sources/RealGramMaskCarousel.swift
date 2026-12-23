import ComponentFlow
import Display
import Foundation
import GlassBackgroundComponent
import RealGramCore
import RealGramIcons
import UIKit
import UIKitRuntimeUtils

/// The masks in a row that turns under a glass lens: what stands in the lens is worn.
public final class RealGramMaskCarousel: UIView, UIScrollViewDelegate {
    private final class Item: UIView {
        /// Not `mask`: a view has one of its own.
        let face: RealGramFaceMask
        let imageView: UIImageView

        init(mask: RealGramFaceMask, image: UIImage?, isRussian: Bool) {
            self.face = mask
            self.imageView = UIImageView(image: image)
            self.imageView.contentMode = .scaleAspectFit

            super.init(frame: CGRect())

            self.addSubview(self.imageView)
            self.isAccessibilityElement = true
            let title = mask.title(isRussian: isRussian)
            self.accessibilityLabel = mask == .none ? title : (isRussian ? "Маска: " : "Mask: ") + title
            self.accessibilityTraits = .button
        }

        required init?(coder: NSCoder) {
            preconditionFailure()
        }
    }

    private final class ScrollView: UIScrollView {
        override func touchesShouldCancel(in view: UIView) -> Bool {
            return true
        }
    }

    private struct LayoutState: Equatable {
        var size: CGSize
        var side: CGFloat
        var showsTitle: Bool
        var appearance: RealGramEffectsAppearance
    }

    public static let titleHeight: CGFloat = 22.0

    public var onSelect: ((RealGramFaceMask) -> Void)?

    private let lensView: GlassBackgroundView
    private let ringLayer: CAShapeLayer
    private let scrollView: ScrollView
    private let fadeMask: CAGradientLayer
    private let scrollContainer: UIView
    private let titleBackgroundView: GlassBackgroundView
    private let titleLabel: UILabel
    private var items: [Item] = []
    private let hapticFeedback = HapticFeedback()
    private let isRussian: Bool

    private var wornMask: RealGramFaceMask
    /// The mask in the lens, which is worn once it stays there.
    private var centered: RealGramFaceMask
    private var layoutState: LayoutState?
    private var applyTimer: Foundation.Timer?
    private var ignoresScrolling = false

    public init(mask: RealGramFaceMask, isRussian: Bool, icon: (RealGramFaceMask) -> UIImage?) {
        self.isRussian = isRussian
        self.wornMask = mask
        self.centered = mask
        self.lensView = GlassBackgroundView()
        self.lensView.isUserInteractionEnabled = false
        self.ringLayer = CAShapeLayer()
        self.scrollView = ScrollView()
        self.scrollContainer = UIView()
        self.fadeMask = CAGradientLayer()
        self.titleBackgroundView = GlassBackgroundView()
        self.titleBackgroundView.isUserInteractionEnabled = false
        self.titleLabel = UILabel()

        super.init(frame: CGRect())

        self.disablesInteractiveTransitionGestureRecognizer = true

        self.addSubview(self.lensView)

        self.fadeMask.startPoint = CGPoint(x: 0.0, y: 0.5)
        self.fadeMask.endPoint = CGPoint(x: 1.0, y: 0.5)
        self.fadeMask.colors = [UIColor.clear.cgColor, UIColor.white.cgColor, UIColor.white.cgColor, UIColor.clear.cgColor]
        self.scrollContainer.layer.mask = self.fadeMask
        self.addSubview(self.scrollContainer)

        self.scrollView.showsHorizontalScrollIndicator = false
        self.scrollView.showsVerticalScrollIndicator = false
        self.scrollView.alwaysBounceHorizontal = true
        self.scrollView.decelerationRate = .fast
        self.scrollView.contentInsetAdjustmentBehavior = .never
        self.scrollView.scrollsToTop = false
        self.scrollView.clipsToBounds = false
        self.scrollView.delaysContentTouches = false
        self.scrollView.delegate = self
        self.scrollContainer.addSubview(self.scrollView)

        for mask in RealGramFaceMask.allCases {
            let item = Item(mask: mask, image: mask == .none ? RealGramIcons.noMask(side: 30.0) : icon(mask), isRussian: isRussian)
            item.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.itemTapped(_:))))
            self.items.append(item)
            self.scrollView.addSubview(item)
        }

        self.ringLayer.fillColor = nil
        self.ringLayer.lineWidth = 2.5
        self.ringLayer.strokeColor = UIColor.white.cgColor
        self.layer.addSublayer(self.ringLayer)

        self.titleLabel.font = Font.semibold(13.0)
        self.titleLabel.textAlignment = .center
        self.addSubview(self.titleBackgroundView)
        self.titleBackgroundView.contentView.addSubview(self.titleLabel)
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    deinit {
        self.applyTimer?.invalidate()
    }

    private func spacing(_ side: CGFloat) -> CGFloat {
        return floor(side * 0.16)
    }

    /// `side` is the lens's; `size` that of the view, whose frame its parent sets.
    public func update(size: CGSize, side: CGFloat, showsTitle: Bool, appearance: RealGramEffectsAppearance) {
        let layoutState = LayoutState(size: size, side: side, showsTitle: showsTitle, appearance: appearance)
        guard self.layoutState != layoutState else {
            return
        }
        let isFirstLayout = self.layoutState == nil
        self.layoutState = layoutState

        let lensFrame = CGRect(x: floor((size.width - side) / 2.0), y: 0.0, width: side, height: side)
        self.lensView.frame = lensFrame
        self.lensView.update(size: lensFrame.size, cornerRadius: side / 2.0, isDark: appearance.isDark, tintColor: .init(kind: .panel), transition: .immediate)
        self.ringLayer.frame = lensFrame
        self.ringLayer.path = UIBezierPath(ovalIn: CGRect(origin: CGPoint(), size: lensFrame.size).insetBy(dx: 1.25, dy: 1.25)).cgPath

        let rowFrame = CGRect(x: 0.0, y: 0.0, width: size.width, height: side)
        self.scrollContainer.frame = rowFrame
        self.fadeMask.frame = CGRect(origin: CGPoint(), size: rowFrame.size)
        let fade = min(0.35, 26.0 / max(1.0, size.width))
        self.fadeMask.locations = [0.0, NSNumber(value: Double(fade)), NSNumber(value: Double(1.0 - fade)), 1.0]

        self.ignoresScrolling = true
        self.scrollView.frame = CGRect(origin: CGPoint(), size: rowFrame.size)
        let step = side + self.spacing(side)
        let sideInset = floor((size.width - side) / 2.0)
        self.scrollView.contentSize = CGSize(width: step * CGFloat(self.items.count) - self.spacing(side) + sideInset * 2.0, height: side)
        for (index, item) in self.items.enumerated() {
            item.transform = .identity
            item.frame = CGRect(x: sideInset + step * CGFloat(index), y: 0.0, width: side, height: side)
            let inset = item.face == .none ? floor(side * 0.28) : floor(side * 0.12)
            item.imageView.frame = item.bounds.insetBy(dx: inset, dy: inset)
            item.imageView.tintColor = appearance.foreground
        }
        self.scrollView.contentOffset = CGPoint(x: step * CGFloat(self.index(of: self.centered)), y: 0.0)
        self.ignoresScrolling = false

        self.titleLabel.textColor = appearance.foreground
        self.titleBackgroundView.isHidden = !showsTitle
        self.updateTitle(animated: false)
        self.updateItems()
        if isFirstLayout {
            self.updateAccessibility()
        }
    }

    public func setMask(_ mask: RealGramFaceMask, animated: Bool) {
        self.applyTimer?.invalidate()
        self.applyTimer = nil
        self.wornMask = mask
        self.scroll(to: mask, animated: animated)
    }

    private func index(of mask: RealGramFaceMask) -> Int {
        return RealGramFaceMask.allCases.firstIndex(of: mask) ?? 0
    }

    private func scroll(to mask: RealGramFaceMask, animated: Bool) {
        guard let layoutState = self.layoutState else {
            self.centered = mask
            return
        }
        let step = layoutState.side + self.spacing(layoutState.side)
        self.scrollView.setContentOffset(CGPoint(x: step * CGFloat(self.index(of: mask)), y: 0.0), animated: animated)
    }

    @objc private func itemTapped(_ recognizer: UITapGestureRecognizer) {
        guard let item = recognizer.view as? Item else {
            return
        }
        self.scroll(to: item.face, animated: true)
        if item.face == self.centered {
            self.apply()
        }
    }

    /// A round lens in the middle: the items near it grow, those further off step back.
    private func updateItems() {
        guard let layoutState = self.layoutState else {
            return
        }
        let center = self.scrollView.contentOffset.x + layoutState.size.width / 2.0
        let step = layoutState.side + self.spacing(layoutState.side)
        for item in self.items {
            let distance = min(1.0, abs(item.center.x - center) / step)
            let far = min(1.0, max(0.0, abs(item.center.x - center) / step - 1.0) / 2.5)
            let scale = 1.0 - 0.20 * distance - 0.10 * far
            item.transform = CGAffineTransform(scaleX: scale, y: scale)
            item.alpha = 1.0 - 0.22 * distance - 0.25 * far
        }
    }

    private func updateTitle(animated: Bool) {
        guard let layoutState = self.layoutState else {
            return
        }
        self.titleLabel.text = self.centered.title(isRussian: self.isRussian)
        self.titleLabel.sizeToFit()
        let labelSize = CGSize(width: ceil(self.titleLabel.bounds.width), height: ceil(self.titleLabel.bounds.height))
        let size = CGSize(width: labelSize.width + 18.0, height: RealGramMaskCarousel.titleHeight)
        let transition: ComponentTransition = animated ? .spring(duration: 0.3) : .immediate
        transition.setFrame(view: self.titleBackgroundView, frame: CGRect(x: floor((layoutState.size.width - size.width) / 2.0), y: layoutState.side + 6.0, width: size.width, height: size.height))
        self.titleBackgroundView.update(size: size, cornerRadius: size.height / 2.0, isDark: layoutState.appearance.isDark, tintColor: .init(kind: .panel), transition: transition)
        self.titleLabel.bounds = CGRect(origin: CGPoint(), size: labelSize)
        transition.setPosition(view: self.titleLabel, position: CGPoint(x: size.width / 2.0, y: size.height / 2.0))
        if animated {
            self.titleLabel.layer.animateAlpha(from: 0.2, to: 1.0, duration: 0.18)
        }
    }

    private func updateAccessibility() {
        for item in self.items {
            item.accessibilityTraits = item.face == self.wornMask ? [.button, .selected] : [.button]
        }
    }

    private func apply() {
        self.applyTimer?.invalidate()
        self.applyTimer = nil
        guard self.wornMask != self.centered else {
            return
        }
        self.wornMask = self.centered
        self.updateAccessibility()
        self.onSelect?(self.centered)
    }

    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard !self.ignoresScrolling, let layoutState = self.layoutState else {
            return
        }
        self.updateItems()
        let step = layoutState.side + self.spacing(layoutState.side)
        let index = min(self.items.count - 1, max(0, Int((scrollView.contentOffset.x / step).rounded())))
        let mask = self.items[index].face
        guard mask != self.centered else {
            return
        }
        self.centered = mask
        self.updateTitle(animated: true)
        self.hapticFeedback.tap()

        // Masks flying past are not put on, one that stays in the lens is, without waiting for the row to stop.
        self.applyTimer?.invalidate()
        let timer = Foundation.Timer(timeInterval: 0.12, repeats: false, block: { [weak self] _ in
            self?.apply()
        })
        RunLoop.main.add(timer, forMode: .common)
        self.applyTimer = timer
    }

    public func scrollViewWillEndDragging(_ scrollView: UIScrollView, withVelocity velocity: CGPoint, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        guard let layoutState = self.layoutState else {
            return
        }
        let step = layoutState.side + self.spacing(layoutState.side)
        let index = min(CGFloat(self.items.count - 1), max(0.0, (targetContentOffset.pointee.x / step).rounded()))
        targetContentOffset.pointee.x = index * step
    }

    public func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        self.apply()
    }

    public func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        self.apply()
    }

    public func animateIn() {
        self.layer.animateAlpha(from: 0.0, to: 1.0, duration: 0.25)
        self.layer.animateSpring(from: 0.8 as NSNumber, to: 1.0 as NSNumber, keyPath: "transform.scale", duration: 0.5, damping: 92.0)
        for (index, item) in self.items.enumerated() {
            let distance = abs(index - self.index(of: self.centered))
            item.imageView.layer.animateSpring(from: 0.2 as NSNumber, to: 1.0 as NSNumber, keyPath: "transform.scale", duration: 0.55, delay: 0.04 * Double(min(4, distance)), damping: 84.0)
        }
    }

    public func animateOut(completion: @escaping () -> Void) {
        self.isUserInteractionEnabled = false
        self.layer.animateScale(from: 1.0, to: 0.85, duration: 0.2, removeOnCompletion: false)
        self.layer.animateAlpha(from: 1.0, to: 0.0, duration: 0.2, removeOnCompletion: false, completion: { _ in
            completion()
        })
    }
}
