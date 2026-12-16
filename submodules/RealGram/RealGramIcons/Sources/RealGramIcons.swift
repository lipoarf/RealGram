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
