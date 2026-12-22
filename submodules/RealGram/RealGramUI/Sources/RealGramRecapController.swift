import Foundation
import UIKit
import Display
import AsyncDisplayKit
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import AvatarNode
import RealGramCore
import RealGramIcons

/// The bars at the top that show which page this is and how long it stays.
private final class RealGramRecapSegments: UIView {
    private var tracks: [UIView] = []
    private var fills: [UIView] = []
    var count: Int = 0 {
        didSet {
            if self.count == oldValue {
                return
            }
            for track in self.tracks {
                track.removeFromSuperview()
            }
            self.tracks = []
            self.fills = []
            for _ in 0 ..< self.count {
                let track = UIView()
                track.backgroundColor = UIColor(white: 1.0, alpha: 0.28)
                track.layer.cornerRadius = 1.5
                track.clipsToBounds = true
                let fill = UIView()
                fill.backgroundColor = .white
                track.addSubview(fill)
                self.addSubview(track)
                self.tracks.append(track)
                self.fills.append(fill)
            }
            self.setNeedsLayout()
        }
    }
    private var index = 0
    private var progress: CGFloat = 0.0

    func update(index: Int, progress: CGFloat) {
        self.index = index
        self.progress = progress
        self.layoutFills()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if self.tracks.isEmpty {
            return
        }
        let spacing: CGFloat = 4.0
        let width = (self.bounds.width - spacing * CGFloat(self.tracks.count - 1)) / CGFloat(self.tracks.count)
        for (index, track) in self.tracks.enumerated() {
            track.frame = CGRect(x: CGFloat(index) * (width + spacing), y: 0.0, width: width, height: 3.0)
        }
        self.layoutFills()
    }

    private func layoutFills() {
        for (index, fill) in self.fills.enumerated() {
            let share: CGFloat = index < self.index ? 1.0 : (index == self.index ? self.progress : 0.0)
            fill.frame = CGRect(x: 0.0, y: 0.0, width: self.tracks[index].bounds.width * share, height: 3.0)
        }
    }
}

/// How far the count has come: a ring with the percentage in it.
private final class RealGramRecapProgressView: UIView {
    private let track = CAShapeLayer()
    private let fill = CAShapeLayer()
    private let percentLabel = UILabel()
    private let titleLabel = UILabel()
    private let textLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        self.isUserInteractionEnabled = false
        for layer in [self.track, self.fill] {
            layer.fillColor = nil
            layer.lineWidth = 14.0
            layer.lineCap = .round
            self.layer.addSublayer(layer)
        }
        self.track.strokeColor = UIColor(white: 1.0, alpha: 0.15).cgColor
        self.fill.strokeColor = UIColor(rgb: RealGramRecapPalette.all[0].accent).cgColor
        self.fill.strokeEnd = 0.0
        self.percentLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 44.0, weight: .heavy)
        self.titleLabel.font = UIFont.systemFont(ofSize: 24.0, weight: .bold)
        self.textLabel.font = UIFont.monospacedDigitSystemFont(ofSize: 16.0, weight: .medium)
        for label in [self.percentLabel, self.titleLabel, self.textLabel] {
            label.textColor = .white
            label.textAlignment = .center
            label.numberOfLines = 0
            self.addSubview(label)
        }
        self.textLabel.textColor = UIColor(white: 1.0, alpha: 0.72)
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    /// `progress` nil: nothing is being counted, only the texts show.
    func update(title: String, text: String, progress: CGFloat?) {
        self.titleLabel.text = title
        self.textLabel.text = text
        self.track.isHidden = progress == nil
        self.fill.isHidden = progress == nil
        self.percentLabel.isHidden = progress == nil
        self.percentLabel.text = "\(Int((progress ?? 0.0) * 100.0))%"
        self.fill.strokeEnd = progress ?? 0.0
        self.setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = self.bounds.size
        let center = CGPoint(x: size.width / 2.0, y: size.height * 0.36)
        let path = UIBezierPath(arcCenter: center, radius: 88.0, startAngle: -CGFloat.pi / 2.0, endAngle: CGFloat.pi * 1.5, clockwise: true).cgPath
        self.track.path = path
        self.fill.path = path
        self.percentLabel.frame = CGRect(x: center.x - 80.0, y: center.y - 30.0, width: 160.0, height: 60.0)
        let width = min(size.width - 56.0, 420.0)
        let x = (size.width - width) / 2.0
        let titleHeight = ceil(self.titleLabel.sizeThatFits(CGSize(width: width, height: 1000.0)).height)
        self.titleLabel.frame = CGRect(x: x, y: center.y + 128.0, width: width, height: titleHeight)
        let textHeight = ceil(self.textLabel.sizeThatFits(CGSize(width: width, height: 1000.0)).height)
        self.textLabel.frame = CGRect(x: x, y: self.titleLabel.frame.maxY + 10.0, width: width, height: textHeight)
    }
}

/// The recap like a story: pages turn by themselves, a tap on the right or left turns them, holding stops the time.
private final class RealGramRecapView: UIView, UIGestureRecognizerDelegate {
    private static let pageDuration: Double = 8.0

    private let presentationData: PresentationData
    private var background: RealGramRecapBackground
    private let pageHost = UIView()
    private let segments = RealGramRecapSegments()
    private let titleLabel = UILabel()
    private let closeButton = UIButton(type: .system)
    private let menuButton = UIButton(type: .system)
    private let shareButton = UIButton(type: .system)
    private let progressView = RealGramRecapProgressView()
    private var confetti: CAEmitterLayer?

    var close: (() -> Void)?
    var recount: (() -> Void)?
    var share: (([UIImage]) -> Void)?

    private var recap: RealGramRecap?
    private var avatars: [Int64: UIImage] = [:]
    private var hidesNames = false
    private var pages: [RealGramRecapPage] = []
    private var index = 0
    private var elapsed: Double = 0.0
    private var isHeld = false
    private var displayLink: CADisplayLink?
    private var lastTick: CFTimeInterval = 0.0
    private var layoutParams: (size: CGSize, insets: UIEdgeInsets)?

    init(presentationData: PresentationData) {
        self.presentationData = presentationData
        self.background = RealGramRecapBackground(palette: RealGramRecapPalette.all[0])
        super.init(frame: CGRect())
        self.backgroundColor = .black
        self.clipsToBounds = true
        self.addSubview(self.background)
        self.addSubview(self.progressView)
        self.addSubview(self.pageHost)
        self.pageHost.isUserInteractionEnabled = false
        self.addSubview(self.segments)
        self.segments.isUserInteractionEnabled = false

        self.titleLabel.font = UIFont.systemFont(ofSize: 15.0, weight: .semibold)
        self.titleLabel.textColor = .white
        self.titleLabel.text = self.t("Итоги года", "Year in Review")
        self.addSubview(self.titleLabel)

        let configuration = UIImage.SymbolConfiguration(pointSize: 15.0, weight: .bold)
        self.closeButton.setImage(UIImage(systemName: "xmark", withConfiguration: configuration), for: .normal)
        self.closeButton.accessibilityLabel = self.t("Закрыть", "Close")
        self.closeButton.addTarget(self, action: #selector(self.closePressed), for: .touchUpInside)
        self.menuButton.setImage(UIImage(systemName: "ellipsis", withConfiguration: configuration), for: .normal)
        self.menuButton.accessibilityLabel = self.t("Ещё", "More")
        self.menuButton.showsMenuAsPrimaryAction = true
        for button in [self.closeButton, self.menuButton] {
            button.tintColor = .white
            button.backgroundColor = UIColor(white: 1.0, alpha: 0.16)
            button.layer.cornerRadius = 18.0
            self.addSubview(button)
        }

        self.shareButton.setTitle("  " + self.t("Поделиться", "Share"), for: .normal)
        self.shareButton.setImage(UIImage(systemName: "square.and.arrow.up", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16.0, weight: .bold)), for: .normal)
        self.shareButton.tintColor = .black
        self.shareButton.setTitleColor(.black, for: .normal)
        self.shareButton.titleLabel?.font = UIFont.systemFont(ofSize: 17.0, weight: .semibold)
        self.shareButton.backgroundColor = .white
        self.shareButton.layer.cornerRadius = 25.0
        self.shareButton.addTarget(self, action: #selector(self.sharePressed), for: .touchUpInside)
        self.addSubview(self.shareButton)

        let tap = UITapGestureRecognizer(target: self, action: #selector(self.tapped(_:)))
        tap.delegate = self
        self.addGestureRecognizer(tap)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(self.held(_:)))
        hold.minimumPressDuration = 0.25
        hold.delegate = self
        self.addGestureRecognizer(hold)
        let swipe = UISwipeGestureRecognizer(target: self, action: #selector(self.closePressed))
        swipe.direction = .down
        self.addGestureRecognizer(swipe)

        self.background.startDrifting()
        self.setPagesHidden(true)
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    private func t(_ russian: String, _ english: String) -> String {
        return RealGramStrings.t(self.presentationData, russian, english)
    }

    private func setPagesHidden(_ isHidden: Bool) {
        let views: [UIView] = [self.pageHost, self.segments, self.shareButton, self.menuButton]
        for view in views {
            view.isHidden = isHidden
        }
        self.progressView.isHidden = !isHidden
        if isHidden {
            self.stopTime()
        }
    }

    // MARK: - Counting

    func show(_ state: RealGramRecapCounter.State) {
        self.setPagesHidden(true)
        switch state {
        case .idle:
            self.progressView.update(title: "", text: "", progress: nil)
        case let .looking(value):
            // Most of the work is ahead: a tenth of the ring is enough for this part.
            self.progressView.update(title: self.t("Смотрю, с кем вы общались", "Finding who you talked to"), text: self.t("Дальше прочитаю каждое сообщение года", "Next every message of the year is read"), progress: CGFloat(value) * 0.1)
        case let .reading(read, total):
            let share = total == 0 ? 0.0 : CGFloat(read) / CGFloat(total)
            self.progressView.update(title: self.t("Считаю весь ваш год", "Counting your whole year"), text: self.t("Прочитано сообщений: \(read) из \(total)\n\nЕсли переписок много, это займёт несколько минут. Можно закрыть этот экран и пользоваться RealGram: счёт продолжится.", "Messages read: \(read) of \(total)\n\nWith many chats it takes several minutes. You can close this screen and use RealGram: the count goes on."), progress: 0.1 + 0.9 * min(1.0, share))
        case .failed:
            self.progressView.update(title: self.t("Нет связи", "No Connection"), text: self.t("Откройте итоги ещё раз, когда появится интернет: счёт продолжится с того же места.", "Open the review again when you are online: the count goes on from the same place."), progress: nil)
        case .done:
            self.progressView.update(title: self.t("Сообщений не нашлось", "No Messages Found"), text: self.t("В личных чатах нет сообщений за этот год. Если нет интернета, попробуйте позже.", "There are no messages of this year in private chats. If you are offline, try again later."), progress: nil)
        }
        self.relayout()
    }

    // MARK: - Pages

    func show(_ recap: RealGramRecap, avatars: [Int64: UIImage]) {
        self.recap = recap
        self.avatars = avatars
        self.setPagesHidden(false)
        self.rebuild(index: 0)
    }

    private func makePages() -> [RealGramRecapPage] {
        guard let recap = self.recap else {
            return []
        }
        return RealGramRecapPages.make(recap: recap, avatars: self.avatars, hidesNames: self.hidesNames, presentationData: self.presentationData)
    }

    private func rebuild(index: Int) {
        for page in self.pages {
            page.removeFromSuperview()
        }
        self.pages = self.makePages()
        self.segments.count = self.pages.count
        self.updateMenu()
        self.open(index: min(index, max(0, self.pages.count - 1)))
    }

    private func updateMenu() {
        var actions: [UIAction] = []
        actions.append(UIAction(title: self.hidesNames ? self.t("Показать имена", "Show Names") : self.t("Скрыть имена", "Hide Names"), image: UIImage(systemName: self.hidesNames ? "eye" : "eye.slash"), handler: { [weak self] _ in
            guard let self else {
                return
            }
            self.hidesNames = !self.hidesNames
            self.rebuild(index: self.index)
        }))
        actions.append(UIAction(title: self.t("Поделиться всеми", "Share All"), image: UIImage(systemName: "square.and.arrow.up.on.square"), handler: { [weak self] _ in
            guard let self else {
                return
            }
            self.share?(self.makePages().map { RealGramRecapPage.image(of: $0) })
        }))
        actions.append(UIAction(title: self.t("Пересчитать", "Count Again"), image: UIImage(systemName: "arrow.clockwise"), handler: { [weak self] _ in
            self?.recount?()
        }))
        var title = ""
        if let recap = self.recap {
            title = self.t("Посчитано на телефоне по всем личным чатам за \(recap.year) год", "Counted on the phone from all private chats of \(recap.year)")
            if recap.unreadChats > 0 {
                title += self.t(". Не дочитано чатов: \(recap.unreadChats)", ". Chats not read to the end: \(recap.unreadChats)")
            }
        }
        self.menuButton.menu = UIMenu(title: title, children: actions)
    }

    private func open(index: Int) {
        guard index >= 0 && index < self.pages.count else {
            return
        }
        self.index = index
        self.elapsed = 0.0
        let page = self.pages[index]
        for view in self.pageHost.subviews where view !== page {
            UIView.animate(withDuration: 0.18, animations: {
                view.alpha = 0.0
            }, completion: { [weak self, weak view] _ in
                if let self, let view, self.index >= self.pages.count || self.pages[self.index] !== view {
                    view.removeFromSuperview()
                }
            })
        }

        let background = RealGramRecapBackground(palette: page.palette)
        background.frame = self.bounds
        background.alpha = 0.0
        self.insertSubview(background, aboveSubview: self.background)
        background.startDrifting()
        let previous = self.background
        self.background = background
        UIView.animate(withDuration: 0.45, animations: {
            background.alpha = 1.0
        }, completion: { _ in
            previous.removeFromSuperview()
        })

        page.alpha = 1.0
        self.pageHost.addSubview(page)
        self.relayout()
        page.appear()
        self.setConfetti(page.isFestive)
        self.segments.update(index: index, progress: 0.0)
        self.startTime()
        UIAccessibility.post(notification: .screenChanged, argument: page)
    }

    private func setConfetti(_ isOn: Bool) {
        self.confetti?.removeFromSuperlayer()
        self.confetti = nil
        if !isOn || UIAccessibility.isReduceMotionEnabled {
            return
        }
        let piece = UIGraphicsImageRenderer(size: CGSize(width: 12.0, height: 7.0)).image { _ in
            UIColor.white.setFill()
            UIBezierPath(roundedRect: CGRect(x: 0.0, y: 0.0, width: 12.0, height: 7.0), cornerRadius: 2.0).fill()
        }
        let colors: [UInt32] = [0xff5fa8, 0xffd166, 0x4de1ff, 0x9b7bff, 0x6ef3a5]
        let emitter = CAEmitterLayer()
        emitter.emitterShape = .line
        emitter.emitterPosition = CGPoint(x: self.bounds.midX, y: -20.0)
        emitter.emitterSize = CGSize(width: self.bounds.width, height: 1.0)
        emitter.beginTime = CACurrentMediaTime()
        emitter.emitterCells = colors.map { color -> CAEmitterCell in
            let cell = CAEmitterCell()
            cell.contents = piece.cgImage
            cell.contentsScale = piece.scale
            cell.color = UIColor(rgb: color).cgColor
            cell.birthRate = 2.6
            cell.lifetime = 9.0
            cell.velocity = 110.0
            cell.velocityRange = 50.0
            cell.emissionLongitude = CGFloat.pi
            cell.emissionRange = CGFloat.pi / 5.0
            cell.yAcceleration = 26.0
            cell.spin = 1.5
            cell.spinRange = 4.0
            cell.scale = 0.8
            cell.scaleRange = 0.4
            return cell
        }
        self.layer.insertSublayer(emitter, below: self.pageHost.layer)
        self.confetti = emitter
    }

    // MARK: - Time

    /// Pages turn by themselves unless a screen reader is reading them.
    private func startTime() {
        self.stopTime()
        if UIAccessibility.isVoiceOverRunning || self.window == nil {
            self.segments.update(index: self.index, progress: 1.0)
            return
        }
        self.lastTick = CACurrentMediaTime()
        let link = CADisplayLink(target: self, selector: #selector(self.tick))
        self.displayLink = link
        link.add(to: .main, forMode: .common)
    }

    func stopTime() {
        self.displayLink?.invalidate()
        self.displayLink = nil
    }

    /// The display link keeps the view alive: it goes when the view leaves the screen, and starts when it comes.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if self.window == nil {
            self.stopTime()
        } else if !self.pages.isEmpty && !self.pageHost.isHidden {
            self.startTime()
        }
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        let delta = min(0.1, now - self.lastTick)
        self.lastTick = now
        if self.isHeld {
            return
        }
        self.elapsed += delta
        let progress = min(1.0, self.elapsed / RealGramRecapView.pageDuration)
        self.segments.update(index: self.index, progress: CGFloat(progress))
        if progress >= 1.0 {
            if self.index + 1 < self.pages.count {
                self.open(index: self.index + 1)
            } else {
                self.stopTime()
            }
        }
    }

    // MARK: - Layout

    private func relayout() {
        if let (size, insets) = self.layoutParams {
            self.update(size: size, insets: insets)
        }
    }

    func update(size: CGSize, insets: UIEdgeInsets) {
        self.layoutParams = (size, insets)
        self.background.frame = CGRect(origin: CGPoint(), size: size)
        self.progressView.frame = CGRect(origin: CGPoint(), size: size)
        let left = 14.0 + insets.left
        let right = 14.0 + insets.right
        let width = size.width - left - right
        let top = max(insets.top, 12.0) + 6.0
        self.segments.frame = CGRect(x: left, y: top, width: width, height: 3.0)
        let buttonsY = top + 13.0
        self.closeButton.frame = CGRect(x: size.width - right - 36.0, y: buttonsY, width: 36.0, height: 36.0)
        self.menuButton.frame = CGRect(x: self.closeButton.frame.minX - 46.0, y: buttonsY, width: 36.0, height: 36.0)
        self.titleLabel.frame = CGRect(x: left + 4.0, y: buttonsY, width: max(1.0, self.menuButton.frame.minX - left - 12.0), height: 36.0)

        let shareWidth = min(width - 12.0, 420.0)
        self.shareButton.frame = CGRect(x: floor((size.width - shareWidth) / 2.0), y: size.height - max(14.0, insets.bottom) - 50.0, width: shareWidth, height: 50.0)

        let areaTop = buttonsY + 42.0
        let area = CGRect(x: 0.0, y: areaTop, width: size.width, height: max(1.0, self.shareButton.frame.minY - 12.0 - areaTop))
        self.pageHost.frame = area
        let scale = min((size.width - insets.left - insets.right) / RealGramRecapPage.canvas.width, area.height / RealGramRecapPage.canvas.height)
        for page in self.pageHost.subviews {
            page.transform = CGAffineTransform(scaleX: scale, y: scale)
            page.center = CGPoint(x: insets.left + (size.width - insets.left - insets.right) / 2.0, y: area.height / 2.0)
        }
        self.confetti?.emitterPosition = CGPoint(x: size.width / 2.0, y: -20.0)
        self.confetti?.emitterSize = CGSize(width: size.width, height: 1.0)
    }

    // MARK: - Touches

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        return !(touch.view is UIControl)
    }

    @objc private func tapped(_ recognizer: UITapGestureRecognizer) {
        if self.pageHost.isHidden {
            return
        }
        if recognizer.location(in: self).x < self.bounds.width * 0.3 {
            self.open(index: max(0, self.index - 1))
        } else if self.index + 1 < self.pages.count {
            self.open(index: self.index + 1)
        }
    }

    @objc private func held(_ recognizer: UILongPressGestureRecognizer) {
        switch recognizer.state {
        case .began:
            self.isHeld = true
        case .ended, .cancelled, .failed:
            self.isHeld = false
        default:
            break
        }
    }

    @objc private func closePressed() {
        self.close?()
    }

    @objc private func sharePressed() {
        // A page of its own: the one on screen may still be coming in.
        let pages = self.makePages()
        if self.index < pages.count {
            self.stopTime()
            self.segments.update(index: self.index, progress: 1.0)
            self.share?([RealGramRecapPage.image(of: pages[self.index])])
        }
    }
}

private final class RealGramRecapController: ViewController {
    private let context: AccountContext
    private let counter: RealGramRecapCounter
    private let disposable = MetaDisposable()
    private let avatarsDisposable = MetaDisposable()
    private var contentView: RealGramRecapView?

    init(context: AccountContext) {
        self.context = context
        self.counter = RealGramRecapCounter.shared(context: context)
        super.init(navigationBarPresentationData: nil)
        self.navigationPresentation = .flatModal
        self.statusBar.statusBarStyle = .White
        self.supportedOrientations = ViewControllerSupportedOrientations(regularSize: .all, compactSize: .portrait)
    }

    required init(coder aDecoder: NSCoder) {
        preconditionFailure()
    }

    deinit {
        self.disposable.dispose()
        self.avatarsDisposable.dispose()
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
            self?.counter.start(again: true)
        }
        contentView.share = { [weak self, weak contentView] images in
            guard let self, let contentView else {
                return
            }
            let activity = UIActivityViewController(activityItems: images, applicationActivities: nil)
            if let popover = activity.popoverPresentationController {
                popover.sourceView = contentView
                popover.sourceRect = CGRect(x: contentView.bounds.midX, y: contentView.bounds.maxY - 80.0, width: 1.0, height: 1.0)
            }
            self.context.sharedContext.applicationBindings.presentNativeController(activity)
        }
        self.disposable.set((self.counter.stateSignal
        |> deliverOnMainQueue).startStrict(next: { [weak self] state in
            guard let self else {
                return
            }
            if case let .done(recap) = state, recap.total > 0 {
                self.showPages(recap)
            } else {
                self.contentView?.show(state)
            }
        }))
        self.counter.start()
        self.displayNodeDidLoad()
    }

    /// The pages come with the pictures of the people on them, or without the ones that take too long.
    private func showPages(_ recap: RealGramRecap) {
        let context = self.context
        var peerIds = recap.chats.prefix(5).map { $0.peerId }
        peerIds.append(contentsOf: [recap.longest?.peerId, recap.streak?.peerId].compactMap { $0 })
        self.avatarsDisposable.set((realGramPeerMap(context: context, peerIds: Array(Set(peerIds)))
        |> take(1)
        |> mapToSignal { peers -> Signal<[(Int64, UIImage?)], NoError> in
            let none: UIImage? = nil
            return combineLatest(peers.map { peerId, peer -> Signal<(Int64, UIImage?), NoError> in
                return (peerAvatarCompleteImage(account: context.account, peer: peer, size: CGSize(width: 100.0, height: 100.0), font: avatarPlaceholderFont(size: 40.0))
                |> filter { $0 != nil }
                |> take(1)
                |> timeout(2.0, queue: Queue.mainQueue(), alternate: .single(none)))
                |> map { image -> (Int64, UIImage?) in
                    return (peerId, image)
                }
            })
        }
        |> deliverOnMainQueue).startStrict(next: { [weak self] items in
            var avatars: [Int64: UIImage] = [:]
            for (peerId, image) in items {
                if let image {
                    avatars[peerId] = image
                }
            }
            self?.contentView?.show(recap, avatars: avatars)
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

/// RealGram ▸ Year in Review: the user's private chats of the year as pages to watch and share.
public func realGramRecapController(context: AccountContext) -> ViewController {
    return RealGramRecapController(context: context)
}
