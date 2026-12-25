import Foundation
import UIKit
import UIKit.UIGestureRecognizerSubclass
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramPresentationData
import AccountContext
import RealGramCore
import RealGramIcons

/// What a sheet says above its buttons.
struct RealGramSheetContent {
    struct Item {
        /// An SF Symbol's name.
        var icon: String
        var title: String
        var text: String
    }

    var icon: UIImage?
    var title: String
    var subtitle: String
    var items: [Item]
}

/// A sheet over whatever is on screen: a title, rows with icons, a hint, one button that also shows progress, and a
/// second one to put it away.
private final class RealGramSheetView: UIView {
    private let dimView = UIView()
    private let panel = UIView()
    private let grabber = UIView()
    private let closeButton = UIButton(type: .system)
    private let iconView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private let scrollView = UIScrollView()
    private let listView = UIView()
    private var rows: [(icon: UIImageView, title: UILabel, text: UILabel, separator: UIView)] = []
    private let hintLabel = UILabel()
    private let button = UIButton(type: .custom)
    private let buttonFill = CAGradientLayer()
    private let laterButton = UIButton(type: .system)

    private var progress: CGFloat = 1.0
    private var layoutParams: (size: CGSize, insets: UIEdgeInsets)?

    var action: (() -> Void)?
    var closed: (() -> Void)?

    init(presentationData: PresentationData, content: RealGramSheetContent) {
        super.init(frame: CGRect())
        let theme = presentationData.theme

        self.dimView.backgroundColor = UIColor(white: 0.0, alpha: 0.45)
        self.dimView.alpha = 0.0
        self.dimView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(self.closePressed)))
        self.addSubview(self.dimView)

        self.panel.backgroundColor = theme.list.modalBlocksBackgroundColor
        self.panel.layer.cornerRadius = 34.0
        self.panel.layer.cornerCurve = .continuous
        self.panel.layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        self.panel.clipsToBounds = true
        self.panel.accessibilityViewIsModal = true
        self.addSubview(self.panel)
        self.panel.addGestureRecognizer(RealGramSheetPanRecognizer(target: self, action: #selector(self.panned(_:))))

        self.grabber.backgroundColor = theme.list.itemSecondaryTextColor.withAlphaComponent(0.35)
        self.grabber.layer.cornerRadius = 2.5
        self.panel.addSubview(self.grabber)

        self.iconView.image = content.icon
        self.panel.addSubview(self.iconView)

        self.titleLabel.text = content.title
        self.titleLabel.font = UIFont.systemFont(ofSize: 26.0, weight: .bold)
        self.titleLabel.textColor = theme.list.itemPrimaryTextColor
        self.titleLabel.accessibilityTraits = .header
        self.subtitleLabel.text = content.subtitle
        self.subtitleLabel.font = UIFont.systemFont(ofSize: 15.0)
        self.subtitleLabel.textColor = theme.list.itemSecondaryTextColor
        for label in [self.titleLabel, self.subtitleLabel] {
            label.textAlignment = .center
            label.numberOfLines = 0
            self.panel.addSubview(label)
        }

        self.scrollView.contentInsetAdjustmentBehavior = .never
        self.scrollView.showsVerticalScrollIndicator = false
        self.panel.addSubview(self.scrollView)
        self.listView.backgroundColor = theme.list.itemModalBlocksBackgroundColor
        self.listView.layer.cornerRadius = 26.0
        self.listView.layer.cornerCurve = .continuous
        self.listView.clipsToBounds = true
        self.scrollView.addSubview(self.listView)

        let colors: [[UIColor]] = [RealGramIcons.violet, RealGramIcons.blue, RealGramIcons.pink, RealGramIcons.orange, RealGramIcons.green, RealGramIcons.aiColors]
        for (index, item) in content.items.enumerated() {
            // A newer version's list may name a symbol this iOS does not have.
            let symbol = UIImage(systemName: item.icon) == nil ? "sparkles" : item.icon
            let icon = UIImageView(image: RealGramIcons.heroIcon(symbol, colors: colors[index % colors.count], side: 34.0))
            let title = UILabel()
            title.text = item.title
            title.font = UIFont.systemFont(ofSize: 16.0, weight: .semibold)
            title.textColor = theme.list.itemPrimaryTextColor
            title.numberOfLines = 0
            let text = UILabel()
            text.text = item.text
            text.font = UIFont.systemFont(ofSize: 14.0)
            text.textColor = theme.list.itemSecondaryTextColor
            text.numberOfLines = 0
            let separator = UIView()
            separator.backgroundColor = theme.list.itemBlocksSeparatorColor
            separator.isHidden = index == 0
            let views: [UIView] = [icon, title, text, separator]
            for view in views {
                self.listView.addSubview(view)
            }
            self.rows.append((icon, title, text, separator))
        }

        self.hintLabel.font = UIFont.systemFont(ofSize: 13.0)
        self.hintLabel.textColor = theme.list.itemSecondaryTextColor
        self.hintLabel.textAlignment = .center
        self.hintLabel.numberOfLines = 0
        self.panel.addSubview(self.hintLabel)

        self.button.backgroundColor = RealGramIcons.violet[0].withAlphaComponent(0.35)
        self.button.layer.cornerRadius = 26.0
        self.button.layer.cornerCurve = .continuous
        self.button.clipsToBounds = true
        self.buttonFill.colors = RealGramIcons.violet.map { $0.cgColor }
        self.buttonFill.startPoint = CGPoint(x: 0.0, y: 0.0)
        self.buttonFill.endPoint = CGPoint(x: 1.0, y: 1.0)
        self.button.layer.insertSublayer(self.buttonFill, at: 0)
        self.button.setTitleColor(.white, for: .normal)
        self.button.titleLabel?.font = UIFont.monospacedDigitSystemFont(ofSize: 17.0, weight: .semibold)
        self.button.addTarget(self, action: #selector(self.buttonPressed), for: .touchUpInside)
        self.panel.addSubview(self.button)

        self.laterButton.setTitleColor(theme.list.itemAccentColor, for: .normal)
        self.laterButton.titleLabel?.font = UIFont.systemFont(ofSize: 17.0)
        self.laterButton.addTarget(self, action: #selector(self.closePressed), for: .touchUpInside)
        self.panel.addSubview(self.laterButton)

        self.closeButton.setImage(UIImage(systemName: "xmark", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13.0, weight: .bold)), for: .normal)
        self.closeButton.tintColor = theme.list.itemSecondaryTextColor
        self.closeButton.backgroundColor = theme.list.itemSecondaryTextColor.withAlphaComponent(0.14)
        self.closeButton.layer.cornerRadius = 15.0
        self.closeButton.accessibilityLabel = presentationData.strings.Common_Close
        self.closeButton.addTarget(self, action: #selector(self.closePressed), for: .touchUpInside)
        self.panel.addSubview(self.closeButton)
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    /// `progress` fills the button from the left. No `later` hides the second button.
    func show(button title: String, later: String?, hint: String, progress: CGFloat) {
        self.progress = progress
        UIView.performWithoutAnimation {
            self.button.setTitle(title, for: .normal)
            self.laterButton.setTitle(later, for: .normal)
            self.button.layoutIfNeeded()
            self.laterButton.layoutIfNeeded()
        }
        self.laterButton.isHidden = later == nil
        self.hintLabel.text = hint
        if let (size, insets) = self.layoutParams {
            self.update(size: size, insets: insets)
        }
    }

    func update(size: CGSize, insets: UIEdgeInsets) {
        self.layoutParams = (size, insets)
        self.dimView.frame = CGRect(origin: CGPoint(), size: size)

        func fit(_ label: UILabel, _ width: CGFloat) -> CGFloat {
            return ceil(label.sizeThatFits(CGSize(width: width, height: 10_000.0)).height)
        }
        let panelWidth = min(size.width, 560.0)
        let sideInset = 20.0 + max(0.0, max(insets.left, insets.right) - (size.width - panelWidth) / 2.0)
        let width = panelWidth - sideInset * 2.0
        self.grabber.frame = CGRect(x: floor((panelWidth - 36.0) / 2.0), y: 6.0, width: 36.0, height: 5.0)
        self.closeButton.frame = CGRect(x: panelWidth - sideInset - 30.0, y: 20.0, width: 30.0, height: 30.0)
        self.iconView.frame = CGRect(x: floor((panelWidth - 84.0) / 2.0), y: 30.0, width: 84.0, height: 84.0)
        self.titleLabel.frame = CGRect(x: sideInset, y: 128.0, width: width, height: fit(self.titleLabel, width))
        self.subtitleLabel.frame = CGRect(x: sideInset, y: self.titleLabel.frame.maxY + 4.0, width: width, height: fit(self.subtitleLabel, width))
        let listTop = self.subtitleLabel.frame.maxY + 20.0

        let textX: CGFloat = 16.0 + 34.0 + 14.0
        let textWidth = width - textX - 16.0
        var y: CGFloat = 0.0
        for row in self.rows {
            row.separator.frame = CGRect(x: textX, y: y, width: width - textX, height: UIScreenPixel)
            row.icon.frame = CGRect(x: 16.0, y: y + 14.0, width: 34.0, height: 34.0)
            row.title.frame = CGRect(x: textX, y: y + 12.0, width: textWidth, height: fit(row.title, textWidth))
            row.text.frame = CGRect(x: textX, y: row.title.frame.maxY + 2.0, width: textWidth, height: fit(row.text, textWidth))
            y = max(row.icon.frame.maxY + 2.0, row.text.frame.maxY) + 12.0
        }
        self.listView.frame = CGRect(x: 0.0, y: 0.0, width: width, height: y)

        let hintHeight = fit(self.hintLabel, width)
        // The hint, the two buttons and the gaps around them.
        let bottomHeight = hintHeight + 130.0 + max(12.0, insets.bottom)
        let maxHeight = size.height - insets.top - 20.0
        let listHeight = max(60.0, min(y, maxHeight - listTop - bottomHeight))
        self.scrollView.frame = CGRect(x: sideInset, y: listTop, width: width, height: listHeight)
        self.scrollView.contentSize = CGSize(width: width, height: y)
        self.scrollView.isScrollEnabled = y > listHeight
        self.hintLabel.frame = CGRect(x: sideInset, y: self.scrollView.frame.maxY + 16.0, width: width, height: hintHeight)
        self.button.frame = CGRect(x: sideInset, y: self.hintLabel.frame.maxY + 12.0, width: width, height: 52.0)
        self.laterButton.frame = CGRect(x: sideInset, y: self.button.frame.maxY + 6.0, width: width, height: 44.0)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.buttonFill.frame = CGRect(x: 0.0, y: 0.0, width: width * self.progress, height: 52.0)
        CATransaction.commit()

        let height = listTop + listHeight + bottomHeight
        self.panel.bounds = CGRect(x: 0.0, y: 0.0, width: panelWidth, height: height)
        self.panel.center = CGPoint(x: size.width / 2.0, y: size.height - height / 2.0)
    }

    // MARK: - Coming and going

    func animateIn() {
        self.panel.transform = CGAffineTransform(translationX: 0.0, y: self.panel.bounds.height)
        UIView.animate(withDuration: 0.5, delay: 0.0, usingSpringWithDamping: 0.88, initialSpringVelocity: 0.0, options: [.allowUserInteraction], animations: {
            self.dimView.alpha = 1.0
            self.panel.transform = .identity
        }, completion: { _ in
            UIAccessibility.post(notification: .screenChanged, argument: self.titleLabel)
        })
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }

    func animateOut(completion: @escaping () -> Void) {
        UIView.animate(withDuration: 0.25, delay: 0.0, options: [.curveEaseIn], animations: {
            self.dimView.alpha = 0.0
            self.panel.transform = CGAffineTransform(translationX: 0.0, y: self.panel.bounds.height)
        }, completion: { _ in
            completion()
        })
    }

    @objc private func panned(_ recognizer: UIPanGestureRecognizer) {
        let offset = max(0.0, recognizer.translation(in: self).y)
        switch recognizer.state {
        case .changed:
            self.panel.transform = CGAffineTransform(translationX: 0.0, y: offset)
        case .ended, .cancelled:
            if recognizer.state == .ended && (offset > 120.0 || recognizer.velocity(in: self).y > 900.0) {
                self.closed?()
            } else {
                UIView.animate(withDuration: 0.35, delay: 0.0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.0, options: [.allowUserInteraction], animations: {
                    self.panel.transform = .identity
                }, completion: nil)
            }
        default:
            break
        }
    }

    @objc private func closePressed() {
        self.closed?()
    }

    @objc private func buttonPressed() {
        self.action?()
    }
}

/// Drags the panel by anything but a list that scrolls.
private final class RealGramSheetPanRecognizer: UIPanGestureRecognizer {
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        var view = touches.first?.view
        while let current = view, current !== self.view {
            if let scrollView = current as? UIScrollView, scrollView.isScrollEnabled {
                self.state = .failed
                return
            }
            view = current.superview
        }
        super.touchesBegan(touches, with: event)
    }
}

/// A sheet's window. What is in it and what its buttons do is up to the subclass.
class RealGramSheetController: ViewController {
    let context: AccountContext
    private let content: RealGramSheetContent
    private var sheetView: RealGramSheetView?
    private var isClosing = false

    init(context: AccountContext, content: RealGramSheetContent) {
        self.context = context
        self.content = content
        super.init(navigationBarPresentationData: nil)
        self.statusBar.statusBarStyle = .Ignore
        self.blocksBackgroundWhenInOverlay = true
    }

    required init(coder aDecoder: NSCoder) {
        preconditionFailure()
    }

    func t(_ russian: String, _ english: String) -> String {
        return RealGramStrings.t(self.context.sharedContext.currentPresentationData.with { $0 }, russian, english)
    }

    /// Says what the buttons and the hint are now, through `show`.
    func updateButtons() {
    }

    func buttonPressed() {
    }

    /// The sheet is gone, by either button or a swipe.
    func didClose() {
    }

    func show(button: String, later: String?, hint: String, progress: CGFloat = 1.0) {
        self.sheetView?.show(button: button, later: later, hint: hint, progress: progress)
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        let sheetView = RealGramSheetView(presentationData: self.context.sharedContext.currentPresentationData.with { $0 }, content: self.content)
        self.sheetView = sheetView
        self.displayNode.view.addSubview(sheetView)
        sheetView.closed = { [weak self] in
            self?.close()
        }
        sheetView.action = { [weak self] in
            self?.buttonPressed()
        }
        self.updateButtons()
        self.displayNodeDidLoad()
    }

    func close() {
        if self.isClosing {
            return
        }
        self.isClosing = true
        self.sheetView?.animateOut(completion: { [weak self] in
            guard let self else {
                return
            }
            self.presentingViewController?.dismiss(animated: false, completion: nil)
            self.didClose()
        })
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        self.sheetView?.animateIn()
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        guard let sheetView = self.sheetView else {
            return
        }
        sheetView.frame = CGRect(origin: CGPoint(), size: layout.size)
        let insets = layout.insets(options: [.statusBar])
        sheetView.update(size: layout.size, insets: UIEdgeInsets(top: insets.top, left: layout.safeInsets.left, bottom: insets.bottom, right: layout.safeInsets.right))
    }
}
