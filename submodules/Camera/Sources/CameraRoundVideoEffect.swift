import AVFoundation
import CoreMedia

/// Changes what a round video records, on its way from the camera to the recorder.
///
/// The camera calls it on its media queue only. Pictures may take their time (the recorder waits for them); sound is
/// changed on the spot.
public protocol CameraRoundVideoEffect: AnyObject {
    /// Whether there is anything to do to the pictures now. The camera keeps sending them while some are still on
    /// their way, so none overtakes another.
    var changesVideo: Bool { get }

    /// `completion` gets the picture to record, with the timing of `sampleBuffer`, or nil to leave this one out. It may be
    /// called on any queue, once for every call and in the order of the calls.
    func processVideo(_ sampleBuffer: CMSampleBuffer, position: Camera.Position, orientation: AVCaptureVideoOrientation, completion: @escaping (CMSampleBuffer?) -> Void)

    /// The sound to record instead of `sampleBuffer`.
    func processAudio(_ sampleBuffer: CMSampleBuffer) -> CMSampleBuffer
}

/// A camera whose round videos can be changed while they are recorded.
public protocol CameraRoundVideoEffectSupport: AnyObject {
    func setRoundVideoEffect(_ effect: CameraRoundVideoEffect?)
}
