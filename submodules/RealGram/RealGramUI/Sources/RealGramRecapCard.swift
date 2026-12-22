import Foundation
import UIKit
import Display
import TelegramPresentationData
import RealGramCore

/// The recap as pictures to swipe through and share, each 1080×1920.
enum RealGramRecapCard {
    static let size = CGSize(width: 1080.0, height: 1920.0)
    private static let side: CGFloat = 96.0
    private static let width: CGFloat = 1080.0 - 96.0 * 2.0

    private static func number(_ value: Int) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .decimal
        formatter.groupingSeparator = " "
        return formatter.string(from: NSNumber(value: value)) ?? "\(value)"
    }

    private static func render(theme: RealGramTheme, year: Int, caption: String, draw: () -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1.0
        format.opaque = true
        return UIGraphicsImageRenderer(size: RealGramRecapCard.size, format: format).image { rendererContext in
            let context = rendererContext.cgContext
            let size = RealGramRecapCard.size
            UIColor(rgb: theme.dark.wallpaper[0]).setFill()
            context.fill(CGRect(origin: CGPoint(), size: size))
            let values = Array(theme.dark.bubbles.reversed()) + Array(theme.dark.wallpaper.prefix(1))
            let colors = values.map { UIColor(rgb: $0 & 0xffffff).cgColor } as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: nil) {
                context.drawLinearGradient(gradient, start: CGPoint(), end: CGPoint(x: size.width * 0.6, y: size.height), options: [.drawsAfterEndLocation])
            }
            UIColor(argb: theme.dark.accent).withAlphaComponent(0.2).setFill()
            context.fillEllipse(in: CGRect(x: 560.0, y: -260.0, width: 860.0, height: 860.0))
            UIColor(white: 1.0, alpha: 0.05).setFill()
            context.fillEllipse(in: CGRect(x: -340.0, y: 1280.0, width: 900.0, height: 900.0))

            RealGramRecapCard.text(caption, y: 170.0, size: 56.0, weight: .semibold, alpha: 0.8)
            draw()
            RealGramRecapCard.text("RealGram · \(year)", y: 1760.0, size: 40.0, weight: .semibold, alpha: 0.6)
        }
    }

    /// Draws a text, smaller when it would be higher than `maxHeight`; its bottom.
    @discardableResult
    private static func text(_ string: String, x: CGFloat = RealGramRecapCard.side, y: CGFloat, size: CGFloat, weight: UIFont.Weight, alpha: CGFloat = 1.0, maxHeight: CGFloat = 2000.0) -> CGFloat {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byWordWrapping
        var size = size
        while true {
            let attributed = NSAttributedString(string: string, attributes: [
                .font: UIFont.systemFont(ofSize: size, weight: weight),
                .foregroundColor: UIColor(white: 1.0, alpha: alpha),
                .paragraphStyle: paragraph
            ])
            let options: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]
            let height = ceil(attributed.boundingRect(with: CGSize(width: RealGramRecapCard.width, height: 4000.0), options: options, context: nil).height)
            if height > maxHeight && size > 24.0 {
                size -= 6.0
                continue
            }
            attributed.draw(with: CGRect(x: x, y: y, width: RealGramRecapCard.width, height: height), options: options, context: nil)
            return y + height
        }
    }

    private static func bar(_ rect: CGRect, alpha: CGFloat) {
        UIColor(white: 1.0, alpha: alpha).setFill()
        UIBezierPath(roundedRect: rect, cornerRadius: min(18.0, min(rect.width, rect.height) / 2.0)).fill()
    }

    /// A bar filled to `share`, from 0 to 1.
    private static func share(_ share: CGFloat, y: CGFloat, height: CGFloat) {
        RealGramRecapCard.bar(CGRect(x: RealGramRecapCard.side, y: y, width: RealGramRecapCard.width, height: height), alpha: 0.2)
        RealGramRecapCard.bar(CGRect(x: RealGramRecapCard.side, y: y, width: max(height, RealGramRecapCard.width * share), height: height), alpha: 0.95)
    }

    static func images(recap: RealGramRecap, hidesNames: Bool, presentationData: PresentationData) -> [UIImage] {
        func t(_ russian: String, _ english: String) -> String {
            return RealGramStrings.t(presentationData, russian, english)
        }
        func name(_ title: String) -> String {
            if !hidesNames {
                return title
            }
            let number = (recap.chats.firstIndex(where: { $0.title == title }) ?? 0) + 1
            return t("Собеседник \(number)", "Person \(number)")
        }
        let number = RealGramRecapCard.number
        let themes = RealGramTheme.all
        var result: [UIImage] = []
        func add(_ caption: String, _ draw: () -> Void) {
            result.append(RealGramRecapCard.render(theme: themes[result.count % themes.count], year: recap.year, caption: caption, draw: draw))
        }

        add(t("Мой \(recap.year) в личных чатах", "My \(recap.year) in private chats")) {
            var y = RealGramRecapCard.text(number(recap.total), y: 560.0, size: 220.0, weight: .heavy, maxHeight: 280.0)
            y = RealGramRecapCard.text(t("сообщений за год", "messages this year"), y: y, size: 72.0, weight: .bold)
            let sent = recap.estimatedSent
            let received = max(0, recap.total - sent)
            y = RealGramRecapCard.text(t("Примерно \(number(sent)) моих и \(number(received)) мне", "About \(number(sent)) from me and \(number(received)) to me"), y: y + 60.0, size: 52.0, weight: .medium, alpha: 0.85)
            RealGramRecapCard.text(t("Чатов с людьми: \(recap.chats.count)", "Chats with people: \(recap.chats.count)"), y: y + 30.0, size: 52.0, weight: .medium, alpha: 0.85)
        }

        let top = Array(recap.chats.prefix(5))
        if let most = top.first {
            add(t("С кем больше всего сообщений", "Who I talked to most")) {
                var y: CGFloat = 460.0
                for (index, chat) in top.enumerated() {
                    let bottom = RealGramRecapCard.text("\(index + 1). \(name(chat.title))", y: y, size: index == 0 ? 76.0 : 58.0, weight: .bold, maxHeight: 100.0)
                    RealGramRecapCard.share(CGFloat(chat.count) / CGFloat(max(1, most.count)), y: bottom + 16.0, height: 22.0)
                    y = RealGramRecapCard.text(number(chat.count), y: bottom + 50.0, size: 40.0, weight: .medium, alpha: 0.7) + 50.0
                }
            }
        }

        let started = recap.startedByUser + recap.startedByOthers
        if started >= 5 {
            add(t("Кто пишет первым", "Who writes first")) {
                let percent = Int((Double(recap.startedByUser) * 100.0 / Double(started)).rounded())
                var y = RealGramRecapCard.text("\(percent)%", y: 560.0, size: 300.0, weight: .heavy, maxHeight: 380.0)
                y = RealGramRecapCard.text(t("разговоров начинаю я", "of conversations start with me"), y: y, size: 72.0, weight: .bold)
                RealGramRecapCard.share(CGFloat(percent) / 100.0, y: y + 70.0, height: 36.0)
                let comment: String
                if percent >= 60 {
                    comment = t("Без меня все бы молчали", "Without me it would be quiet")
                } else if percent <= 40 {
                    comment = t("Мне чаще пишут сами", "People mostly write to me first")
                } else {
                    comment = t("Почти поровну", "About half and half")
                }
                RealGramRecapCard.text(comment, y: y + 160.0, size: 52.0, weight: .medium, alpha: 0.85)
            }
        }

        if let busiest = recap.busiestHour {
            add(t("Когда я на связи", "When I am around")) {
                let from = String(format: "%02d:00", busiest)
                let to = String(format: "%02d:00", (busiest + 3) % 24)
                var y = RealGramRecapCard.text("\(from)–\(to)", y: 500.0, size: 150.0, weight: .heavy, maxHeight: 200.0)
                let kind: String
                switch busiest {
                case 22, 23, 0, 1, 2, 3:
                    kind = t("Ночная сова", "A night owl")
                case 4 ... 8:
                    kind = t("Ранний жаворонок", "An early bird")
                case 9 ... 15:
                    kind = t("Дневной человек", "A day person")
                default:
                    kind = t("Вечерний человек", "An evening person")
                }
                y = RealGramRecapCard.text(kind, y: y + 10.0, size: 72.0, weight: .bold)
                let highest = CGFloat(max(1, recap.hours.max() ?? 1))
                let bottom = y + 560.0
                let step = RealGramRecapCard.width / 24.0
                for (hour, count) in recap.hours.enumerated() {
                    let height = max(10.0, 460.0 * CGFloat(count) / highest)
                    let isBusiest = (hour - busiest + 24) % 24 < 3
                    RealGramRecapCard.bar(CGRect(x: RealGramRecapCard.side + CGFloat(hour) * step + 4.0, y: bottom - height, width: step - 8.0, height: height), alpha: isBusiest ? 0.95 : 0.35)
                }
                for hour in [0, 6, 12, 18] {
                    RealGramRecapCard.text(String(format: "%02d", hour), x: RealGramRecapCard.side + CGFloat(hour) * step, y: bottom + 16.0, size: 36.0, weight: .medium, alpha: 0.7)
                }
            }
        }

        if recap.words.count >= 3 || !recap.emoji.isEmpty {
            add(t("Мои слова года", "My words of the year")) {
                var y: CGFloat = 460.0
                for (index, word) in recap.words.prefix(6).enumerated() {
                    let position = CGFloat(index)
                    y = RealGramRecapCard.text("\(word.text)  ×\(number(word.count))", y: y, size: 110.0 - position * 11.0, weight: .bold, alpha: 1.0 - position * 0.08, maxHeight: 140.0) + 14.0
                }
                if !recap.emoji.isEmpty {
                    RealGramRecapCard.text(recap.emoji.prefix(5).map { $0.text }.joined(separator: " "), y: max(y + 60.0, 1240.0), size: 150.0, weight: .regular, maxHeight: 200.0)
                }
            }
        }

        if let longest = recap.longest {
            add(t("Самый длинный разговор", "The longest conversation")) {
                let formatter = DateFormatter()
                formatter.locale = Locale(identifier: RealGramStrings.isRussian(presentationData) ? "ru_RU" : "en_US")
                formatter.setLocalizedDateFormatFromTemplate("dMMMM")
                let minutes = max(1, Int(longest.end - longest.start) / 60)
                let duration: String
                if minutes >= 60 {
                    duration = t("\(minutes / 60) ч \(minutes % 60) мин", "\(minutes / 60) h \(minutes % 60) min")
                } else {
                    duration = t("\(minutes) мин", "\(minutes) min")
                }
                var y = RealGramRecapCard.text(duration, y: 560.0, size: 180.0, weight: .heavy, maxHeight: 240.0)
                y = RealGramRecapCard.text(t("почти без пауз, сообщений: \(number(longest.count))", "hardly a pause, \(number(longest.count)) messages"), y: y, size: 64.0, weight: .bold)
                y = RealGramRecapCard.text(name(longest.title), y: y + 70.0, size: 72.0, weight: .bold, maxHeight: 180.0)
                RealGramRecapCard.text(formatter.string(from: Date(timeIntervalSince1970: TimeInterval(longest.start))), y: y + 10.0, size: 52.0, weight: .medium, alpha: 0.8)
            }
        }
        return result
    }
}
