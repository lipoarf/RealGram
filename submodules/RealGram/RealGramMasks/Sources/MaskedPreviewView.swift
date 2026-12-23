import AVFoundation
import Camera
import CoreMedia
import UIKit

/// Shows the camera's picture with the mask on, over the camera's own preview: the middle square of each frame, the way a
/// round video keeps it. Comes in with its first frame.
public final class MaskedPreviewView: UIView {
    private var displayLayer = AVSampleBufferDisplayLayer()
    private var formatDescription: CMVideoFormatDescription?
    private var shownOrientation: (turns: Int, isMirrored: Bool)?
    public private(set) var isShown = false

    override public init(frame: CGRect) {
        super.init(frame: frame)

        self.isUserInteractionEnabled = false
        self.clipsToBounds = true
        self.alpha = 0.0
        self.addDisplayLayer()
    }

    required init?(coder: NSCoder) {
        preconditionFailure()
    }

    private func addDisplayLayer() {
        self.displayLayer.videoGravity = .resizeAspectFill
        self.layer.addSublayer(self.displayLayer)
        self.layoutDisplayLayer()
    }

    private func layoutDisplayLayer() {
        self.displayLayer.bounds = CGRect(origin: CGPoint(), size: self.bounds.size)
        self.displayLayer.position = CGPoint(x: self.bounds.midX, y: self.bounds.midY)
    }

    override public func layoutSubviews() {
        super.layoutSubviews()

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        self.layoutDisplayLayer()
        CATransaction.commit()
    }

    public func show(_ frame: RoundVideoEffects.PreviewFrame) {
        if self.displayLayer.status == .failed {
            self.displayLayer.flush()
        }
        let isMirrored = frame.position == .front
        if self.shownOrientation?.turns != frame.quarterTurns || self.shownOrientation?.isMirrored != isMirrored {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            if self.shownOrientation != nil {
                // The last picture of the other camera stays as it is until the first of this one covers it.
                let previousLayer = self.displayLayer
                self.displayLayer = AVSampleBufferDisplayLayer()
                self.addDisplayLayer()
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.15, execute: {
                    previousLayer.removeFromSuperlayer()
                })
            }
            self.shownOrientation = (frame.quarterTurns, isMirrored)
            let turn = CGAffineTransform(rotationAngle: CGFloat(frame.quarterTurns) * CGFloat.pi / 2.0)
            self.displayLayer.setAffineTransform(isMirrored ? turn.concatenating(CGAffineTransform(scaleX: -1.0, y: 1.0)) : turn)
            CATransaction.commit()
        }

        if self.formatDescription.map({ !CMVideoFormatDescriptionMatchesImageBuffer($0, imageBuffer: frame.pixelBuffer) }) ?? true {
            var formatDescription: CMVideoFormatDescription?
            CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: frame.pixelBuffer, formatDescriptionOut: &formatDescription)
            self.formatDescription = formatDescription
        }
        guard let formatDescription = self.formatDescription else {
            return
        }
        var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()), decodeTimeStamp: .invalid)
        var sampleBuffer: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: frame.pixelBuffer, formatDescription: formatDescription, sampleTiming: &timing, sampleBufferOut: &sampleBuffer)
        guard let sampleBuffer else {
            return
        }
        if let attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, createIfNecessary: true), CFArrayGetCount(attachments) > 0 {
            let dictionary = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
            CFDictionarySetValue(dictionary, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(), Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
        }
        self.displayLayer.enqueue(sampleBuffer)

        if !self.isShown {
            self.isShown = true
            UIView.animate(withDuration: 0.18, delay: 0.04, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
                self.alpha = 1.0
            })
        }
    }

    /// Back to the camera's own preview.
    public func hide(animated: Bool) {
        guard self.isShown else {
            return
        }
        self.isShown = false
        UIView.animate(withDuration: animated ? 0.18 : 0.0, delay: 0.0, options: [.beginFromCurrentState, .allowUserInteraction], animations: {
            self.alpha = 0.0
        }, completion: { [weak self] _ in
            guard let self, !self.isShown else {
                return
            }
            self.displayLayer.flushAndRemoveImage()
            self.shownOrientation = nil
        })
    }
}
