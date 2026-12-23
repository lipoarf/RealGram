import Foundation
import Metal
import RealGramCore
import UIKit

private final class BundleMarker: NSObject {
}

public enum RealGramMaskResources {
    static let bundle: Bundle? = {
        guard let path = Bundle(for: BundleMarker.self).path(forResource: "RealGramMasksBundle", ofType: "bundle") else {
            return nil
        }
        return Bundle(path: path)
    }()

    static func url(_ name: String) -> URL? {
        return self.bundle?.url(forResource: name, withExtension: nil)
    }

    /// The mask's portrait, on nothing. Nil for no mask.
    public static func icon(_ mask: RealGramFaceMask) -> UIImage? {
        guard mask != .none, let url = self.url("mask-\(mask.rawValue)@3x.png"), let data = try? Data(contentsOf: url) else {
            return nil
        }
        return UIImage(data: data, scale: 3.0)
    }
}

extension RealGramFaceMask {
    var shape: MaskShape? {
        return self == .none ? nil : MaskShape(name: self.rawValue, isOpen: self.isHalf)
    }
}
