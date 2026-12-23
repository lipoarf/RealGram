import CoreVideo
import Foundation
import RealGramFX
import Vision

/// A quarter-turned picture made upright: how many times a camera's frame is to be turned clockwise.
struct FrameTurn {
    let quarters: Int

    var visionOrientation: CGImagePropertyOrientation {
        switch self.quarters {
        case 1:
            return .right
        case 2:
            return .down
        case 3:
            return .left
        default:
            return .up
        }
    }

    func uprightSize(width: Int, height: Int) -> (width: Int, height: Int) {
        return self.quarters % 2 == 1 ? (height, width) : (width, height)
    }

    /// Where a place of the upright picture (0 to 1, y down) is in the frame.
    func framePlace(x: Double, y: Double) -> (x: Double, y: Double) {
        switch self.quarters {
        case 1:
            return (y, 1.0 - x)
        case 2:
            return (1.0 - x, 1.0 - y)
        case 3:
            return (1.0 - y, x)
        default:
            return (x, y)
        }
    }
}

/// A face that wears a mask.
struct WornFace {
    let pose: RGFacePose
    /// 0 to 1: a mask comes with the face and leaves a moment after it.
    let visibility: Float
}

/// Finds the faces in a camera's frames and follows them from one to the next.
final class FaceFinder {
    private final class Track {
        let tracker: OpaquePointer
        var pose: RGFacePose
        var seenAt: Double
        var visibility: Double = 0.0
        var frames = 0

        init?(landmarks: inout RGFaceLandmarks, focal: Float, time: Double) {
            guard let tracker = RGFaceTrackerCreate() else {
                return nil
            }
            var pose = RGFacePose()
            guard RGFaceTrackerUpdate(tracker, &landmarks, focal, time, &pose) != 0 else {
                RGFaceTrackerDestroy(tracker)
                return nil
            }
            self.tracker = tracker
            self.pose = pose
            self.seenAt = time
        }

        deinit {
            RGFaceTrackerDestroy(self.tracker)
        }
    }

    fileprivate struct Points {
        let firstEye: [Float]
        let secondEye: [Float]
        let nose: [Float]
        let outerLips: [Float]
        let innerLips: [Float]
        /// To the right of the picture and down, in radians.
        let turn: (yaw: Float, pitch: Float)?
        let centerX: Double
        let centerY: Double
        let size: Double
    }

    private static let maximumFaces = 3
    /// How long a mask stays where the face was last seen, and how long it then takes to go.
    private static let holdTime = 0.35
    private static let fadeTime = 0.22

    private var tracks: [Track] = []
    private var lastTime: Double?
    private var searchDuration = 0.0
    private var framesSinceSearch = 0

    func reset() {
        self.tracks.removeAll()
        self.lastTime = nil
    }

    /// `focal` is in pixels of the frame.
    func faces(in pixelBuffer: CVPixelBuffer, turn: FrameTurn, focal: Double, time: Double) -> [WornFace] {
        var elapsed = 1.0 / 30.0
        if let lastTime = self.lastTime {
            elapsed = time - lastTime
            if elapsed <= 0.0 || elapsed > 1.0 {
                self.reset()
                elapsed = 1.0 / 30.0
            }
        }
        self.lastTime = time

        // A phone that can't look at every frame in time looks at every second one: the tracker guesses the others.
        self.framesSinceSearch += 1
        let skips = self.searchDuration > 0.024 && self.framesSinceSearch < 2 && !self.tracks.isEmpty
        if skips {
            for track in self.tracks where time - track.seenAt < 0.06 {
                RGFaceTrackerPredict(track.tracker, time, &track.pose)
            }
        } else {
            self.framesSinceSearch = 0
            let startedAt = ProcessInfo.processInfo.systemUptime
            let found = self.search(pixelBuffer: pixelBuffer, turn: turn)
            let duration = ProcessInfo.processInfo.systemUptime - startedAt
            self.searchDuration += (duration - self.searchDuration) * 0.15
            self.follow(found, focal: Float(focal), time: time)
        }

        for track in self.tracks {
            track.frames += 1
            if time - track.seenAt < Self.holdTime {
                track.visibility = min(1.0, track.visibility + elapsed / 0.12)
            } else {
                track.visibility -= elapsed / Self.fadeTime
            }
        }
        self.tracks.removeAll(where: { $0.visibility <= 0.0 })
        return self.tracks.map { WornFace(pose: $0.pose, visibility: Float($0.visibility)) }
    }

    private func search(pixelBuffer: CVPixelBuffer, turn: FrameTurn) -> [Points] {
        // The faces first: that is where Vision measures which way they look.
        let boxesRequest = VNDetectFaceRectanglesRequest()
        if VNDetectFaceRectanglesRequest.supportedRevisions.contains(VNDetectFaceRectanglesRequestRevision3) {
            boxesRequest.revision = VNDetectFaceRectanglesRequestRevision3
        }
        let request = VNDetectFaceLandmarksRequest()
        if VNDetectFaceLandmarksRequest.supportedRevisions.contains(VNDetectFaceLandmarksRequestRevision3) {
            request.revision = VNDetectFaceLandmarksRequestRevision3
        }
        #if os(macOS)
        boxesRequest.usesCPUOnly = FaceFinder.usesCPUOnly
        request.usesCPUOnly = FaceFinder.usesCPUOnly
        #endif
        let handler = VNImageRequestHandler(cvPixelBuffer: pixelBuffer, orientation: turn.visionOrientation, options: [:])
        let boxes: [VNFaceObservation]
        do {
            try handler.perform([boxesRequest])
            boxes = Array((boxesRequest.results ?? []).sorted(by: { $0.boundingBox.width * $0.boundingBox.height > $1.boundingBox.width * $1.boundingBox.height }).prefix(Self.maximumFaces))
            if boxes.isEmpty {
                return []
            }
            request.inputFaceObservations = boxes
            try handler.perform([request])
        } catch let error {
            FaceFinder.lastError = "\(error)"
            return []
        }
        let upright = turn.uprightSize(width: CVPixelBufferGetWidth(pixelBuffer), height: CVPixelBufferGetHeight(pixelBuffer))
        let imageSize = CGSize(width: upright.width, height: upright.height)

        var result: [Points] = []
        for observation in request.results ?? [] {
            guard let landmarks = observation.landmarks,
                  let leftEye = landmarks.leftEye,
                  let rightEye = landmarks.rightEye,
                  let nose = landmarks.nose,
                  let outerLips = landmarks.outerLips else {
                continue
            }
            let read: (VNFaceLandmarkRegion2D?) -> [Float] = { region in
                guard let region else {
                    return []
                }
                var values: [Float] = []
                values.reserveCapacity(region.pointCount * 2)
                for point in region.pointsInImage(imageSize: imageSize) {
                    values.append(Float(point.x))
                    values.append(Float(imageSize.height - point.y))
                }
                return values
            }
            let box = observation.boundingBox
            // Only this revision measures the turn; the ones before it round it to an eighth of a circle.
            var turned: (yaw: Float, pitch: Float)?
            let source = boxes.first(where: { $0.uuid == observation.uuid }) ?? boxes.min(by: { abs($0.boundingBox.midX - box.midX) + abs($0.boundingBox.midY - box.midY) < abs($1.boundingBox.midX - box.midX) + abs($1.boundingBox.midY - box.midY) })
            if boxesRequest.revision == VNDetectFaceRectanglesRequestRevision3, let yaw = source?.yaw, let pitch = source?.pitch {
                turned = (yaw.floatValue, pitch.floatValue)
            }
            result.append(Points(
                firstEye: read(leftEye),
                secondEye: read(rightEye),
                nose: read(nose),
                outerLips: read(outerLips),
                innerLips: read(landmarks.innerLips),
                turn: turned,
                centerX: Double(box.midX * imageSize.width),
                centerY: Double((1.0 - box.midY) * imageSize.height),
                size: Double(box.width * imageSize.width)
            ))
        }
        return result
    }

    private func follow(_ found: [Points], focal: Float, time: Double) {
        var free = self.tracks
        for points in found {
            points.withLandmarks { landmarks in
                var nearest: Track?
                var nearestDistance = points.size * 0.75
                for track in free {
                    let dx = Double(track.pose.centerX) - points.centerX
                    let dy = Double(track.pose.centerY) - points.centerY
                    let distance = (dx * dx + dy * dy).squareRoot()
                    if distance < nearestDistance {
                        nearest = track
                        nearestDistance = distance
                    }
                }
                if let nearest {
                    free.removeAll(where: { $0 === nearest })
                    var pose = RGFacePose()
                    if RGFaceTrackerUpdate(nearest.tracker, &landmarks, focal, time, &pose) != 0 {
                        nearest.pose = pose
                        nearest.seenAt = time
                    }
                } else if self.tracks.count < Self.maximumFaces, let track = Track(landmarks: &landmarks, focal: focal, time: time) {
                    self.tracks.append(track)
                }
            }
        }
    }

    /// For the check on a Mac without a neural engine.
    nonisolated(unsafe) static var usesCPUOnly = false
    nonisolated(unsafe) static var lastError: String?
}

private extension FaceFinder.Points {
    func withLandmarks(_ body: (inout RGFaceLandmarks) -> Void) {
        self.firstEye.withUnsafeBufferPointer { firstEye in
            self.secondEye.withUnsafeBufferPointer { secondEye in
                self.nose.withUnsafeBufferPointer { nose in
                    self.outerLips.withUnsafeBufferPointer { outerLips in
                        self.innerLips.withUnsafeBufferPointer { innerLips in
                            var landmarks = RGFaceLandmarks(
                                firstEye: firstEye.baseAddress,
                                firstEyeCount: Int32(firstEye.count / 2),
                                secondEye: secondEye.baseAddress,
                                secondEyeCount: Int32(secondEye.count / 2),
                                nose: nose.baseAddress,
                                noseCount: Int32(nose.count / 2),
                                outerLips: outerLips.baseAddress,
                                outerLipsCount: Int32(outerLips.count / 2),
                                innerLips: innerLips.baseAddress,
                                innerLipsCount: Int32(innerLips.count / 2),
                                yaw: self.turn?.yaw ?? 0.0,
                                pitch: self.turn?.pitch ?? 0.0,
                                knowsTurn: self.turn == nil ? 0 : 1
                            )
                            body(&landmarks)
                        }
                    }
                }
            }
        }
    }
}
