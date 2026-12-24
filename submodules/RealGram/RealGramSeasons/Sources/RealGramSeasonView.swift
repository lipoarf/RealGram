import Foundation
import UIKit

/// A season over the whole app: pieces falling from top to bottom and branches along the edges. It takes no touches and
/// is hidden from VoiceOver. All the motion is Core Animation's, so the app does no work for it frame by frame.
/// Whoever adds it gives it its frame.
public final class RealGramSeasonView: UIView {
    public struct Content: Equatable {
        public var season: RealGramSeason?
        public var isFalling: Bool
        public var hasBranches: Bool
        /// False keeps the branches still.
        public var isMoving: Bool

        public init(season: RealGramSeason?, isFalling: Bool, hasBranches: Bool, isMoving: Bool) {
            self.season = season
            self.isFalling = isFalling
            self.hasBranches = hasBranches
            self.isMoving = isMoving
        }
    }

    private var content = Content(season: nil, isFalling: false, hasBranches: false, isMoving: false)
    private var laidOutSize: CGSize = .zero
    private var sceneLayer: CALayer?

    public init() {
        super.init(frame: .zero)

        self.isUserInteractionEnabled = false
        self.accessibilityElementsHidden = true
        self.clipsToBounds = true
    }

    required public init?(coder: NSCoder) {
        preconditionFailure()
    }

    public func update(_ content: Content) {
        if self.content == content {
            return
        }
        self.content = content
        self.rebuild(isAnimated: true)
    }

    override public func layoutSubviews() {
        super.layoutSubviews()

        if self.laidOutSize != self.bounds.size {
            self.rebuild(isAnimated: false)
        }
    }

    override public func didMoveToWindow() {
        super.didMoveToWindow()

        // A layer out of the window loses its animations.
        if self.window != nil {
            self.rebuild(isAnimated: false)
        }
    }

    private func rebuild(isAnimated: Bool) {
        let size = self.bounds.size
        self.laidOutSize = size

        let previous = self.sceneLayer
        self.sceneLayer = nil
        if let previous {
            if isAnimated {
                CATransaction.begin()
                CATransaction.setCompletionBlock {
                    previous.removeFromSuperlayer()
                }
                previous.opacity = 0.0
                previous.add(RealGramSeasonView.fade(from: 1.0, to: 0.0), forKey: "opacity")
                CATransaction.commit()
            } else {
                previous.removeFromSuperlayer()
            }
        }

        guard let season = self.content.season, size.width > 1.0, size.height > 1.0, self.window != nil else {
            return
        }
        let scene = CALayer()
        scene.frame = CGRect(origin: CGPoint(), size: size)
        if self.content.hasBranches {
            self.addBranches(season: season, to: scene, size: size)
        }
        if self.content.isFalling {
            self.addPieces(season: season, to: scene, size: size)
        }
        self.layer.addSublayer(scene)
        self.sceneLayer = scene
        if isAnimated {
            scene.add(RealGramSeasonView.fade(from: 0.0, to: 1.0), forKey: "opacity")
        }
    }

    private static func fade(from: Double, to: Double) -> CABasicAnimation {
        let animation = CABasicAnimation(keyPath: "opacity")
        animation.fromValue = from
        animation.toValue = to
        animation.duration = 0.5
        animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        return animation
    }

    /// Goes on for as long as the layer is there, the time in the background included.
    private static func endless(_ animation: CAAnimation, duration: Double, begin: Double) {
        animation.duration = duration
        animation.beginTime = begin
        animation.repeatCount = .infinity
        animation.isRemovedOnCompletion = false
        // Slow things: 120 frames a second would only cost battery.
        animation.preferredFrameRateRange = CAFrameRateRange(minimum: 30.0, maximum: 60.0, preferred: 60.0)
    }

    // MARK: Branches

    private func addBranches(season: RealGramSeason, to scene: CALayer, size: CGSize) {
        let scale: CGFloat = min(size.width, size.height) > 600.0 ? 1.5 : 1.0
        if let corner = season.cornerBranch {
            self.addBranch(corner, to: scene, at: CGPoint(x: size.width + 2.0, y: -1.0), root: CGPoint(x: 1.0, y: 0.0), scale: scale, isMirrored: false, swing: 0.012, period: 5.2)
            self.addBranch(corner, to: scene, at: CGPoint(x: -2.0, y: -1.0), root: CGPoint(x: 1.0, y: 0.0), scale: scale * 0.8, isMirrored: true, swing: 0.014, period: 4.6)
        }
        // On a phone on its side the edges are too short for them.
        if size.height > 560.0, let side = season.sideBranch {
            let height = side.size.height * scale
            self.addBranch(side, to: scene, at: CGPoint(x: -2.0, y: size.height * 0.50 + height), root: CGPoint(x: 1.0, y: 1.0), scale: scale, isMirrored: true, swing: 0.018, period: 5.8)
            self.addBranch(side, to: scene, at: CGPoint(x: size.width + 2.0, y: size.height * 0.64 + height), root: CGPoint(x: 1.0, y: 1.0), scale: scale, isMirrored: false, swing: 0.018, period: 4.9)
        }
    }

    /// `root`: where on its picture the branch grows from, put at `position`; the branch swings about it.
    private func addBranch(_ image: UIImage, to scene: CALayer, at position: CGPoint, root: CGPoint, scale: CGFloat, isMirrored: Bool, swing: Double, period: Double) {
        let holder = CALayer()
        holder.position = position
        holder.transform = CATransform3DMakeScale(isMirrored ? -scale : scale, scale, 1.0)
        let branch = CALayer()
        branch.contents = image.cgImage
        branch.contentsScale = image.scale
        branch.bounds = CGRect(origin: CGPoint(), size: image.size)
        branch.anchorPoint = root
        branch.position = CGPoint()
        holder.addSublayer(branch)
        scene.addSublayer(holder)
        if self.content.isMoving {
            let animation = CABasicAnimation(keyPath: "transform.rotation.z")
            animation.fromValue = -swing
            animation.toValue = swing
            animation.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            animation.autoreverses = true
            RealGramSeasonView.endless(animation, duration: period, begin: CACurrentMediaTime() - Double.random(in: 0.0 ..< period * 2.0))
            branch.add(animation, forKey: "swing")
        }
    }

    // MARK: Falling

    private func addPieces(season: RealGramSeason, to scene: CALayer, size: CGSize) {
        let images = season.pieces
        if images.isEmpty {
            return
        }
        // As dense on a bigger screen, within reason.
        let area = Double(size.width * size.height) / (393.0 * 852.0)
        let count = Int(Double(season.pieceCount) * max(0.6, min(2.2, area)))
        for index in 0 ..< count {
            self.addPiece(images[index % images.count], season: season, to: scene, size: size)
        }
        if let dot = season.dot {
            scene.addSublayer(self.snow(dot, size: size, density: max(0.6, min(2.2, area))))
        }
    }

    private func addPiece(_ image: UIImage, season: RealGramSeason, to scene: CALayer, size: CGSize) {
        // Nearer ones are bigger and fall faster.
        let nearness = Double.random(in: 0.0 ... 1.0)
        let scale = CGFloat(0.55 + 0.5 * nearness)
        let pieceSize = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let times = season.fallTime
        let duration = times.upperBound - (times.upperBound - times.lowerBound) * nearness

        let holder = CALayer()
        holder.bounds = CGRect(origin: CGPoint(), size: pieceSize)
        holder.position = CGPoint(x: -100.0, y: -100.0)
        holder.opacity = Float(0.7 + 0.3 * nearness)
        let piece = CALayer()
        piece.contents = image.cgImage
        piece.contentsScale = image.scale
        piece.frame = holder.bounds
        holder.addSublayer(piece)
        scene.addSublayer(holder)

        // Already in the air at the start, each at its own height.
        let begin = CACurrentMediaTime() - Double.random(in: 0.0 ..< duration)
        let margin = Double(max(pieceSize.width, pieceSize.height))

        let fall = CABasicAnimation(keyPath: "position.y")
        fall.fromValue = -margin
        fall.toValue = Double(size.height) + margin
        RealGramSeasonView.endless(fall, duration: duration, begin: begin)
        holder.add(fall, forKey: "fall")

        // Each time it falls in another place.
        let width = Double(size.width)
        let passes = 6
        let place = CAKeyframeAnimation(keyPath: "position.x")
        place.values = (0 ..< passes).map { _ in Double.random(in: -0.15 * width ... 0.95 * width) }
        place.keyTimes = (0 ... passes).map { NSNumber(value: Double($0) / Double(passes)) }
        place.calculationMode = .discrete
        RealGramSeasonView.endless(place, duration: duration * Double(passes), begin: begin)
        holder.add(place, forKey: "place")

        let drift = CABasicAnimation(keyPath: "position.x")
        drift.fromValue = 0.0
        drift.toValue = Double.random(in: 0.08 ... 0.28) * width
        drift.isAdditive = true
        RealGramSeasonView.endless(drift, duration: duration, begin: begin)
        holder.add(drift, forKey: "drift")

        let swayTime = Double.random(in: 2.2 ... 3.8)
        let swayWidth = Double.random(in: 10.0 ... 24.0)
        let sway = CABasicAnimation(keyPath: "position.x")
        sway.fromValue = -swayWidth
        sway.toValue = swayWidth
        sway.isAdditive = true
        sway.autoreverses = true
        sway.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        RealGramSeasonView.endless(sway, duration: swayTime, begin: begin)
        holder.add(sway, forKey: "sway")

        let turn = CABasicAnimation(keyPath: "transform.rotation.z")
        let start = Double.random(in: 0.0 ..< 2.0 * Double.pi)
        turn.fromValue = start
        turn.toValue = start + (Bool.random() ? 2.0 : -2.0) * Double.pi
        RealGramSeasonView.endless(turn, duration: Double.random(in: 9.0 ... 18.0), begin: begin)
        holder.add(turn, forKey: "turn")

        if season.tumbles {
            let tumble = CABasicAnimation(keyPath: "transform.rotation.x")
            tumble.fromValue = 0.0
            tumble.toValue = 2.0 * Double.pi
            RealGramSeasonView.endless(tumble, duration: Double.random(in: 4.0 ... 8.0), begin: begin)
            piece.add(tumble, forKey: "tumble")
        }
    }

    private func snow(_ image: UIImage, size: CGSize, density: Double) -> CAEmitterLayer {
        let emitter = CAEmitterLayer()
        emitter.frame = CGRect(origin: CGPoint(), size: size)
        emitter.emitterShape = .line
        emitter.emitterPosition = CGPoint(x: size.width / 2.0, y: -8.0)
        emitter.emitterSize = CGSize(width: size.width * 1.2, height: 0.0)
        let cell = CAEmitterCell()
        cell.contents = image.cgImage
        cell.contentsScale = image.scale
        cell.birthRate = Float(3.6 * density)
        cell.velocity = 52.0
        cell.velocityRange = 22.0
        // Until the slowest has reached the bottom.
        cell.lifetime = Float((size.height + 20.0) / 30.0)
        // A line sends its cells to its upper side; half a turn is down.
        cell.emissionLongitude = CGFloat.pi
        cell.emissionRange = CGFloat.pi / 14.0
        cell.scale = 0.6
        cell.scaleRange = 0.35
        cell.alphaRange = 0.3
        emitter.emitterCells = [cell]
        emitter.beginTime = CACurrentMediaTime()
        return emitter
    }
}
