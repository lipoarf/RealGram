import Foundation
import UIKit

/// An icon described in words, on a 24 by 24 field: "|" separates layers drawn one after another, ";" the shapes of a
/// layer, of which each next one cuts a hole where it lies on another. A shape is "rect x y width height radius",
/// "circle x y radius" or "path M … L … C … Z". `realgram/icons/preview.py` draws them without the app.
struct RealGramShape {
    static let robot = "circle 12 2.9 1.5 | rect 11.3 3.6 1.4 3.4 0 | rect 1.2 10.4 1.9 5.2 0.95 | rect 20.9 10.4 1.9 5.2 0.95 | rect 4 6.4 16 14 4.4; circle 8.8 12.2 1.65; circle 15.2 12.2 1.65; rect 8 16 8 1.7 0.85"
    static let demon = "path M 3.2 1.8 C 2.4 5.4 3.4 8.1 5.5 9.6 C 4.8 10.8 4.5 12.2 4.5 13.5 C 4.5 18.1 7.8 22 12 22 C 16.2 22 19.5 18.1 19.5 13.5 C 19.5 12.2 19.2 10.8 18.5 9.6 C 20.6 8.1 21.6 5.4 20.8 1.8 C 19.6 4.4 17.8 5.8 15.6 6.4 C 14.5 6 13.3 5.8 12 5.8 C 10.7 5.8 9.5 6 8.4 6.4 C 6.2 5.8 4.4 4.4 3.2 1.8 Z; path M 7.2 11.4 L 11 13.3 C 10.7 14.7 9.6 15.2 8.6 14.7 C 7.7 14.2 7.1 12.9 7.2 11.4 Z; path M 16.8 11.4 L 13 13.3 C 13.3 14.7 14.4 15.2 15.4 14.7 C 16.3 14.2 16.9 12.9 16.8 11.4 Z; path M 8.2 16.9 C 9.3 17.7 10.6 18 12 18 C 13.4 18 14.7 17.7 15.8 16.9 C 15.2 19 13.8 20 12 20 C 10.2 20 8.8 19 8.2 16.9 Z"
    static let radio = "rect 7 1.2 2.3 7.6 1.15 | rect 13.6 4.9 3 2.4 0.8 | rect 6 7 12 15.6 3; rect 8.5 9.7 7 3.7 1; rect 8.5 15.4 7 1.3 0.65; rect 8.5 18.1 7 1.3 0.65"
    static let helium = "path M 12 1.2 C 16.5 1.2 19.6 4.6 19.6 8.9 C 19.6 13.2 16.3 16.7 13 17.6 L 14 19.4 L 10 19.4 L 11 17.6 C 7.7 16.7 4.4 13.2 4.4 8.9 C 4.4 4.6 7.5 1.2 12 1.2 Z; path M 7 8.9 C 6.9 6.2 8.5 4.2 10.9 3.8 C 11.7 3.7 11.9 4.9 11.2 5.1 C 9.4 5.7 8.4 7.1 8.4 8.9 C 8.4 9.8 7.1 9.8 7 8.9 Z | path M 11.4 20.3 L 12.7 20.3 C 12.9 21.4 11.9 21.7 12.2 23.2 L 10.9 23.2 C 10.6 21.7 11.6 21.4 11.4 20.3 Z"
    static let voice = "rect 2.6 9.6 1.9 4.8 0.95 | rect 6.8 6.4 1.9 11.2 0.95 | rect 11.05 2.8 1.9 18.4 0.95 | rect 15.3 6.4 1.9 11.2 0.95 | rect 19.5 9.6 1.9 4.8 0.95"
    static let noMask = "path M 12 2 C 17.5 2 22 6.5 22 12 C 22 17.5 17.5 22 12 22 C 6.5 22 2 17.5 2 12 C 2 6.5 6.5 2 12 2 Z; path M 12 3.9 C 14 3.9 15.8 4.6 17.1 5.7 L 5.7 17.1 C 4.6 15.8 3.9 14 3.9 12 C 3.9 7.5 7.5 3.9 12 3.9 Z; path M 18.4 6.9 C 19.5 8.2 20.1 10 20.1 12 C 20.1 16.5 16.5 20.1 12 20.1 C 10 20.1 8.2 19.5 6.9 18.4 Z"
    static let mask = "path M 12 3.4 C 15.2 3.4 18.4 4 21 5.2 C 21.8 5.6 22.2 6.3 22.2 7.2 C 22.2 14.2 18.2 20.8 14.6 20.8 C 13.2 20.8 12.9 19.6 12 19.6 C 11.1 19.6 10.8 20.8 9.4 20.8 C 5.8 20.8 1.8 14.2 1.8 7.2 C 1.8 6.3 2.2 5.6 3 5.2 C 5.6 4 8.8 3.4 12 3.4 Z; path M 5.2 10.2 C 6.9 8.6 9.2 9 10.3 11.4 C 8.7 13.2 6.3 12.8 5.2 10.2 Z; path M 18.8 10.2 C 17.1 8.6 14.8 9 13.7 11.4 C 15.3 13.2 17.7 12.8 18.8 10.2 Z"

    private static let side: CGFloat = 24.0

    static func draw(_ description: String, in rect: CGRect) {
        let scale = min(rect.width, rect.height) / RealGramShape.side
        let transform = CGAffineTransform(translationX: rect.midX - scale * RealGramShape.side / 2.0, y: rect.midY - scale * RealGramShape.side / 2.0).scaledBy(x: scale, y: scale)
        for layer in description.components(separatedBy: "|") {
            let path = UIBezierPath()
            path.usesEvenOddFillRule = true
            for shape in layer.components(separatedBy: ";") {
                if let part = RealGramShape.path(shape) {
                    path.append(part)
                }
            }
            path.apply(transform)
            path.fill()
        }
    }

    private static func path(_ shape: String) -> UIBezierPath? {
        var words = shape.split(separator: " ").map(String.init)
        guard let kind = words.first else {
            return nil
        }
        words.removeFirst()
        if kind == "path" {
            return RealGramShape.path(commands: words)
        }
        let numbers = words.compactMap { Double($0).map { CGFloat($0) } }
        if kind == "rect", numbers.count == 5 {
            let rect = CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
            return numbers[4] > 0.0 ? UIBezierPath(roundedRect: rect, cornerRadius: numbers[4]) : UIBezierPath(rect: rect)
        } else if kind == "circle", numbers.count == 3 {
            return UIBezierPath(ovalIn: CGRect(x: numbers[0] - numbers[2], y: numbers[1] - numbers[2], width: numbers[2] * 2.0, height: numbers[2] * 2.0))
        }
        assertionFailure("not a shape: \(shape)")
        return nil
    }

    private static func path(commands: [String]) -> UIBezierPath {
        let path = UIBezierPath()
        var index = 0
        func point() -> CGPoint {
            guard index + 1 < commands.count, let x = Double(commands[index]), let y = Double(commands[index + 1]) else {
                assertionFailure("a point is missing")
                index = commands.count
                return path.isEmpty ? CGPoint() : path.currentPoint
            }
            index += 2
            return CGPoint(x: x, y: y)
        }
        while index < commands.count {
            let command = commands[index]
            index += 1
            switch command {
            case "M":
                path.move(to: point())
            case "L":
                path.addLine(to: point())
            case "C":
                let first = point()
                let second = point()
                path.addCurve(to: point(), controlPoint1: first, controlPoint2: second)
            case "Z":
                path.close()
            default:
                assertionFailure("not a command: \(command)")
            }
        }
        return path
    }
}

public extension RealGramIcons {
    /// The voices a recording can be given.
    enum Voice {
        case plain
        case robot
        case demon
        case radio
        case helium
    }

    /// A voice's icon, to be tinted.
    static func voice(_ voice: Voice, side: CGFloat) -> UIImage {
        let shape: String
        switch voice {
        case .plain:
            shape = RealGramShape.voice
        case .robot:
            shape = RealGramShape.robot
        case .demon:
            shape = RealGramShape.demon
        case .radio:
            shape = RealGramShape.radio
        case .helium:
            shape = RealGramShape.helium
        }
        return RealGramIcons.template(shape, side: side)
    }

    /// No mask, to be tinted.
    static func noMask(side: CGFloat) -> UIImage {
        return RealGramIcons.template(RealGramShape.noMask, side: side)
    }

    private static func template(_ shape: String, side: CGFloat) -> UIImage {
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            UIColor.white.setFill()
            RealGramShape.draw(shape, in: CGRect(x: 0.0, y: 0.0, width: side, height: side))
        }.withRenderingMode(.alwaysTemplate)
    }

    /// Masks and voices in Settings ▸ RealGram.
    static let effectsSettingsIcon: UIImage = RealGramIcons.settingsIcon(colors: [UIColor(red: 1.0, green: 0.42, blue: 0.62, alpha: 1.0), UIColor(red: 0.78, green: 0.20, blue: 0.86, alpha: 1.0)], drawGlyph: { bounds in
        RealGramShape.draw(RealGramShape.mask, in: bounds.insetBy(dx: 5.0, dy: 5.0))
    })

    static let voicesSettingsIcon: UIImage = RealGramIcons.settingsIcon(colors: [UIColor(red: 0.24, green: 0.80, blue: 0.98, alpha: 1.0), UIColor(red: 0.10, green: 0.48, blue: 0.96, alpha: 1.0)], drawGlyph: { bounds in
        RealGramShape.draw(RealGramShape.robot, in: bounds.insetBy(dx: 5.5, dy: 5.5))
    })
}
