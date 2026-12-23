import CoreMedia
import CoreVideo
import Foundation
import Metal
import RealGramFX

/// Puts the chosen mask on the faces in a stream of frames. Frames go in on any one queue and come out in the same
/// order, as many as the phone keeps up with.
final class FaceMaskEngine {
    /// A stream of its own for each camera: their faces have nothing in common.
    struct Stream: Hashable {
        let id: Int
    }

    private struct State {
        var shape: MaskShape?
        var level: Float = 0.0
        var pending: [Stream: Int] = [:]
    }

    private let queue = DispatchQueue(label: "RealGram.Masks", qos: .userInteractive)
    private let renderer: FaceMaskRenderer
    private let lock = NSLock()
    private var state = State()
    private var finders: [Stream: FaceFinder] = [:]
    private var activeShapeName: String?

    init?(device: MTLDevice, library: MTLLibrary, resources: @escaping (String) -> URL?) {
        guard let renderer = FaceMaskRenderer(device: device, library: library, resources: resources) else {
            return nil
        }
        self.renderer = renderer
    }

    var shape: MaskShape? {
        get {
            return self.withState { $0.shape }
        }
        set(value) {
            self.withState { $0.shape = value }
            if let value {
                self.queue.async {
                    self.renderer.prepare(value)
                }
            }
        }
    }

    /// How loud the wearer speaks, 0 to 1: some masks show it.
    var level: Float {
        get {
            return self.withState { $0.level }
        }
        set(value) {
            self.withState { $0.level = value }
        }
    }

    /// A mask is chosen, or frames with one are still on their way (what comes after them must not overtake them).
    var takesFrames: Bool {
        return self.withState { $0.shape != nil || $0.pending.values.contains(where: { $0 > 0 }) }
    }

    /// `completion` gets the frame with the masks on, `frame` itself when there is no face in it, or nil when the phone
    /// is too busy for this frame. It is called on a queue of the engine's. Without `isWorn` the frame only passes through,
    /// in its turn.
    func process(_ frame: CVPixelBuffer, stream: Stream, turn: FrameTurn, focal: Double, time: Double, isWorn: Bool = true, completion: @escaping (CVPixelBuffer?) -> Void) {
        let accepted = self.withState { state -> Bool in
            guard state.pending[stream, default: 0] < 3 else {
                return false
            }
            state.pending[stream, default: 0] += 1
            return true
        }
        guard accepted else {
            completion(nil)
            return
        }
        self.queue.async {
            let (shape, level) = self.withState { ($0.shape, $0.level) }
            var faces: [WornFace] = []
            if let shape, isWorn {
                let finder: FaceFinder
                if let current = self.finders[stream] {
                    finder = current
                } else {
                    finder = FaceFinder()
                    self.finders[stream] = finder
                }
                if self.activeShapeName == nil {
                    // The faces known are those of another moment.
                    self.finders.values.forEach { $0.reset() }
                }
                self.activeShapeName = shape.name
                faces = finder.faces(in: frame, turn: turn, focal: focal, time: time)
            } else if shape == nil {
                self.activeShapeName = nil
            }
            self.renderer.render(frame: frame, turn: turn, shape: shape, faces: faces, level: level, time: time, completion: { output in
                completion(output ?? frame)
                self.withState { $0.pending[stream, default: 1] -= 1 }
            })
        }
    }

    private func withState<T>(_ f: (inout State) -> T) -> T {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        return f(&self.state)
    }
}
