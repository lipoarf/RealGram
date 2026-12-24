import Foundation
import UIKit

private final class BundleMarker: NSObject {
}

/// What a season theme puts over the app.
public enum RealGramSeason: String, CaseIterable {
    /// Cherry branches and falling petals.
    case sakura
    /// Snowy fir branches and falling snow.
    case winter
    /// Branches with coloured leaves and leaves falling.
    case autumn

    private static let bundle: Bundle? = {
        guard let path = Bundle(for: BundleMarker.self).path(forResource: "RealGramSeasonsBundle", ofType: "bundle") else {
            return nil
        }
        return Bundle(path: path)
    }()

    private func image(_ name: String) -> UIImage? {
        guard let url = RealGramSeason.bundle?.url(forResource: "\(self.rawValue)-\(name)@3x.png", withExtension: nil), let data = try? Data(contentsOf: url) else {
            return nil
        }
        return UIImage(data: data, scale: 3.0)
    }

    /// Grows from its picture's top right corner.
    var cornerBranch: UIImage? {
        return self.image("corner")
    }

    /// Grows up from its picture's lower right corner.
    var sideBranch: UIImage? {
        return self.image("side")
    }

    /// What falls, one picture a kind.
    var pieces: [UIImage] {
        return (0 ..< 4).compactMap { self.image("fall-\($0)") }
    }

    /// The small snow between the crystals.
    var dot: UIImage? {
        return self == .winter ? self.image("dot") : nil
    }

    /// Pieces in the air on a phone's screen: few, so that what is under them can be read.
    var pieceCount: Int {
        switch self {
        case .sakura:
            return 18
        case .winter:
            return 12
        case .autumn:
            return 11
        }
    }

    /// How long a piece takes from the top of a phone's screen to the bottom, in seconds.
    var fallTime: ClosedRange<Double> {
        switch self {
        case .sakura:
            return 11.0 ... 18.0
        case .winter:
            return 13.0 ... 21.0
        case .autumn:
            return 10.0 ... 16.0
        }
    }

    /// Petals and leaves turn over as they fall; a snow crystal only turns round.
    var tumbles: Bool {
        return self != .winter
    }
}
