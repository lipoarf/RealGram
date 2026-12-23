import UIKit

// The parts of ComponentFlow's transition that the pickers use, with its signatures.
public struct ComponentTransition {
    public let duration: Double

    public static let immediate = ComponentTransition(duration: 0.0)

    public static func spring(duration: Double) -> ComponentTransition {
        return ComponentTransition(duration: duration)
    }

    private func run(_ f: @escaping () -> Void, _ completion: ((Bool) -> Void)?) {
        if self.duration == 0.0 {
            f()
            completion?(true)
        } else {
            UIView.animate(withDuration: self.duration, delay: 0.0, usingSpringWithDamping: 0.9, initialSpringVelocity: 0.0, options: [], animations: f, completion: completion)
        }
    }

    public func setFrame(view: UIView, frame: CGRect, completion: ((Bool) -> Void)? = nil) {
        self.run({ view.frame = frame }, completion)
    }

    public func setPosition(view: UIView, position: CGPoint, delay: Double = 0.0, completion: ((Bool) -> Void)? = nil) {
        self.run({ view.center = position }, completion)
    }

    public func setAlpha(view: UIView, alpha: CGFloat, delay: Double = 0.0, completion: ((Bool) -> Void)? = nil) {
        self.run({ view.alpha = alpha }, completion)
    }

    public func setTintColor(view: UIView, color: UIColor, completion: ((Bool) -> Void)? = nil) {
        self.run({ view.tintColor = color }, completion)
    }

    public func setBackgroundColor(view: UIView, color: UIColor, completion: ((Bool) -> Void)? = nil) {
        self.run({ view.backgroundColor = color }, completion)
    }
}
