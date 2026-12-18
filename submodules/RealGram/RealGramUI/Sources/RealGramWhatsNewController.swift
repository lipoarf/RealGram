import Foundation
import UIKit
import Display
import AsyncDisplayKit
import TelegramPresentationData
import AccountContext
import RealGramCore
import RealGramIcons

/// A RealGram version as a page: its name on RealGram's gradient, what is new as rows with icons, and a button.
private final class RealGramWhatsNewView: UIView {
    private let scrollView = UIScrollView()
    private let headerGradient = CAGradientLayer()
    private let emblemView = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private var rows: [(icon: UIView, title: UILabel, text: UILabel)] = []
    private let button = UIButton(type: .custom)
    private let secondaryButton = UIButton(type: .system)
    private let buttonGradient = CAGradientLayer()

    private let action: () -> Void
    private let secondaryAction: (() -> Void)?

    init(theme: PresentationTheme, title: String, subtitle: String, items: [RealGramRelease.Item], buttonTitle: String, secondaryTitle: String?, action: @escaping () -> Void, secondaryAction: (() -> Void)?) {
        self.action = action
        self.secondaryAction = secondaryAction
        super.init(frame: CGRect())

        self.backgroundColor = theme.list.plainBackgroundColor
        self.scrollView.alwaysBounceVertical = true
        self.scrollView.contentInsetAdjustmentBehavior = .never
        self.scrollView.showsVerticalScrollIndicator = false
        self.addSubview(self.scrollView)

        let accent = RealGramIcons.violet[0]
        self.headerGradient.colors = [accent.withAlphaComponent(0.45).cgColor, accent.withAlphaComponent(0.0).cgColor]
        self.scrollView.layer.addSublayer(self.headerGradient)

        self.emblemView.image = RealGramIcons.aiEmblem(size: 96.0)
        self.emblemView.isAccessibilityElement = false
        self.scrollView.addSubview(self.emblemView)

        self.titleLabel.text = title
        self.titleLabel.font = UIFont.systemFont(ofSize: 30.0, weight: .bold)
        self.titleLabel.textColor = theme.list.itemPrimaryTextColor
        self.titleLabel.textAlignment = .center
        self.titleLabel.numberOfLines = 0
        self.titleLabel.accessibilityTraits = .header
        self.scrollView.addSubview(self.titleLabel)

        self.subtitleLabel.text = subtitle
        self.subtitleLabel.font = UIFont.systemFont(ofSize: 17.0)
        self.subtitleLabel.textColor = theme.list.itemSecondaryTextColor
        self.subtitleLabel.textAlignment = .center
        self.subtitleLabel.numberOfLines = 0
        self.scrollView.addSubview(self.subtitleLabel)

        for item in items {
            let icon = UIView()
            icon.backgroundColor = accent.withAlphaComponent(0.16)
            icon.layer.cornerRadius = 12.0
            let configuration = UIImage.SymbolConfiguration(pointSize: 19.0, weight: .semibold)
            // A newer version's list may name a symbol this iOS does not have.
            let symbol = UIImage(systemName: item.icon, withConfiguration: configuration) ?? UIImage(systemName: "sparkles", withConfiguration: configuration)
            let symbolView = UIImageView(image: symbol?.withRenderingMode(.alwaysTemplate))
            symbolView.tintColor = accent
            symbolView.contentMode = .center
            symbolView.frame = CGRect(x: 0.0, y: 0.0, width: 44.0, height: 44.0)
            icon.addSubview(symbolView)
            self.scrollView.addSubview(icon)

            let titleLabel = UILabel()
            titleLabel.text = item.title
            titleLabel.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
            titleLabel.textColor = theme.list.itemPrimaryTextColor
            titleLabel.numberOfLines = 0
            self.scrollView.addSubview(titleLabel)

            let textLabel = UILabel()
            textLabel.text = item.text
            textLabel.font = UIFont.systemFont(ofSize: 15.0)
            textLabel.textColor = theme.list.itemSecondaryTextColor
            textLabel.numberOfLines = 0
            self.scrollView.addSubview(textLabel)
            self.rows.append((icon, titleLabel, textLabel))
        }

        self.buttonGradient.colors = RealGramIcons.violet.map { $0.cgColor }
        self.buttonGradient.startPoint = CGPoint(x: 0.0, y: 0.0)
        self.buttonGradient.endPoint = CGPoint(x: 1.0, y: 1.0)
        self.button.layer.insertSublayer(self.buttonGradient, at: 0)
        self.button.layer.cornerRadius = 25.0
        self.button.clipsToBounds = true
        self.button.setTitle(buttonTitle, for: .normal)
        self.button.setTitleColor(.white, for: .normal)
        self.button.titleLabel?.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
        self.button.addTarget(self, action: #selector(self.buttonPressed), for: .touchUpInside)
        self.addSubview(self.button)

        if let secondaryTitle {
            self.secondaryButton.setTitle(secondaryTitle, for: .normal)
            self.secondaryButton.setTitleColor(theme.list.itemAccentColor, for: .normal)
            self.secondaryButton.titleLabel?.font = UIFont.systemFont(ofSize: 17.0)
            self.secondaryButton.addTarget(self, action: #selector(self.secondaryButtonPressed), for: .touchUpInside)
            self.addSubview(self.secondaryButton)
        }
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    @objc private func buttonPressed() {
        self.action()
    }

    @objc private func secondaryButtonPressed() {
        self.secondaryAction?()
    }

    func update(size: CGSize, insets: UIEdgeInsets) {
        let sideInset = max(24.0, (size.width - 520.0) / 2.0) + max(insets.left, insets.right)
        let width = size.width - sideInset * 2.0
        let hasSecondary = self.secondaryButton.superview != nil
        let bottomInset = max(16.0, insets.bottom) + (hasSecondary ? 44.0 : 0.0)
        self.button.frame = CGRect(x: sideInset, y: size.height - bottomInset - 50.0, width: width, height: 50.0)
        self.buttonGradient.frame = self.button.bounds
        if hasSecondary {
            self.secondaryButton.frame = CGRect(x: sideInset, y: self.button.frame.maxY + 4.0, width: width, height: 40.0)
        }

        func fit(_ label: UILabel, _ width: CGFloat) -> CGFloat {
            return ceil(label.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height)
        }
        var y = insets.top + 44.0
        self.headerGradient.frame = CGRect(x: 0.0, y: -400.0, width: size.width, height: 400.0 + y + 180.0)
        self.headerGradient.startPoint = CGPoint(x: 0.5, y: 400.0 / self.headerGradient.frame.height)
        self.headerGradient.endPoint = CGPoint(x: 0.5, y: 1.0)
        self.emblemView.frame = CGRect(x: floor((size.width - 96.0) / 2.0), y: y, width: 96.0, height: 96.0)
        y += 96.0 + 20.0
        self.titleLabel.frame = CGRect(x: sideInset, y: y, width: width, height: fit(self.titleLabel, width))
        y = self.titleLabel.frame.maxY + 6.0
        self.subtitleLabel.frame = CGRect(x: sideInset, y: y, width: width, height: fit(self.subtitleLabel, width))
        y = self.subtitleLabel.frame.maxY + 30.0
        let textX = sideInset + 44.0 + 16.0
        let textWidth = width - 44.0 - 16.0
        for row in self.rows {
            row.icon.frame = CGRect(x: sideInset, y: y + 1.0, width: 44.0, height: 44.0)
            row.title.frame = CGRect(x: textX, y: y, width: textWidth, height: fit(row.title, textWidth))
            row.text.frame = CGRect(x: textX, y: row.title.frame.maxY + 3.0, width: textWidth, height: fit(row.text, textWidth))
            y = max(row.icon.frame.maxY, row.text.frame.maxY) + 22.0
        }
        self.scrollView.frame = CGRect(x: 0.0, y: 0.0, width: size.width, height: self.button.frame.minY - 12.0)
        self.scrollView.contentSize = CGSize(width: size.width, height: y)
    }
}

public final class RealGramWhatsNewController: ViewController {
    private let makeView: (RealGramWhatsNewController) -> RealGramWhatsNewView
    private var contentView: RealGramWhatsNewView?

    fileprivate init(presentationData: PresentationData, makeView: @escaping (RealGramWhatsNewController) -> RealGramWhatsNewView) {
        self.makeView = makeView
        super.init(navigationBarPresentationData: nil)
        self.navigationPresentation = .modal
        self.statusBar.statusBarStyle = presentationData.theme.rootController.statusBarStyle.style
    }

    required init(coder aDecoder: NSCoder) {
        preconditionFailure()
    }

    override public func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        let contentView = self.makeView(self)
        self.contentView = contentView
        self.displayNode.view.addSubview(contentView)
        self.displayNodeDidLoad()
    }

    override public func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        guard let contentView = self.contentView else {
            return
        }
        contentView.frame = CGRect(origin: CGPoint(), size: layout.size)
        let insets = layout.insets(options: [.statusBar])
        contentView.update(size: layout.size, insets: UIEdgeInsets(top: insets.top, left: layout.safeInsets.left, bottom: insets.bottom, right: layout.safeInsets.right))
    }
}

/// What is new in `releases` (newest first): after an update, or from Settings.
public func realGramWhatsNewController(context: AccountContext, releases: [RealGramRelease]) -> ViewController {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    return RealGramWhatsNewController(presentationData: presentationData, makeView: { controller in
        return RealGramWhatsNewView(
            theme: presentationData.theme,
            title: "RealGram \(releases.first?.version ?? "")",
            subtitle: releases.first?.title ?? "",
            items: releases.flatMap { $0.items },
            buttonTitle: RealGramStrings.t(presentationData, "Продолжить", "Continue"),
            secondaryTitle: nil,
            action: { [weak controller] in
                controller?.dismiss()
            },
            secondaryAction: nil
        )
    })
}

/// A newer version that can be downloaded, and what is in it.
public func realGramUpdateAvailableController(context: AccountContext, release: RealGramRelease, download: @escaping () -> Void) -> ViewController {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    return RealGramWhatsNewController(presentationData: presentationData, makeView: { controller in
        return RealGramWhatsNewView(
            theme: presentationData.theme,
            title: RealGramStrings.t(presentationData, "Вышел RealGram \(release.version)", "RealGram \(release.version) is out"),
            subtitle: release.title,
            items: release.items,
            buttonTitle: RealGramStrings.t(presentationData, "Обновить", "Update"),
            secondaryTitle: RealGramStrings.t(presentationData, "Позже", "Later"),
            action: { [weak controller] in
                controller?.dismiss(completion: {
                    download()
                })
            },
            secondaryAction: { [weak controller] in
                controller?.dismiss()
            }
        )
    })
}
