import ComponentFlow
import UIKit

/// The system's glass, as the app's own view puts it on.
public final class GlassBackgroundView: UIView {
    public struct TintColor: Equatable {
        public enum Kind: Equatable {
            case panel
        }

        public init(kind: Kind) {
        }
    }

    private let effectView = UIVisualEffectView()

    public var contentView: UIView {
        return self.effectView.contentView
    }

    override public init(frame: CGRect) {
        super.init(frame: frame)
        self.addSubview(self.effectView)
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    public func update(size: CGSize, cornerRadius: CGFloat, isDark: Bool, tintColor: TintColor, isInteractive: Bool = false, isVisible: Bool = true, transition: ComponentTransition) {
        self.effectView.overrideUserInterfaceStyle = isDark ? .dark : .light
        if #available(iOS 26.0, *) {
            if self.effectView.effect == nil {
                let effect = UIGlassEffect(style: .regular)
                effect.tintColor = UIColor(white: 1.0, alpha: isDark ? 0.025 : 0.1)
                effect.isInteractive = isInteractive
                self.effectView.effect = effect
            }
            self.effectView.cornerConfiguration = .corners(radius: .fixed(Double(cornerRadius)))
        }
        transition.setFrame(view: self.effectView, frame: CGRect(origin: CGPoint(), size: size))
    }
}
