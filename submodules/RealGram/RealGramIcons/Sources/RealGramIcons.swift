import Foundation
import UIKit

/// RealGram's icons. Every one is drawn here as a vector path: RealGram uses icons, never emoji.
public enum RealGramIcons {
    /// A ghost (ghost mode) filling `rect`: a round head, a scalloped hem and two eyes cut out.
    public static func ghostPath(in rect: CGRect) -> UIBezierPath {
        let w = rect.width
        let h = rect.height
        let x = rect.minX
        let y = rect.minY
        let radius = w / 2.0
        let hemDepth = h * 0.14

        let path = UIBezierPath()
        path.move(to: CGPoint(x: x, y: y + radius))
        path.addArc(withCenter: CGPoint(x: x + radius, y: y + radius), radius: radius, startAngle: CGFloat.pi, endAngle: 0.0, clockwise: true)
        path.addLine(to: CGPoint(x: x + w, y: y + h))
        // Three scallops along the hem, right to left.
        let scallops = 3
        let step = w / CGFloat(scallops)
        for i in 0 ..< scallops {
            let right = x + w - CGFloat(i) * step
            let left = right - step
            path.addQuadCurve(to: CGPoint(x: left, y: y + h), controlPoint: CGPoint(x: (left + right) / 2.0, y: y + h - hemDepth * 2.0))
        }
        path.close()

        let eyeWidth = w * 0.17
        let eyeHeight = h * 0.2
        let eyeY = y + radius - eyeHeight * 0.45
        path.append(UIBezierPath(ovalIn: CGRect(x: x + w * 0.3 - eyeWidth / 2.0, y: eyeY, width: eyeWidth, height: eyeHeight)))
        path.append(UIBezierPath(ovalIn: CGRect(x: x + w * 0.7 - eyeWidth / 2.0, y: eyeY, width: eyeWidth, height: eyeHeight)))
        path.usesEvenOddFillRule = true
        return path
    }

    /// The ghost in `color`, `size` points (its body keeps a 5:6 aspect inside the size).
    public static func ghost(size: CGSize, color: UIColor) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { _ in
            let bodyHeight = size.height
            let bodyWidth = min(size.width, bodyHeight * 5.0 / 6.0)
            let rect = CGRect(x: (size.width - bodyWidth) / 2.0, y: 0.0, width: bodyWidth, height: bodyHeight)
            color.setFill()
            RealGramIcons.ghostPath(in: rect).fill()
        }
    }

    /// A Settings row icon: a white glyph on a rounded square of `colors` (top to bottom), the size of Telegram's
    /// settings icons.
    public static func settingsIcon(colors: [UIColor], drawGlyph: (CGRect) -> Void) -> UIImage {
        let size = CGSize(width: 30.0, height: 30.0)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { rendererContext in
            let context = rendererContext.cgContext
            let bounds = CGRect(origin: CGPoint(), size: size)
            UIBezierPath(roundedRect: bounds, cornerRadius: 7.0).addClip()
            var locations: [CGFloat] = [0.0, 1.0]
            let cgColors = colors.map { $0.cgColor } as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cgColors, locations: &locations) {
                context.drawLinearGradient(gradient, start: CGPoint(), end: CGPoint(x: 0.0, y: size.height), options: [])
            }
            UIColor.white.setFill()
            drawGlyph(bounds)
        }
    }

    /// A Settings row icon with an SF Symbol glyph in white.
    public static func symbolSettingsIcon(_ name: String, colors: [UIColor], pointSize: CGFloat = 16.0) -> UIImage {
        return RealGramIcons.settingsIcon(colors: colors, drawGlyph: { bounds in
            let configuration = UIImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
            guard let symbol = UIImage(systemName: name, withConfiguration: configuration)?.withTintColor(.white, renderingMode: .alwaysOriginal) else {
                return
            }
            let size = symbol.size
            symbol.draw(in: CGRect(x: (bounds.width - size.width) / 2.0, y: (bounds.height - size.height) / 2.0, width: size.width, height: size.height))
        })
    }

    /// RealGram's colours for its rows.
    public static let violet: [UIColor] = [UIColor(red: 0.61, green: 0.36, blue: 1.0, alpha: 1.0), UIColor(red: 0.35, green: 0.19, blue: 0.82, alpha: 1.0)]
    public static let aiColors: [UIColor] = [UIColor(red: 0.36, green: 0.55, blue: 1.0, alpha: 1.0), UIColor(red: 0.58, green: 0.27, blue: 0.95, alpha: 1.0)]

    public static let red: [UIColor] = [UIColor(red: 1.0, green: 0.42, blue: 0.38, alpha: 1.0), UIColor(red: 0.89, green: 0.2, blue: 0.22, alpha: 1.0)]
    public static let orange: [UIColor] = [UIColor(red: 1.0, green: 0.62, blue: 0.24, alpha: 1.0), UIColor(red: 0.96, green: 0.38, blue: 0.12, alpha: 1.0)]
    public static let green: [UIColor] = [UIColor(red: 0.36, green: 0.8, blue: 0.5, alpha: 1.0), UIColor(red: 0.16, green: 0.62, blue: 0.4, alpha: 1.0)]
    public static let blue: [UIColor] = [UIColor(red: 0.2, green: 0.72, blue: 0.98, alpha: 1.0), UIColor(red: 0.12, green: 0.48, blue: 0.9, alpha: 1.0)]
    public static let pink: [UIColor] = [UIColor(red: 0.98, green: 0.36, blue: 0.56, alpha: 1.0), UIColor(red: 0.85, green: 0.16, blue: 0.4, alpha: 1.0)]
    public static let gray: [UIColor] = [UIColor(red: 0.45, green: 0.47, blue: 0.53, alpha: 1.0), UIColor(red: 0.27, green: 0.29, blue: 0.34, alpha: 1.0)]

    /// The big icon at the top of a screen, as in iOS Settings. "R" is RealGram's own letter, anything else an SF Symbol.
    public static func heroIcon(_ name: String, colors: [UIColor], side: CGFloat) -> UIImage {
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { rendererContext in
            let context = rendererContext.cgContext
            let bounds = CGRect(x: 0.0, y: 0.0, width: side, height: side)
            UIBezierPath(roundedRect: bounds, cornerRadius: side * 0.235).addClip()
            let cgColors = colors.map { $0.cgColor } as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cgColors, locations: nil) {
                context.drawLinearGradient(gradient, start: CGPoint(), end: CGPoint(x: side * 0.4, y: side), options: [.drawsAfterEndLocation])
            }
            if name == "R" {
                let text = NSAttributedString(string: name, attributes: [
                    .font: UIFont.systemFont(ofSize: side * 0.62, weight: .bold),
                    .foregroundColor: UIColor.white
                ])
                let size = text.size()
                text.draw(at: CGPoint(x: (side - size.width) / 2.0, y: (side - size.height) / 2.0))
                return
            }
            if name == "realgram.mask" {
                UIColor.white.setFill()
                RealGramShape.draw(RealGramShape.mask, in: bounds.insetBy(dx: side * 0.2, dy: side * 0.2))
                return
            }
            let configuration = UIImage.SymbolConfiguration(pointSize: side * 0.44, weight: .semibold)
            if let symbol = UIImage(systemName: name, withConfiguration: configuration)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                // Wide symbols are made to fit.
                let scale = min(1.0, side * 0.66 / max(symbol.size.width, symbol.size.height))
                let size = CGSize(width: symbol.size.width * scale, height: symbol.size.height * scale)
                symbol.draw(in: CGRect(x: (side - size.width) / 2.0, y: (side - size.height) / 2.0, width: size.width, height: size.height))
            }
        }
    }

    /// The AI assistant.
    public static let aiSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("sparkles", colors: RealGramIcons.aiColors)
    public static let deletedSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("trash.fill", colors: [UIColor(red: 1.0, green: 0.42, blue: 0.38, alpha: 1.0), UIColor(red: 0.89, green: 0.2, blue: 0.22, alpha: 1.0)], pointSize: 15.0)
    public static let mediaSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("flame.fill", colors: [UIColor(red: 1.0, green: 0.62, blue: 0.24, alpha: 1.0), UIColor(red: 0.96, green: 0.38, blue: 0.12, alpha: 1.0)], pointSize: 15.0)
    public static let pinSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("pin.fill", colors: [UIColor(red: 0.2, green: 0.78, blue: 0.55, alpha: 1.0), UIColor(red: 0.1, green: 0.6, blue: 0.4, alpha: 1.0)], pointSize: 15.0)
    public static let adsSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("nosign", colors: [UIColor(red: 0.98, green: 0.36, blue: 0.56, alpha: 1.0), UIColor(red: 0.85, green: 0.16, blue: 0.4, alpha: 1.0)], pointSize: 15.0)
    public static let designSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("paintbrush.fill", colors: [UIColor(red: 0.2, green: 0.72, blue: 0.98, alpha: 1.0), UIColor(red: 0.12, green: 0.48, blue: 0.9, alpha: 1.0)], pointSize: 15.0)
    public static let bellSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("bell.badge.fill", colors: [UIColor(red: 1.0, green: 0.36, blue: 0.36, alpha: 1.0), UIColor(red: 0.9, green: 0.22, blue: 0.3, alpha: 1.0)], pointSize: 15.0)
    public static let shieldSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("lock.open.fill", colors: [UIColor(red: 0.3, green: 0.78, blue: 0.9, alpha: 1.0), UIColor(red: 0.15, green: 0.55, blue: 0.75, alpha: 1.0)], pointSize: 15.0)
    public static let autopilotSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("megaphone.fill", colors: RealGramIcons.aiColors, pointSize: 14.0)
    public static let digestSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("sun.max.fill", colors: [UIColor(red: 1.0, green: 0.76, blue: 0.2, alpha: 1.0), UIColor(red: 0.96, green: 0.54, blue: 0.1, alpha: 1.0)], pointSize: 15.0)
    public static let autoReplySettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("arrowshape.turn.up.left.fill", colors: RealGramIcons.aiColors, pointSize: 14.0)
    public static let memorySettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("bookmark.fill", colors: [UIColor(red: 0.98, green: 0.36, blue: 0.56, alpha: 1.0), UIColor(red: 0.85, green: 0.16, blue: 0.4, alpha: 1.0)], pointSize: 14.0)
    public static let voiceSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("mic.fill", colors: RealGramIcons.violet, pointSize: 15.0)
    public static let guestSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("person.2.fill", colors: RealGramIcons.aiColors, pointSize: 13.0)
    public static let watchdogSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("binoculars.fill", colors: [UIColor(red: 1.0, green: 0.62, blue: 0.24, alpha: 1.0), UIColor(red: 0.96, green: 0.38, blue: 0.12, alpha: 1.0)], pointSize: 14.0)
    public static let translationSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("globe", colors: [UIColor(red: 0.2, green: 0.72, blue: 0.98, alpha: 1.0), UIColor(red: 0.12, green: 0.48, blue: 0.9, alpha: 1.0)], pointSize: 15.0)
    public static let recapSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("chart.bar.fill", colors: [UIColor(red: 0.2, green: 0.78, blue: 0.55, alpha: 1.0), UIColor(red: 0.1, green: 0.6, blue: 0.4, alpha: 1.0)], pointSize: 14.0)
    public static let peaceSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("heart.fill", colors: RealGramIcons.pink, pointSize: 14.0)
    public static let archiveSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("clock.arrow.circlepath", colors: [UIColor(red: 1.0, green: 0.42, blue: 0.38, alpha: 1.0), UIColor(red: 0.89, green: 0.2, blue: 0.22, alpha: 1.0)], pointSize: 15.0)
    public static let storageSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("internaldrive.fill", colors: [UIColor(red: 0.45, green: 0.47, blue: 0.53, alpha: 1.0), UIColor(red: 0.27, green: 0.29, blue: 0.34, alpha: 1.0)], pointSize: 14.0)
    public static let batterySettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("bolt.fill", colors: [UIColor(red: 0.36, green: 0.8, blue: 0.5, alpha: 1.0), UIColor(red: 0.16, green: 0.62, blue: 0.4, alpha: 1.0)], pointSize: 15.0)
    public static let backupSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("doc.fill", colors: [UIColor(red: 0.2, green: 0.72, blue: 0.98, alpha: 1.0), UIColor(red: 0.12, green: 0.48, blue: 0.9, alpha: 1.0)], pointSize: 14.0)
    public static let updatesSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("arrow.down.circle.fill", colors: RealGramIcons.violet, pointSize: 15.0)
    public static let themesSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("paintpalette.fill", colors: RealGramIcons.violet, pointSize: 15.0)
    public static let chatSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("bubble.left.and.bubble.right.fill", colors: [UIColor(red: 0.36, green: 0.8, blue: 0.5, alpha: 1.0), UIColor(red: 0.16, green: 0.62, blue: 0.4, alpha: 1.0)], pointSize: 13.0)
    public static let chatListSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("list.bullet", colors: [UIColor(red: 1.0, green: 0.7, blue: 0.25, alpha: 1.0), UIColor(red: 0.95, green: 0.5, blue: 0.1, alpha: 1.0)], pointSize: 15.0)
    public static let profileSettingsIcon: UIImage = RealGramIcons.symbolSettingsIcon("person.crop.circle.fill", colors: [UIColor(red: 0.2, green: 0.72, blue: 0.98, alpha: 1.0), UIColor(red: 0.12, green: 0.48, blue: 0.9, alpha: 1.0)], pointSize: 15.0)

    /// A theme's swatch for a list row: `colors` as a diagonal gradient on a rounded square, with an outgoing message
    /// bubble of `bubble` in its lower right.
    public static func themeSwatch(colors: [UIColor], bubble: UIColor) -> UIImage {
        let size = CGSize(width: 30.0, height: 30.0)
        let renderer = UIGraphicsImageRenderer(size: size)
        return renderer.image { rendererContext in
            let context = rendererContext.cgContext
            let bounds = CGRect(origin: CGPoint(), size: size)
            UIBezierPath(roundedRect: bounds, cornerRadius: 8.0).addClip()
            let cgColors = (colors.isEmpty ? [bubble] : colors).map { $0.cgColor } as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cgColors, locations: nil) {
                context.drawLinearGradient(gradient, start: CGPoint(), end: CGPoint(x: size.width, y: size.height), options: [])
            }
            bubble.setFill()
            UIBezierPath(roundedRect: CGRect(x: 11.0, y: 15.0, width: 15.0, height: 9.0), cornerRadius: 4.5).fill()
            UIColor(white: 1.0, alpha: 0.92).setFill()
            UIBezierPath(roundedRect: CGRect(x: 4.0, y: 6.0, width: 13.0, height: 7.0), cornerRadius: 3.5).fill()
        }
    }

    /// The assistant's big round emblem: sparkles on RealGram's AI gradient.
    public static func aiEmblem(size: CGFloat) -> UIImage {
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: size, height: size))
        return renderer.image { rendererContext in
            let context = rendererContext.cgContext
            let bounds = CGRect(origin: CGPoint(), size: CGSize(width: size, height: size))
            UIBezierPath(ovalIn: bounds).addClip()
            var locations: [CGFloat] = [0.0, 1.0]
            let cgColors = RealGramIcons.aiColors.map { $0.cgColor } as CFArray
            if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: cgColors, locations: &locations) {
                context.drawLinearGradient(gradient, start: CGPoint(), end: CGPoint(x: size, y: size), options: [])
            }
            let configuration = UIImage.SymbolConfiguration(pointSize: size * 0.42, weight: .semibold)
            if let symbol = UIImage(systemName: "sparkles", withConfiguration: configuration)?.withTintColor(.white, renderingMode: .alwaysOriginal) {
                let symbolSize = symbol.size
                symbol.draw(in: CGRect(x: (size - symbolSize.width) / 2.0, y: (size - symbolSize.height) / 2.0, width: symbolSize.width, height: symbolSize.height))
            }
        }
    }

    /// Settings ▸ Ghost mode.
    public static let ghostSettingsIcon: UIImage = RealGramIcons.settingsIcon(colors: [UIColor(red: 0.45, green: 0.47, blue: 0.53, alpha: 1.0), UIColor(red: 0.27, green: 0.29, blue: 0.34, alpha: 1.0)], drawGlyph: { bounds in
        let glyph = CGRect(x: bounds.midX - 8.0, y: bounds.midY - 9.5, width: 16.0, height: 19.0)
        RealGramIcons.ghostPath(in: glyph).fill()
    })

    /// Settings ▸ RealGram: the letter R on RealGram's violet.
    public static let realGramSettingsIcon: UIImage = RealGramIcons.settingsIcon(colors: [UIColor(red: 0.61, green: 0.36, blue: 1.0, alpha: 1.0), UIColor(red: 0.35, green: 0.19, blue: 0.82, alpha: 1.0)], drawGlyph: { bounds in
        let text = NSAttributedString(string: "R", attributes: [
            .font: UIFont.systemFont(ofSize: 19.0, weight: .bold),
            .foregroundColor: UIColor.white
        ])
        let textSize = text.size()
        text.draw(at: CGPoint(x: (bounds.width - textSize.width) / 2.0, y: (bounds.height - textSize.height) / 2.0))
    })
}
