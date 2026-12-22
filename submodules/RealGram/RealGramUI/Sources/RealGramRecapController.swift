import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramPresentationData
import AccountContext
import RealGramCore
import RealGramIcons

private final class RealGramRecapView: UIView, UIScrollViewDelegate {
    private let presentationData: PresentationData
    private let scrollView = UIScrollView()
    private var imageViews: [UIImageView] = []
    private let pageControl = UIPageControl()
    private let statusLabel = UILabel()
    private let progressView = UIProgressView(progressViewStyle: .default)
    private let noteLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private let namesButton = UIButton(type: .system)
    private let recountButton = UIButton(type: .system)
    private let shareButton = UIButton(type: .system)

    var close: (() -> Void)?
    var recount: (() -> Void)?
    var share: ((UIImage) -> Void)?

    private var recap: RealGramRecap?
    private var hidesNames = false
    private var images: [UIImage] = []
    private var layoutParams: (size: CGSize, insets: UIEdgeInsets)?

    init(presentationData: PresentationData) {
        self.presentationData = presentationData
        super.init(frame: CGRect())
        self.backgroundColor = UIColor(rgb: 0x0d0a1a)

        self.scrollView.isPagingEnabled = true
        self.scrollView.showsHorizontalScrollIndicator = false
        self.scrollView.contentInsetAdjustmentBehavior = .never
        self.scrollView.delegate = self
        self.addSubview(self.scrollView)
        self.pageControl.isUserInteractionEnabled = false
        self.addSubview(self.pageControl)

        self.statusLabel.font = UIFont.systemFont(ofSize: 20.0, weight: .semibold)
        self.statusLabel.textColor = .white
        self.statusLabel.textAlignment = .center
        self.statusLabel.numberOfLines = 0
        self.addSubview(self.statusLabel)
        self.progressView.progressTintColor = RealGramIcons.violet[0]
        self.progressView.trackTintColor = UIColor(white: 1.0, alpha: 0.15)
        self.addSubview(self.progressView)

        self.noteLabel.font = UIFont.systemFont(ofSize: 12.0)
        self.noteLabel.textColor = UIColor(white: 1.0, alpha: 0.55)
        self.noteLabel.textAlignment = .center
        self.noteLabel.numberOfLines = 0
        self.addSubview(self.noteLabel)

        for button in [self.closeButton, self.namesButton, self.recountButton, self.shareButton] {
            button.setTitleColor(.white, for: .normal)
            button.titleLabel?.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
            button.titleLabel?.adjustsFontSizeToFitWidth = true
            self.addSubview(button)
        }
        self.closeButton.setTitle(self.t("Закрыть", "Close"), for: .normal)
        self.closeButton.addTarget(self, action: #selector(self.closePressed), for: .touchUpInside)
        self.recountButton.setTitle(self.t("Пересчитать", "Count Again"), for: .normal)
        self.recountButton.addTarget(self, action: #selector(self.recountPressed), for: .touchUpInside)
        self.namesButton.addTarget(self, action: #selector(self.namesPressed), for: .touchUpInside)
        self.shareButton.setTitle(self.t("Поделиться", "Share"), for: .normal)
        self.shareButton.addTarget(self, action: #selector(self.sharePressed), for: .touchUpInside)
        self.shareButton.backgroundColor = RealGramIcons.violet[0]
        self.shareButton.layer.cornerRadius = 25.0
        self.showProgress(0.0)
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    private func t(_ russian: String, _ english: String) -> String {
        return RealGramStrings.t(self.presentationData, russian, english)
    }

    private func setContentHidden(_ isHidden: Bool) {
        let views: [UIView] = [self.scrollView, self.pageControl, self.noteLabel, self.namesButton, self.recountButton, self.shareButton]
        for view in views {
            view.isHidden = isHidden
        }
    }

    func showProgress(_ value: Double) {
        self.setContentHidden(true)
        self.statusLabel.isHidden = false
        self.progressView.isHidden = false
        self.statusLabel.text = self.t("Считаю ваш год…\nЭто может занять пару минут.", "Counting your year…\nThis can take a couple of minutes.")
        self.progressView.setProgress(Float(value), animated: value > 0.0)
        self.relayout()
    }

    func show(_ recap: RealGramRecap) {
        self.recap = recap
        self.progressView.isHidden = true
        if recap.total == 0 {
            self.setContentHidden(true)
            self.recountButton.isHidden = false
            self.statusLabel.isHidden = false
            self.statusLabel.text = self.t("В личных чатах не нашлось сообщений за \(recap.year) год. Если нет интернета, попробуйте позже.", "No messages of \(recap.year) were found in private chats. If you are offline, try again later.")
            self.relayout()
            return
        }
        self.statusLabel.isHidden = true
        self.setContentHidden(false)
        self.noteLabel.text = self.t("Посчитано на телефоне. Общее число: до 30 чатов. Остальное: по \(recap.sampleCount) последним сообщениям самых активных чатов.", "Counted on the phone. The total: up to 30 chats. The rest: the latest \(recap.sampleCount) messages of the most active chats.")
        self.render()
    }

    private func render() {
        guard let recap = self.recap else {
            return
        }
        self.namesButton.setTitle(self.hidesNames ? self.t("С именами", "Show Names") : self.t("Без имён", "Hide Names"), for: .normal)
        self.images = RealGramRecapCard.images(recap: recap, hidesNames: self.hidesNames, presentationData: self.presentationData)
        for view in self.imageViews {
            view.removeFromSuperview()
        }
        self.imageViews = self.images.map { image -> UIImageView in
            let view = UIImageView(image: image)
            view.contentMode = .scaleAspectFill
            view.clipsToBounds = true
            view.layer.cornerRadius = 24.0
            self.scrollView.addSubview(view)
            return view
        }
        self.pageControl.numberOfPages = self.images.count
        self.relayout()
    }

    private func relayout() {
        if let (size, insets) = self.layoutParams {
            self.update(size: size, insets: insets)
        }
    }

    func update(size: CGSize, insets: UIEdgeInsets) {
        let widthChanged = self.layoutParams?.size.width != size.width
        let page = self.pageControl.currentPage
        self.layoutParams = (size, insets)
        let side = 16.0 + max(insets.left, insets.right)
        let width = size.width - side * 2.0
        let buttonWidth = floor(width / 3.0)
        let top = insets.top + 6.0
        self.closeButton.frame = CGRect(x: side, y: top, width: buttonWidth, height: 44.0)
        self.recountButton.frame = CGRect(x: side + buttonWidth, y: top, width: buttonWidth, height: 44.0)
        self.namesButton.frame = CGRect(x: side + buttonWidth * 2.0, y: top, width: buttonWidth, height: 44.0)

        let shareWidth = min(width, 420.0)
        self.shareButton.frame = CGRect(x: floor((size.width - shareWidth) / 2.0), y: size.height - max(16.0, insets.bottom) - 50.0, width: shareWidth, height: 50.0)
        let noteHeight = ceil(self.noteLabel.sizeThatFits(CGSize(width: width, height: 1000.0)).height)
        self.noteLabel.frame = CGRect(x: side, y: self.shareButton.frame.minY - 10.0 - noteHeight, width: width, height: noteHeight)
        self.pageControl.frame = CGRect(x: 0.0, y: self.noteLabel.frame.minY - 30.0, width: size.width, height: 26.0)

        let area = CGRect(x: 0.0, y: top + 50.0, width: size.width, height: max(1.0, self.pageControl.frame.minY - top - 56.0))
        self.scrollView.frame = area
        self.scrollView.contentSize = CGSize(width: size.width * CGFloat(self.imageViews.count), height: area.height)
        let scale = min(width / RealGramRecapCard.size.width, area.height / RealGramRecapCard.size.height)
        let cardSize = CGSize(width: floor(RealGramRecapCard.size.width * scale), height: floor(RealGramRecapCard.size.height * scale))
        for (index, view) in self.imageViews.enumerated() {
            let x = CGFloat(index) * size.width + floor((size.width - cardSize.width) / 2.0)
            view.frame = CGRect(origin: CGPoint(x: x, y: floor((area.height - cardSize.height) / 2.0)), size: cardSize)
        }
        if widthChanged {
            self.scrollView.contentOffset = CGPoint(x: CGFloat(page) * size.width, y: 0.0)
        }

        let statusWidth = min(size.width - 64.0, 420.0)
        let statusHeight = ceil(self.statusLabel.sizeThatFits(CGSize(width: statusWidth, height: 1000.0)).height)
        self.statusLabel.frame = CGRect(x: floor((size.width - statusWidth) / 2.0), y: floor(size.height * 0.42), width: statusWidth, height: statusHeight)
        self.progressView.frame = CGRect(x: self.statusLabel.frame.minX, y: self.statusLabel.frame.maxY + 24.0, width: statusWidth, height: 4.0)
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        if scrollView.bounds.width > 0.0 && !self.imageViews.isEmpty {
            let page = Int((scrollView.contentOffset.x / scrollView.bounds.width).rounded())
            self.pageControl.currentPage = max(0, min(self.imageViews.count - 1, page))
        }
    }

    @objc private func closePressed() {
        self.close?()
    }

    @objc private func recountPressed() {
        self.recount?()
    }

    @objc private func namesPressed() {
        self.hidesNames = !self.hidesNames
        self.render()
    }

    @objc private func sharePressed() {
        let page = self.pageControl.currentPage
        if page >= 0 && page < self.images.count {
            self.share?(self.images[page])
        }
    }
}

private final class RealGramRecapController: ViewController {
    private let context: AccountContext
    private let disposable = MetaDisposable()
    private var contentView: RealGramRecapView?

    init(context: AccountContext) {
        self.context = context
        super.init(navigationBarPresentationData: nil)
        self.navigationPresentation = .modal
        self.statusBar.statusBarStyle = .White
    }

    required init(coder aDecoder: NSCoder) {
        preconditionFailure()
    }

    deinit {
        self.disposable.dispose()
    }

    override func loadDisplayNode() {
        self.displayNode = ASDisplayNode()
        let contentView = RealGramRecapView(presentationData: self.context.sharedContext.currentPresentationData.with { $0 })
        self.contentView = contentView
        self.displayNode.view.addSubview(contentView)
        contentView.close = { [weak self] in
            self?.dismiss()
        }
        contentView.recount = { [weak self] in
            self?.count()
        }
        contentView.share = { [weak self, weak contentView] image in
            guard let self, let contentView else {
                return
            }
            let activity = UIActivityViewController(activityItems: [image], applicationActivities: nil)
            if let popover = activity.popoverPresentationController {
                popover.sourceView = contentView
                popover.sourceRect = CGRect(x: contentView.bounds.midX, y: contentView.bounds.maxY - 80.0, width: 1.0, height: 1.0)
            }
            self.context.sharedContext.applicationBindings.presentNativeController(activity)
        }
        if let saved = RealGramRecapCounter.saved(context: self.context) {
            contentView.show(saved)
        } else {
            self.count()
        }
        self.displayNodeDidLoad()
    }

    private func count() {
        self.contentView?.showProgress(0.0)
        let context = self.context
        self.disposable.set((RealGramRecapCounter.count(context: context)
        |> deliverOnMainQueue).startStrict(next: { [weak self] progress in
            switch progress {
            case let .counting(value):
                self?.contentView?.showProgress(value)
            case let .done(recap):
                if recap.total > 0 {
                    RealGramRecapCounter.save(context: context, recap: recap)
                }
                self?.contentView?.show(recap)
            }
        }))
    }

    override func containerLayoutUpdated(_ layout: ContainerViewLayout, transition: ContainedViewLayoutTransition) {
        super.containerLayoutUpdated(layout, transition: transition)
        guard let contentView = self.contentView else {
            return
        }
        contentView.frame = CGRect(origin: CGPoint(), size: layout.size)
        let insets = layout.insets(options: [.statusBar])
        contentView.update(size: layout.size, insets: UIEdgeInsets(top: insets.top, left: layout.safeInsets.left, bottom: insets.bottom, right: layout.safeInsets.right))
    }
}

/// RealGram ▸ Year in Review: the user's private chats of the year as cards to share.
public func realGramRecapController(context: AccountContext) -> ViewController {
    return RealGramRecapController(context: context)
}
