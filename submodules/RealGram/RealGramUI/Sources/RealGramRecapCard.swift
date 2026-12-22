import Foundation
import UIKit
import Display
import TelegramPresentationData
import RealGramCore

/// The colours of one page of the recap.
struct RealGramRecapPalette {
    let top: UInt32
    let bottom: UInt32
    let glow: UInt32
    let secondGlow: UInt32
    let accent: UInt32

    static let all: [RealGramRecapPalette] = [
        RealGramRecapPalette(top: 0x2a0f6b, bottom: 0x0a0524, glow: 0xa24bff, secondGlow: 0xff4fa3, accent: 0xffc2f0),
        RealGramRecapPalette(top: 0x0b2f7a, bottom: 0x050b2b, glow: 0x2f8bff, secondGlow: 0x22e0d0, accent: 0x9be7ff),
        RealGramRecapPalette(top: 0x6b1530, bottom: 0x1f0614, glow: 0xff5a5f, secondGlow: 0xffa63d, accent: 0xffd29b),
        RealGramRecapPalette(top: 0x5a1270, bottom: 0x18052b, glow: 0xff3fb4, secondGlow: 0x7a5cff, accent: 0xffb3e6),
        RealGramRecapPalette(top: 0x064d47, bottom: 0x021a22, glow: 0x17d6a1, secondGlow: 0x2c9dff, accent: 0xa5ffd9),
        RealGramRecapPalette(top: 0x1a1f5e, bottom: 0x070824, glow: 0x6a6bff, secondGlow: 0xff8a3d, accent: 0xffd98a),
        RealGramRecapPalette(top: 0x0a3f66, bottom: 0x04122b, glow: 0x18b7ff, secondGlow: 0x9a5cff, accent: 0xa8e4ff),
        RealGramRecapPalette(top: 0x6e2a08, bottom: 0x220a05, glow: 0xff8a1f, secondGlow: 0xff3f7f, accent: 0xffe08a),
        RealGramRecapPalette(top: 0x37106e, bottom: 0x0e0428, glow: 0x8a4bff, secondGlow: 0x23c7ff, accent: 0xd9c2ff)
    ]
}

private func realGramRecapFont(_ size: CGFloat, _ weight: UIFont.Weight) -> UIFont {
    let font = UIFont.systemFont(ofSize: size, weight: weight)
    guard let descriptor = font.fontDescriptor.withDesign(.rounded) else {
        return font
    }
    return UIFont(descriptor: descriptor, size: size)
}

private func realGramRecapNumber(_ value: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.groupingSeparator = "\u{00a0}"
    return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
}

/// A deep gradient with three soft lights drifting over it.
final class RealGramRecapBackground: UIView {
    private let gradient = CAGradientLayer()
    private let glows = [CAGradientLayer(), CAGradientLayer(), CAGradientLayer()]

    init(palette: RealGramRecapPalette) {
        super.init(frame: CGRect())
        self.clipsToBounds = true
        self.isUserInteractionEnabled = false
        self.gradient.colors = [UIColor(rgb: palette.top).cgColor, UIColor(rgb: palette.bottom).cgColor]
        self.gradient.startPoint = CGPoint(x: 0.3, y: 0.0)
        self.gradient.endPoint = CGPoint(x: 0.7, y: 1.0)
        self.layer.addSublayer(self.gradient)
        for (index, glow) in self.glows.enumerated() {
            let color = UIColor(rgb: index == 1 ? palette.secondGlow : palette.glow)
            glow.type = .radial
            glow.colors = [color.withAlphaComponent(index == 2 ? 0.35 : 0.6).cgColor, color.withAlphaComponent(0.18).cgColor, color.withAlphaComponent(0.0).cgColor]
            glow.locations = [0.0, 0.5, 1.0]
            glow.startPoint = CGPoint(x: 0.5, y: 0.5)
            glow.endPoint = CGPoint(x: 1.0, y: 1.0)
            self.layer.addSublayer(glow)
        }
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let size = self.bounds.size
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.gradient.frame = self.bounds
        let side = size.width * 1.5
        let centers = [CGPoint(x: size.width * 0.95, y: size.height * 0.08), CGPoint(x: size.width * 0.02, y: size.height * 0.62), CGPoint(x: size.width * 0.9, y: size.height * 0.98)]
        for (index, glow) in self.glows.enumerated() {
            glow.bounds = CGRect(x: 0.0, y: 0.0, width: side, height: side)
            glow.position = centers[index]
        }
        CATransaction.commit()
    }

    func startDrifting() {
        if UIAccessibility.isReduceMotionEnabled {
            return
        }
        let shifts = [CGPoint(x: -90.0, y: 70.0), CGPoint(x: 110.0, y: -80.0), CGPoint(x: -80.0, y: -90.0)]
        for (index, glow) in self.glows.enumerated() {
            let drift = CABasicAnimation(keyPath: "transform.translation")
            drift.fromValue = NSValue(cgSize: CGSize())
            drift.toValue = NSValue(cgSize: CGSize(width: shifts[index].x, height: shifts[index].y))
            drift.duration = 6.0 + Double(index) * 1.5
            drift.autoreverses = true
            drift.repeatCount = .infinity
            drift.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            glow.add(drift, forKey: "drift")
        }
    }
}

/// One page of the recap, laid out on a canvas of a fixed size: the screen scales it, and a shared picture is the same
/// canvas on its background. Everything is in its final place from the start; `appear` plays the entrance.
final class RealGramRecapPage: UIView {
    static let canvas = CGSize(width: 390.0, height: 693.0)
    private static let side: CGFloat = 28.0
    private static let innerWidth: CGFloat = 390.0 - 28.0 * 2.0

    enum Entrance {
        case rise
        case pop
        /// A bar growing from its bottom or its left edge.
        case growUp
        case growRight
    }

    let palette: RealGramRecapPalette
    /// Whether confetti belongs on it.
    let isFestive: Bool
    private var entrances: [(view: UIView, entrance: Entrance, delay: Double)] = []
    private var strokes: [(layer: CAShapeLayer, delay: Double)] = []
    private var counters: [(label: UILabel, value: Int, suffix: String)] = []
    private var displayLink: CADisplayLink?
    private var startedAt: CFTimeInterval = 0.0

    init(palette: RealGramRecapPalette, isFestive: Bool = false) {
        self.palette = palette
        self.isFestive = isFestive
        super.init(frame: CGRect(origin: CGPoint(), size: RealGramRecapPage.canvas))
        self.isUserInteractionEnabled = false
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    private var accent: UIColor {
        return UIColor(rgb: self.palette.accent)
    }

    // MARK: - Building

    @discardableResult
    fileprivate func text(_ string: String, y: CGFloat, size: CGFloat, weight: UIFont.Weight = .bold, color: UIColor = .white, alignment: NSTextAlignment = .left, x: CGFloat = RealGramRecapPage.side, width: CGFloat = RealGramRecapPage.innerWidth, lines: Int = 0, delay: Double = 0.0, entrance: Entrance = .rise, in parent: UIView? = nil) -> UILabel {
        let label = UILabel()
        label.text = string
        label.font = realGramRecapFont(size, weight)
        label.textColor = color
        label.textAlignment = alignment
        label.numberOfLines = lines
        label.lineBreakMode = lines == 0 ? .byWordWrapping : .byTruncatingTail
        if lines == 1 {
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.4
        }
        let height = ceil(label.sizeThatFits(CGSize(width: width, height: 1000.0)).height)
        label.frame = CGRect(x: x, y: y, width: width, height: height)
        if let parent {
            parent.addSubview(label)
        } else {
            self.addSubview(label)
            self.entrances.append((label, entrance, delay))
        }
        return label
    }

    /// The page's small heading.
    @discardableResult
    fileprivate func heading(_ string: String) -> UILabel {
        return self.text(string, y: 26.0, size: 22.0, weight: .semibold, color: self.accent)
    }

    /// A number that counts up from zero.
    @discardableResult
    fileprivate func number(_ value: Int, suffix: String = "", y: CGFloat, size: CGFloat, alignment: NSTextAlignment = .left, x: CGFloat = RealGramRecapPage.side, width: CGFloat = RealGramRecapPage.innerWidth, color: UIColor = .white, delay: Double = 0.1, in parent: UIView? = nil) -> UILabel {
        let label = self.text(realGramRecapNumber(value) + suffix, y: y, size: size, weight: .heavy, color: color, alignment: alignment, x: x, width: width, lines: 1, delay: delay, in: parent)
        self.counters.append((label, value, suffix))
        return label
    }

    /// A pane of frosted glass.
    @discardableResult
    fileprivate func card(_ frame: CGRect, delay: Double, radius: CGFloat = 26.0) -> UIView {
        let view = UIView(frame: frame)
        view.backgroundColor = UIColor(white: 1.0, alpha: 0.11)
        view.layer.cornerRadius = radius
        view.layer.cornerCurve = .continuous
        view.layer.borderWidth = 0.7
        view.layer.borderColor = UIColor(white: 1.0, alpha: 0.18).cgColor
        self.addSubview(view)
        self.entrances.append((view, .rise, delay))
        return view
    }

    fileprivate func symbol(_ name: String, size: CGFloat, center: CGPoint, color: UIColor? = nil, in parent: UIView) {
        let configuration = UIImage.SymbolConfiguration(pointSize: size, weight: .semibold)
        guard let image = UIImage(systemName: name, withConfiguration: configuration)?.withTintColor(color ?? self.accent, renderingMode: .alwaysOriginal) else {
            return
        }
        let view = UIImageView(image: image)
        view.frame = CGRect(x: center.x - image.size.width / 2.0, y: center.y - image.size.height / 2.0, width: image.size.width, height: image.size.height)
        parent.addSubview(view)
    }

    /// A card with an icon, a number and what it counts.
    fileprivate func statCard(_ frame: CGRect, symbol: String, value: String, caption: String, delay: Double) {
        let card = self.card(frame, delay: delay)
        self.symbol(symbol, size: 18.0, center: CGPoint(x: 29.0, y: 29.0), in: card)
        let width = frame.width - 32.0
        self.text(value, y: 48.0, size: 27.0, weight: .heavy, x: 16.0, width: width, lines: 1, in: card)
        self.text(caption, y: 82.0, size: 13.0, weight: .medium, color: UIColor(white: 1.0, alpha: 0.7), x: 16.0, width: width, lines: 2, in: card)
    }

    @discardableResult
    fileprivate func bar(_ frame: CGRect, color: UIColor, delay: Double, entrance: Entrance?, radius: CGFloat? = nil) -> UIView {
        let view = UIView(frame: frame)
        view.backgroundColor = color
        view.layer.cornerRadius = radius ?? min(frame.width, frame.height) / 2.0
        view.layer.cornerCurve = .continuous
        self.addSubview(view)
        if let entrance {
            self.entrances.append((view, entrance, delay))
        }
        return view
    }

    fileprivate func stroke(_ path: UIBezierPath, color: UIColor, width: CGFloat, delay: Double?) {
        let layer = CAShapeLayer()
        layer.path = path.cgPath
        layer.strokeColor = color.cgColor
        layer.fillColor = nil
        layer.lineWidth = width
        layer.lineCap = .round
        self.layer.addSublayer(layer)
        if let delay {
            self.strokes.append((layer, delay))
        }
    }

    /// A round picture of a person, or their place when names are hidden.
    fileprivate func avatar(_ image: UIImage?, placeholder: String, frame: CGRect, delay: Double) {
        let view = UIImageView(frame: frame)
        view.layer.cornerRadius = frame.width / 2.0
        view.clipsToBounds = true
        view.backgroundColor = UIColor(rgb: self.palette.glow)
        view.layer.borderWidth = 2.5
        view.layer.borderColor = UIColor(white: 1.0, alpha: 0.9).cgColor
        if let image {
            view.image = image
        } else {
            let label = self.text(placeholder, y: 0.0, size: frame.width * 0.42, weight: .heavy, alignment: .center, x: 0.0, width: frame.width, lines: 1, in: view)
            label.frame = view.bounds
        }
        self.addSubview(view)
        self.entrances.append((view, .pop, delay))
    }

    // MARK: - The entrance

    func appear() {
        self.stopCounting()
        let isCalm = UIAccessibility.isReduceMotionEnabled
        for (view, entrance, delay) in self.entrances {
            let bounds = view.bounds
            let center = view.center
            let alpha = view.alpha
            view.alpha = 0.0
            if !isCalm {
                switch entrance {
                case .rise:
                    view.transform = CGAffineTransform(translationX: 0.0, y: 34.0)
                case .pop:
                    view.transform = CGAffineTransform(scaleX: 0.3, y: 0.3)
                case .growUp:
                    view.transform = CGAffineTransform(translationX: 0.0, y: bounds.height / 2.0).scaledBy(x: 1.0, y: 0.02)
                case .growRight:
                    view.transform = CGAffineTransform(translationX: -bounds.width / 2.0, y: 0.0).scaledBy(x: 0.02, y: 1.0)
                }
            }
            let isBar = entrance == .growUp || entrance == .growRight
            UIView.animate(withDuration: isBar ? 0.9 : 0.75, delay: delay, usingSpringWithDamping: entrance == .pop ? 0.6 : 0.8, initialSpringVelocity: 0.0, options: [.allowUserInteraction], animations: {
                view.alpha = alpha
                view.transform = .identity
                view.center = center
            }, completion: nil)
        }
        for (layer, delay) in self.strokes {
            let animation = CABasicAnimation(keyPath: "strokeEnd")
            animation.fromValue = 0.0
            animation.toValue = 1.0
            animation.duration = isCalm ? 0.01 : 0.9
            animation.beginTime = CACurrentMediaTime() + delay
            animation.fillMode = .backwards
            animation.timingFunction = CAMediaTimingFunction(name: .easeOut)
            layer.add(animation, forKey: "stroke")
        }
        if !self.counters.isEmpty && !isCalm {
            self.startedAt = CACurrentMediaTime()
            let link = CADisplayLink(target: self, selector: #selector(self.tick))
            self.displayLink = link
            link.add(to: .main, forMode: .common)
            self.tick()
        }
    }

    /// The display link keeps the page alive: it goes when the page leaves the screen.
    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil {
            self.stopCounting()
        }
    }

    private func stopCounting() {
        self.displayLink?.invalidate()
        self.displayLink = nil
        for (label, value, suffix) in self.counters {
            label.text = realGramRecapNumber(value) + suffix
        }
    }

    @objc private func tick() {
        let progress = min(1.0, (CACurrentMediaTime() - self.startedAt) / 1.4)
        if progress >= 1.0 {
            self.stopCounting()
            return
        }
        let eased = 1.0 - pow(1.0 - progress, 4.0)
        for (label, value, suffix) in self.counters {
            label.text = realGramRecapNumber(Int(Double(value) * eased)) + suffix
        }
    }

    // MARK: - Sharing

    /// The page as a picture, 1080×1920.
    static func image(of page: RealGramRecapPage) -> UIImage {
        let size = CGSize(width: 1080.0, height: 1920.0)
        let scale = size.width / RealGramRecapPage.canvas.width
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        let background = RealGramRecapBackground(palette: page.palette)
        background.frame = CGRect(origin: CGPoint(), size: CGSize(width: size.width / scale, height: size.height / scale))
        background.layoutIfNeeded()
        // Text is drawn at the picture's own resolution rather than stretched.
        func sharpen(_ view: UIView) {
            view.contentScaleFactor = scale
            view.layer.contentsScale = scale
            for subview in view.subviews {
                sharpen(subview)
            }
        }
        sharpen(page)
        page.layoutIfNeeded()
        return UIGraphicsImageRenderer(size: size, format: format).image { rendererContext in
            let context = rendererContext.cgContext
            context.scaleBy(x: scale, y: scale)
            background.layer.render(in: context)
            page.layer.render(in: context)
        }
    }
}

/// The recap's pages.
enum RealGramRecapPages {
    static func make(recap: RealGramRecap, avatars: [Int64: UIImage], hidesNames: Bool, presentationData: PresentationData) -> [RealGramRecapPage] {
        let isRussian = RealGramStrings.isRussian(presentationData)
        func t(_ russian: String, _ english: String) -> String {
            return isRussian ? russian : english
        }
        /// "1 чат", "2 чата", "5 чатов".
        func plural(_ value: Int, _ one: String, _ few: String, _ many: String, _ english: String) -> String {
            if !isRussian {
                return english
            }
            let tens = value % 100
            let ones = value % 10
            if tens >= 11 && tens <= 14 {
                return many
            }
            return ones == 1 ? one : (ones >= 2 && ones <= 4 ? few : many)
        }
        func place(_ peerId: Int64) -> Int {
            return (recap.chats.firstIndex(where: { $0.peerId == peerId }) ?? 0) + 1
        }
        func name(_ peerId: Int64, _ title: String) -> String {
            return hidesNames ? t("Собеседник \(place(peerId))", "Person \(place(peerId))") : title
        }
        func avatar(_ peerId: Int64) -> UIImage? {
            return hidesNames ? nil : avatars[peerId]
        }
        func placeholder(_ peerId: Int64, _ title: String) -> String {
            return hidesNames ? "\(place(peerId))" : String(title.prefix(1)).uppercased()
        }
        func duration(_ seconds: Int) -> String {
            let minutes = max(1, seconds / 60)
            return minutes >= 60 ? t("\(minutes / 60) ч \(minutes % 60) мин", "\(minutes / 60) h \(minutes % 60) min") : t("\(minutes) мин", "\(minutes) min")
        }
        func date(_ timestamp: Int32, _ template: String = "dMMMM") -> String {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: isRussian ? "ru_RU" : "en_US")
            formatter.setLocalizedDateFormatFromTemplate(template)
            return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(timestamp)))
        }
        let number = realGramRecapNumber
        let white = UIColor.white
        let dim = UIColor(white: 1.0, alpha: 0.72)
        let side: CGFloat = 28.0
        let inner: CGFloat = 334.0
        let half: CGFloat = 161.0

        var pages: [RealGramRecapPage] = []
        func add(isFestive: Bool = false, _ build: (RealGramRecapPage) -> Void) {
            let palettes = RealGramRecapPalette.all
            let page = RealGramRecapPage(palette: palettes[pages.count % palettes.count], isFestive: isFestive)
            build(page)
            pages.append(page)
        }

        let persona: (title: String, symbol: String)
        switch recap.busiestHour ?? 18 {
        case 22, 23, 0, 1, 2, 3:
            persona = (t("Ночная сова", "Night Owl"), "moon.stars.fill")
        case 4 ... 8:
            persona = (t("Ранняя пташка", "Early Bird"), "sunrise.fill")
        case 9 ... 15:
            persona = (t("Дневной человек", "Day Person"), "sun.max.fill")
        default:
            persona = (t("Вечерний человек", "Evening Person"), "sunset.fill")
        }

        // The cover: the year echoing down the page.
        add(isFestive: true) { page in
            let accent = UIColor(rgb: page.palette.accent)
            for index in 0 ..< 5 {
                let label = page.text("\(recap.year)", y: 70.0 + CGFloat(index) * 78.0, size: 138.0, weight: .black, alignment: .center, x: 0.0, width: 390.0, lines: 1, delay: Double(index) * 0.09)
                if index < 4 {
                    label.attributedText = NSAttributedString(string: "\(recap.year)", attributes: [
                        .font: realGramRecapFont(138.0, .black),
                        .foregroundColor: UIColor.clear,
                        .strokeColor: accent.withAlphaComponent(0.2 + CGFloat(index) * 0.16),
                        .strokeWidth: 1.2
                    ])
                }
            }
            page.text(t("Мой год в\u{00a0}Telegram", "My Year in\u{00a0}Telegram"), y: 566.0, size: 32.0, weight: .heavy, alignment: .center, delay: 0.55)
            page.text("RealGram", y: 612.0, size: 17.0, weight: .semibold, color: dim, alignment: .center, delay: 0.65)
        }

        // How much in all.
        add { page in
            page.heading(t("За этот год у меня", "This year I had"))
            page.number(recap.total, y: 84.0, size: 84.0)
            page.text(plural(recap.total, "сообщение в личных чатах", "сообщения в личных чатах", "сообщений в личных чатах", "messages in private chats"), y: 182.0, size: 25.0, delay: 0.2)

            let share = CGFloat(recap.sent) / CGFloat(max(1, recap.total))
            let percent = Int((share * 100.0).rounded())
            let sentWidth = max(26.0, min(inner - 30.0, (inner - 4.0) * share))
            page.bar(CGRect(x: side, y: 258.0, width: sentWidth, height: 22.0), color: UIColor(rgb: page.palette.accent), delay: 0.35, entrance: .growRight)
            page.bar(CGRect(x: side + sentWidth + 4.0, y: 258.0, width: inner - sentWidth - 4.0, height: 22.0), color: UIColor(white: 1.0, alpha: 0.28), delay: 0.45, entrance: .growRight)
            page.text(t("Отправлено", "Sent") + " \(percent)%", y: 290.0, size: 17.0, weight: .semibold, color: UIColor(rgb: page.palette.accent), delay: 0.45)
            page.text("\(100 - percent)% " + t("получено", "received"), y: 290.0, size: 17.0, weight: .semibold, color: dim, alignment: .right, delay: 0.45)

            let perDay = recap.activeDays == 0 ? 0 : recap.total / recap.activeDays
            let pagesOfText = max(1, recap.characters / 1800)
            page.statCard(CGRect(x: side, y: 350.0, width: half, height: 128.0), symbol: "person.2.fill", value: number(recap.chats.count), caption: plural(recap.chats.count, "человек в чатах", "человека в чатах", "человек в чатах", "people I talked to"), delay: 0.55)
            page.statCard(CGRect(x: side + half + 12.0, y: 350.0, width: half, height: 128.0), symbol: "bubble.left.fill", value: number(perDay), caption: t("в среднем за день общения", "on an average day of talk"), delay: 0.62)
            page.statCard(CGRect(x: side, y: 490.0, width: half, height: 128.0), symbol: "calendar", value: number(recap.activeDays), caption: plural(recap.activeDays, "день с сообщениями", "дня с сообщениями", "дней с сообщениями", "days with messages"), delay: 0.69)
            page.statCard(CGRect(x: side + half + 12.0, y: 490.0, width: half, height: 128.0), symbol: "book.fill", value: number(pagesOfText), caption: plural(pagesOfText, "книжная страница моего текста", "книжные страницы моего текста", "книжных страниц моего текста", "book pages written by me"), delay: 0.76)
        }

        // The year month by month.
        if let busiestMonth = recap.busiestMonth, recap.months.count == 12 {
            add { page in
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: isRussian ? "ru_RU" : "en_US")
                let names = formatter.standaloneMonthSymbols ?? []
                let month = busiestMonth < names.count ? names[busiestMonth] : ""
                page.heading(t("Самый живой месяц", "The liveliest month"))
                page.text(month.prefix(1).uppercased() + month.dropFirst(), y: 66.0, size: 62.0, weight: .heavy, lines: 1, delay: 0.1)
                let most = recap.months[busiestMonth]
                page.text(number(most) + " " + plural(most, "сообщение", "сообщения", "сообщений", "messages"), y: 144.0, size: 22.0, weight: .semibold, color: dim, delay: 0.18)

                page.card(CGRect(x: side - 8.0, y: 200.0, width: inner + 16.0, height: 286.0), delay: 0.2)
                let step = inner / 12.0
                let bottom: CGFloat = 446.0
                for (index, count) in recap.months.enumerated() {
                    let height = max(12.0, 216.0 * CGFloat(count) / CGFloat(max(1, most)))
                    let x = side + CGFloat(index) * step + 3.5
                    let isBusiest = index == busiestMonth
                    page.bar(CGRect(x: x, y: bottom - height, width: step - 7.0, height: height), color: isBusiest ? UIColor(rgb: page.palette.accent) : UIColor(white: 1.0, alpha: 0.34), delay: 0.3 + Double(index) * 0.045, entrance: .growUp, radius: 8.0)
                    let letter = index < names.count ? String(names[index].prefix(1)).uppercased() : ""
                    page.text(letter, y: 454.0, size: 13.0, weight: .bold, color: isBusiest ? white : dim, alignment: .center, x: x - 4.0, width: step + 1.0, lines: 1, delay: 0.3 + Double(index) * 0.045)
                }
                if let day = recap.busiestDay {
                    let card = page.card(CGRect(x: side - 8.0, y: 502.0, width: inner + 16.0, height: 112.0), delay: 0.8)
                    page.symbol("flame.fill", size: 30.0, center: CGPoint(x: 42.0, y: 56.0), in: card)
                    page.text(t("Самый жаркий день", "The hottest day"), y: 18.0, size: 14.0, weight: .medium, color: dim, x: 80.0, width: 254.0, lines: 1, in: card)
                    page.text(date(day.timestamp, "dMMMM"), y: 37.0, size: 25.0, weight: .heavy, x: 80.0, width: 254.0, lines: 1, in: card)
                    page.text(number(day.count) + " " + plural(day.count, "сообщение", "сообщения", "сообщений", "messages"), y: 71.0, size: 15.0, weight: .semibold, color: UIColor(rgb: page.palette.accent), x: 80.0, width: 254.0, lines: 1, in: card)
                }
            }
        }

        // A podium of the people.
        if !recap.chats.isEmpty {
            add { page in
                let accent = UIColor(rgb: page.palette.accent)
                page.heading(t("Мои люди года", "My people of the year"))
                let top = Array(recap.chats.prefix(5))
                let columns: [(place: Int, x: CGFloat, height: CGFloat, avatar: CGFloat)] = [(1, 0.0, 128.0, 76.0), (0, 1.0, 186.0, 98.0), (2, 2.0, 92.0, 70.0)]
                let columnWidth: CGFloat = 104.0
                let bottom: CGFloat = 446.0
                for column in columns where column.place < top.count {
                    let chat = top[column.place]
                    let x = side + column.x * (columnWidth + 11.0)
                    let delay = 0.55 - Double(column.place) * 0.18
                    let topEdge = bottom - column.height
                    page.bar(CGRect(x: x, y: topEdge, width: columnWidth, height: column.height), color: column.place == 0 ? accent.withAlphaComponent(0.9) : UIColor(white: 1.0, alpha: column.place == 1 ? 0.3 : 0.2), delay: delay, entrance: .growUp, radius: 20.0)
                    page.text("\(column.place + 1)", y: bottom - 62.0, size: 46.0, weight: .black, color: column.place == 0 ? UIColor(rgb: page.palette.bottom) : white, alignment: .center, x: x, width: columnWidth, lines: 1, delay: delay + 0.15)
                    page.text(name(chat.peerId, chat.title), y: topEdge - 47.0, size: 16.0, alignment: .center, x: x - 4.0, width: columnWidth + 8.0, lines: 1, delay: delay + 0.2)
                    page.text(number(chat.count), y: topEdge - 26.0, size: 14.0, weight: .semibold, color: accent, alignment: .center, x: x, width: columnWidth, lines: 1, delay: delay + 0.25)
                    page.avatar(avatar(chat.peerId), placeholder: placeholder(chat.peerId, chat.title), frame: CGRect(x: x + (columnWidth - column.avatar) / 2.0, y: topEdge - 56.0 - column.avatar, width: column.avatar, height: column.avatar), delay: delay + 0.2)
                }
                for index in 3 ..< max(3, top.count) {
                    let chat = top[index]
                    let y = 466.0 + CGFloat(index - 3) * 76.0
                    let delay = 0.8 + Double(index - 3) * 0.1
                    let card = page.card(CGRect(x: side, y: y, width: inner, height: 66.0), delay: delay, radius: 22.0)
                    page.text("\(index + 1)", y: 19.0, size: 22.0, weight: .heavy, color: accent, alignment: .center, x: 8.0, width: 34.0, lines: 1, in: card)
                    page.text(name(chat.peerId, chat.title), y: 22.0, size: 18.0, x: 102.0, width: 142.0, lines: 1, in: card)
                    page.text(number(chat.count), y: 23.0, size: 16.0, weight: .semibold, color: dim, alignment: .right, x: 248.0, width: 70.0, lines: 1, in: card)
                    page.avatar(avatar(chat.peerId), placeholder: placeholder(chat.peerId, chat.title), frame: CGRect(x: side + 48.0, y: y + 11.0, width: 44.0, height: 44.0), delay: delay + 0.1)
                }
            }
        }

        // Who writes first.
        let started = recap.startedByUser + recap.startedByOthers
        if started >= 5 {
            add { page in
                let accent = UIColor(rgb: page.palette.accent)
                let share = CGFloat(recap.startedByUser) / CGFloat(started)
                let percent = Int((share * 100.0).rounded())
                page.heading(t("Кто пишет первым", "Who writes first"))
                let center = CGPoint(x: 195.0, y: 256.0)
                let circle = CGFloat.pi * 2.0
                let top = -CGFloat.pi / 2.0
                page.stroke(UIBezierPath(arcCenter: center, radius: 130.0, startAngle: 0.0, endAngle: circle, clockwise: true), color: UIColor(white: 1.0, alpha: 0.14), width: 30.0, delay: nil)
                if share > 0.0 {
                    let end = top + circle * min(0.999, share)
                    page.stroke(UIBezierPath(arcCenter: center, radius: 130.0, startAngle: top, endAngle: end, clockwise: true), color: accent, width: 30.0, delay: 0.25)
                }
                page.number(percent, suffix: "%", y: 208.0, size: 76.0, alignment: .center, x: 90.0, width: 210.0)
                page.text(t("разговоров начинаю я", "of talks start with me"), y: 420.0, size: 27.0, weight: .heavy, alignment: .center, delay: 0.4)
                let comment: String
                if percent >= 60 {
                    comment = t("Без меня все бы молчали", "Without me it would be quiet")
                } else if percent <= 40 {
                    comment = t("Мне чаще пишут сами", "People mostly write to me first")
                } else {
                    comment = t("Почти поровну, всё честно", "About half and half, fair enough")
                }
                page.text(comment, y: 460.0, size: 18.0, weight: .medium, color: dim, alignment: .center, delay: 0.5)
                page.statCard(CGRect(x: side, y: 512.0, width: half, height: 124.0), symbol: "arrow.up.right.circle.fill", value: number(recap.startedByUser), caption: plural(recap.startedByUser, "раз начинаю я", "раза начинаю я", "раз начинаю я", "times I began"), delay: 0.6)
                page.statCard(CGRect(x: side + half + 12.0, y: 512.0, width: half, height: 124.0), symbol: "arrow.down.left.circle.fill", value: number(recap.startedByOthers), caption: plural(recap.startedByOthers, "раз начинают мне", "раза начинают мне", "раз начинают мне", "times they began"), delay: 0.68)
            }
        }

        // A day as a clock.
        if let busiest = recap.busiestHour {
            add { page in
                let accent = UIColor(rgb: page.palette.accent)
                page.heading(t("Мои сутки", "My day"))
                page.text(persona.title, y: 62.0, size: 42.0, weight: .heavy, lines: 1, delay: 0.1)
                let from = String(format: "%02d:00", busiest)
                let to = String(format: "%02d:00", (busiest + 3) % 24)
                page.text(t("Чаще всего пишу с \(from) до \(to)", "I write most from \(from) to \(to)"), y: 120.0, size: 18.0, weight: .semibold, color: dim, delay: 0.18)
                let center = CGPoint(x: 195.0, y: 366.0)
                let highest = CGFloat(max(1, recap.hours.max() ?? 1))
                /// A point of the dial, midnight on top.
                func point(_ hour: Int, _ radius: CGFloat) -> CGPoint {
                    let turn = CGFloat(hour) / 24.0 - 0.25
                    let angle: CGFloat = turn * CGFloat.pi * 2.0
                    let x: CGFloat = cos(angle) * radius
                    let y: CGFloat = sin(angle) * radius
                    return CGPoint(x: center.x + x, y: center.y + y)
                }
                for (hour, count) in recap.hours.enumerated() {
                    let length: CGFloat = 6.0 + 78.0 * CGFloat(count) / highest
                    let path = UIBezierPath()
                    path.move(to: point(hour, 62.0))
                    path.addLine(to: point(hour, 62.0 + length))
                    let isBusiest = (hour - busiest + 24) % 24 < 3
                    page.stroke(path, color: isBusiest ? accent : UIColor(white: 1.0, alpha: 0.4), width: 11.0, delay: 0.25 + Double(hour) * 0.03)
                }
                for hour in [0, 6, 12, 18] {
                    let place = point(hour, 166.0)
                    page.text(String(format: "%02d", hour), y: place.y - 10.0, size: 16.0, color: dim, alignment: .center, x: place.x - 20.0, width: 40.0, lines: 1, delay: 0.4)
                }
                let emblem = page.card(CGRect(x: center.x - 40.0, y: center.y - 40.0, width: 80.0, height: 80.0), delay: 0.3, radius: 40.0)
                page.symbol(persona.symbol, size: 32.0, center: CGPoint(x: 40.0, y: 40.0), in: emblem)

                if let most = recap.weekdays.max(), most > 0, let weekday = recap.weekdays.firstIndex(of: most) {
                    let names = isRussian ? ["понедельник", "вторник", "среда", "четверг", "пятница", "суббота", "воскресенье"] : ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
                    let card = page.card(CGRect(x: side, y: 566.0, width: inner, height: 66.0), delay: 0.9, radius: 22.0)
                    page.symbol("calendar", size: 22.0, center: CGPoint(x: 34.0, y: 33.0), in: card)
                    page.text(t("Любимый день: ", "Favourite day: ") + names[weekday], y: 21.0, size: 19.0, x: 64.0, width: inner - 80.0, lines: 1, in: card)
                }
            }
        }

        // What was sent besides words.
        var media: [(symbol: String, value: String, caption: String)] = []
        if recap.voices > 0 {
            media.append(("mic.fill", number(recap.voices), plural(recap.voices, "голосовое", "голосовых", "голосовых", "voice messages") + ", " + duration(recap.voiceSeconds)))
        }
        if recap.rounds > 0 {
            media.append(("video.circle.fill", number(recap.rounds), plural(recap.rounds, "кружок", "кружка", "кружков", "video messages")))
        }
        if recap.photos > 0 {
            media.append(("photo.fill", number(recap.photos), plural(recap.photos, "фотография", "фотографии", "фотографий", "photos")))
        }
        if recap.stickers > 0 {
            media.append(("face.smiling.fill", number(recap.stickers), plural(recap.stickers, "стикер", "стикера", "стикеров", "stickers")))
        }
        if recap.gifs > 0 {
            media.append(("sparkles.tv.fill", number(recap.gifs), t("GIF", "GIFs")))
        }
        if recap.videos > 0 {
            media.append(("film.fill", number(recap.videos), plural(recap.videos, "видео", "видео", "видео", "videos")))
        }
        if recap.calls > 0 {
            media.append(("phone.fill", number(recap.calls), plural(recap.calls, "звонок", "звонка", "звонков", "calls") + ", " + duration(recap.callSeconds)))
        }
        if recap.automatic > 0 {
            media.append(("wand.and.stars", number(recap.automatic), plural(recap.automatic, "ответ написал ИИ", "ответа написал ИИ", "ответов написал ИИ", "answers by the AI")))
        }
        if media.count >= 2 {
            add { page in
                page.heading(t("Не только слова", "Not only words"))
                page.text(t("Чем я делюсь", "What I share"), y: 62.0, size: 42.0, weight: .heavy, lines: 1, delay: 0.1)
                for (index, item) in media.prefix(8).enumerated() {
                    let frame = CGRect(x: side + CGFloat(index % 2) * (half + 12.0), y: 140.0 + CGFloat(index / 2) * 134.0, width: half, height: 124.0)
                    page.statCard(frame, symbol: item.symbol, value: item.value, caption: item.caption, delay: 0.2 + Double(index) * 0.08)
                }
            }
        }

        // Words and emoji.
        if recap.words.count >= 3 || !recap.emoji.isEmpty {
            add { page in
                let accent = UIColor(rgb: page.palette.accent)
                page.heading(t("Мои слова года", "My words of the year"))
                var y: CGFloat = 70.0
                for (index, word) in recap.words.prefix(7).enumerated() {
                    let size = 62.0 - CGFloat(index) * 6.4
                    let label = page.text(word.text, y: y, size: size, weight: .heavy, color: index % 2 == 0 ? white : accent, lines: 1, delay: 0.1 + Double(index) * 0.08)
                    let used = min(label.intrinsicContentSize.width, inner - 64.0)
                    label.frame = CGRect(x: side, y: y, width: inner - 64.0, height: label.frame.height)
                    page.text("×" + number(word.count), y: y + label.frame.height / 2.0 - 11.0, size: 16.0, weight: .semibold, color: dim, x: side + used + 10.0, width: 60.0, lines: 1, delay: 0.2 + Double(index) * 0.08)
                    y = label.frame.maxY - 2.0
                }
                if !recap.emoji.isEmpty {
                    let top = max(y + 22.0, 496.0)
                    page.card(CGRect(x: side, y: top, width: inner, height: 126.0), delay: 0.7)
                    let count = min(5, recap.emoji.count)
                    let step = inner / CGFloat(count)
                    for (index, item) in recap.emoji.prefix(count).enumerated() {
                        let x = side + CGFloat(index) * step
                        page.text(item.text, y: top + 20.0, size: 46.0, weight: .regular, alignment: .center, x: x, width: step, lines: 1, delay: 0.8 + Double(index) * 0.07, entrance: .pop)
                        page.text(number(item.count), y: top + 86.0, size: 15.0, weight: .semibold, color: dim, alignment: .center, x: x, width: step, lines: 1, delay: 0.85 + Double(index) * 0.07)
                    }
                }
            }
        }

        // Records.
        if recap.longest != nil || recap.streak != nil {
            add { page in
                let accent = UIColor(rgb: page.palette.accent)
                page.heading(t("Рекорды года", "Records of the year"))
                var y: CGFloat = 78.0
                if let longest = recap.longest {
                    let card = page.card(CGRect(x: side - 8.0, y: y, width: inner + 16.0, height: 258.0), delay: 0.15, radius: 32.0)
                    page.symbol("hourglass", size: 26.0, center: CGPoint(x: 38.0, y: 40.0), in: card)
                    page.text(t("Самый длинный разговор", "The longest talk"), y: 29.0, size: 17.0, weight: .semibold, color: dim, x: 66.0, width: 260.0, lines: 1, in: card)
                    page.text(duration(Int(longest.end - longest.start)), y: 74.0, size: 48.0, weight: .heavy, x: 22.0, width: inner - 28.0, lines: 1, in: card)
                    page.text(number(longest.count) + " " + plural(longest.count, "сообщение почти без пауз", "сообщения почти без пауз", "сообщений почти без пауз", "messages, hardly a pause"), y: 138.0, size: 17.0, weight: .semibold, color: accent, x: 22.0, width: inner - 28.0, lines: 1, in: card)
                    page.avatar(avatar(longest.peerId), placeholder: placeholder(longest.peerId, longest.title), frame: CGRect(x: side + 14.0, y: y + 184.0, width: 48.0, height: 48.0), delay: 0.4)
                    page.text(name(longest.peerId, longest.title), y: 186.0, size: 18.0, x: 82.0, width: 240.0, lines: 1, in: card)
                    page.text(date(longest.start), y: 210.0, size: 14.0, weight: .medium, color: dim, x: 82.0, width: 240.0, lines: 1, in: card)
                    y += 274.0
                }
                if let streak = recap.streak {
                    let card = page.card(CGRect(x: side - 8.0, y: y, width: inner + 16.0, height: 258.0), delay: 0.35, radius: 32.0)
                    page.symbol("flame.fill", size: 26.0, center: CGPoint(x: 38.0, y: 40.0), in: card)
                    page.text(t("Дней подряд на связи", "Days in a row in touch"), y: 29.0, size: 17.0, weight: .semibold, color: dim, x: 66.0, width: 260.0, lines: 1, in: card)
                    page.number(streak.days, y: 62.0, size: 92.0, x: 22.0, width: inner - 28.0, color: accent, in: card)
                    page.avatar(avatar(streak.peerId), placeholder: placeholder(streak.peerId, streak.title), frame: CGRect(x: side + 14.0, y: y + 184.0, width: 48.0, height: 48.0), delay: 0.6)
                    page.text(name(streak.peerId, streak.title), y: 197.0, size: 18.0, x: 82.0, width: 240.0, lines: 1, in: card)
                }
            }
        }

        // The year on one poster.
        add(isFestive: true) { page in
            let accent = UIColor(rgb: page.palette.accent)
            page.text("\(recap.year)", y: 20.0, size: 112.0, weight: .black, color: accent, alignment: .center, lines: 1)
            let badge = page.card(CGRect(x: 65.0, y: 158.0, width: 260.0, height: 46.0), delay: 0.12, radius: 23.0)
            page.symbol(persona.symbol, size: 17.0, center: CGPoint(x: 30.0, y: 23.0), in: badge)
            page.text(persona.title, y: 12.0, size: 18.0, alignment: .center, x: 48.0, width: 184.0, lines: 1, in: badge)
            page.statCard(CGRect(x: side, y: 224.0, width: half, height: 124.0), symbol: "bubble.left.and.bubble.right.fill", value: number(recap.total), caption: plural(recap.total, "сообщение", "сообщения", "сообщений", "messages"), delay: 0.2)
            page.statCard(CGRect(x: side + half + 12.0, y: 224.0, width: half, height: 124.0), symbol: "calendar", value: number(recap.activeDays), caption: plural(recap.activeDays, "день на связи", "дня на связи", "дней на связи", "days in touch"), delay: 0.27)
            if let first = recap.chats.first {
                let card = page.card(CGRect(x: side, y: 360.0, width: inner, height: 92.0), delay: 0.34)
                page.avatar(avatar(first.peerId), placeholder: placeholder(first.peerId, first.title), frame: CGRect(x: side + 16.0, y: 376.0, width: 60.0, height: 60.0), delay: 0.45)
                page.text(t("Человек года", "Person of the year"), y: 20.0, size: 14.0, weight: .medium, color: dim, x: 92.0, width: inner - 108.0, lines: 1, in: card)
                page.text(name(first.peerId, first.title), y: 40.0, size: 24.0, weight: .heavy, x: 92.0, width: inner - 108.0, lines: 1, in: card)
            }
            let word = recap.words.first?.text
            let emoji = recap.emoji.prefix(3).map { $0.text }.joined(separator: " ")
            var bottom: [(caption: String, value: String)] = []
            if let word {
                bottom.append((t("Слово года", "Word of the year"), word))
            }
            if !emoji.isEmpty {
                bottom.append((t("Эмодзи года", "Emoji of the year"), emoji))
            }
            for (index, item) in bottom.enumerated() {
                let width = bottom.count == 1 ? inner : half
                let card = page.card(CGRect(x: side + CGFloat(index) * (half + 12.0), y: 464.0, width: width, height: 104.0), delay: 0.41 + Double(index) * 0.07)
                page.text(item.caption, y: 18.0, size: 14.0, weight: .medium, color: dim, x: 16.0, width: width - 32.0, lines: 1, in: card)
                page.text(item.value, y: 44.0, size: 26.0, weight: .heavy, x: 16.0, width: width - 32.0, lines: 1, in: card)
            }
            page.text(t("Итоги года в RealGram", "Year in Review, RealGram"), y: 604.0, size: 17.0, weight: .semibold, color: dim, alignment: .center, delay: 0.6)
        }
        return pages
    }
}
