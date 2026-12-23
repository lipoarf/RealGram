import AVFoundation
import Camera
import CoreMedia
import CoreVideo
import Foundation
import Metal
import RealGramCore
import RealGramFX

/// The mask and the voice of a round video: set them on the main queue at any time, the recording follows from the next
/// frame on.
public final class RoundVideoEffects: CameraRoundVideoEffect {
    /// A frame with its mask on, to show instead of the camera's own preview.
    public struct PreviewFrame {
        public let pixelBuffer: CVPixelBuffer
        public let position: Camera.Position
        /// How many times it is to be turned clockwise to stand upright; the front camera's is then to be mirrored.
        public let quarterTurns: Int
    }

    private struct State {
        var mask: RealGramFaceMask = .none
        var voice: RealGramVoiceEffect = .none
        var engine: FaceMaskEngine?
        var isLoadingEngine = false
        var activePosition: Camera.Position = .front
        var previousPosition: Camera.Position?
        var switchedAt: Double = 0.0
    }

    private let lock = NSLock()
    private var state = State()
    private let loadingQueue = DispatchQueue(label: "RealGram.Masks.Loading", qos: .userInitiated)

    /// Called on the main queue.
    public var onPreviewFrame: ((PreviewFrame) -> Void)?

    // On the camera's media queue.
    private var voices: VoiceChannels?
    private var level: Float = 0.0
    // On the engine's.
    private var formatDescription: CMVideoFormatDescription?

    public init() {
    }

    public var mask: RealGramFaceMask {
        get {
            return self.withState { $0.mask }
        }
        set(value) {
            let (engine, loads) = self.withState { state -> (FaceMaskEngine?, Bool) in
                state.mask = value
                let loads = value != .none && state.engine == nil && !state.isLoadingEngine
                if loads {
                    state.isLoadingEngine = true
                }
                return (state.engine, loads)
            }
            if let engine {
                engine.shape = value.shape
            } else if loads {
                self.loadEngine()
            }
        }
    }

    public var voice: RealGramVoiceEffect {
        get {
            return self.withState { $0.voice }
        }
        set(value) {
            self.withState { $0.voice = value }
        }
    }

    /// The camera that is being recorded: with two running, only its frames get a mask (and for a moment those of the one
    /// before, which the picture still fades from).
    public var activePosition: Camera.Position {
        get {
            return self.withState { $0.activePosition }
        }
        set(value) {
            self.withState { state in
                if state.activePosition != value {
                    state.previousPosition = state.activePosition
                    state.switchedAt = ProcessInfo.processInfo.systemUptime
                    state.activePosition = value
                }
            }
        }
    }

    private func withState<T>(_ f: (inout State) -> T) -> T {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        return f(&self.state)
    }

    private func loadEngine() {
        self.loadingQueue.async { [weak self] in
            var engine: FaceMaskEngine?
            if let device = MTLCreateSystemDefaultDevice(), let bundle = RealGramMaskResources.bundle, let library = try? device.makeDefaultLibrary(bundle: bundle) {
                engine = FaceMaskEngine(device: device, library: library, resources: { RealGramMaskResources.url($0) })
            }
            guard let self else {
                return
            }
            // The mask may have been changed while the engine was loading.
            let mask = self.withState { state -> RealGramFaceMask in
                state.engine = engine
                state.isLoadingEngine = false
                return state.mask
            }
            engine?.shape = mask.shape
        }
    }

    // MARK: Pictures

    public var changesVideo: Bool {
        return self.isMaskComing || self.withState { $0.engine }?.takesFrames == true
    }

    /// A mask is chosen and not ready yet.
    private var isMaskComing: Bool {
        return self.withState { $0.isLoadingEngine && $0.mask != .none }
    }

    public func processVideo(_ sampleBuffer: CMSampleBuffer, position: Camera.Position, orientation: AVCaptureVideoOrientation, completion: @escaping (CMSampleBuffer?) -> Void) {
        guard let engine = self.withState({ $0.engine }), let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            // Whoever starts with a mask on does not want to be seen without it, not even for the first pictures.
            completion(self.isMaskComing ? nil : sampleBuffer)
            return
        }
        let isWorn = self.withState { state -> Bool in
            if position == state.activePosition {
                return true
            }
            return position == state.previousPosition && ProcessInfo.processInfo.systemUptime - state.switchedAt < 1.0
        }
        let quarters = RoundVideoEffects.quarterTurns(position: position, orientation: orientation)
        // What a phone's cameras see of a round video's frame: about 65 degrees along its longer side.
        let focal = Double(max(CVPixelBufferGetWidth(pixelBuffer), CVPixelBufferGetHeight(pixelBuffer))) * 0.78
        engine.process(
            pixelBuffer,
            stream: FaceMaskEngine.Stream(id: position == .front ? 1 : 0),
            turn: FrameTurn(quarters: quarters),
            focal: focal,
            time: CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds,
            isWorn: isWorn,
            completion: { [weak self] result in
                guard let self, let result else {
                    completion(nil)
                    return
                }
                if isWorn {
                    let frame = PreviewFrame(pixelBuffer: result, position: position, quarterTurns: quarters)
                    DispatchQueue.main.async { [weak self] in
                        self?.onPreviewFrame?(frame)
                    }
                }
                completion(result === pixelBuffer ? sampleBuffer : self.sampleBuffer(result, timing: sampleBuffer))
            }
        )
    }

    /// The turns `RoundVideoFrameProcessor` gives a frame.
    private static func quarterTurns(position: Camera.Position, orientation: AVCaptureVideoOrientation) -> Int {
        switch orientation {
        case .landscapeLeft:
            return position == .front ? 0 : 2
        case .landscapeRight:
            return position == .front ? 2 : 0
        case .portraitUpsideDown:
            return 3
        default:
            return 1
        }
    }

    private func sampleBuffer(_ pixelBuffer: CVPixelBuffer, timing source: CMSampleBuffer) -> CMSampleBuffer? {
        var timing = CMSampleTimingInfo()
        guard CMSampleBufferGetSampleTimingInfo(source, at: 0, timingInfoOut: &timing) == noErr else {
            return nil
        }
        if self.formatDescription.map({ !CMVideoFormatDescriptionMatchesImageBuffer($0, imageBuffer: pixelBuffer) }) ?? true {
            var formatDescription: CMVideoFormatDescription?
            CMVideoFormatDescriptionCreateForImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer, formatDescriptionOut: &formatDescription)
            self.formatDescription = formatDescription
        }
        guard let formatDescription = self.formatDescription else {
            return nil
        }
        var result: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: kCFAllocatorDefault, imageBuffer: pixelBuffer, formatDescription: formatDescription, sampleTiming: &timing, sampleBufferOut: &result)
        return result
    }

    // MARK: Sound

    public func processAudio(_ sampleBuffer: CMSampleBuffer) -> CMSampleBuffer {
        guard let formatDescription = CMSampleBufferGetFormatDescription(sampleBuffer),
              let format = CMAudioFormatDescriptionGetStreamBasicDescription(formatDescription)?.pointee else {
            return sampleBuffer
        }
        let (voice, engine) = self.withState { ($0.voice, $0.engine) }
        if self.voices?.matches(format) != true {
            self.voices = VoiceChannels(format: format, kind: voice.kind)
        }
        guard let voices = self.voices else {
            return sampleBuffer
        }
        voices.setKind(voice.kind)
        // Always through the same delay, a voice chosen or not: choosing one then only fades from one to the other.
        guard let result = voices.process(sampleBuffer, formatDescription: formatDescription) else {
            return sampleBuffer
        }
        if let engine, engine.takesFrames {
            let loudness = min(1.0, max(0.0, (20.0 * log10(max(voices.lastRootMeanSquare, 0.00001)) + 46.0) / 34.0))
            self.level += (loudness - self.level) * (loudness > self.level ? 0.7 : 0.25)
            engine.level = self.level
        }
        return result
    }
}

/// A voice changer for each channel of linear PCM, 16-bit or float, interleaved.
private final class VoiceChannels {
    private let format: AudioStreamBasicDescription
    private let channels: [OpaquePointer]
    private let isFloat: Bool
    private var kind: RGVoiceKind
    private(set) var lastRootMeanSquare: Float = 0.0

    init?(format: AudioStreamBasicDescription, kind: RGVoiceKind) {
        let isFloat = format.mFormatFlags & kAudioFormatFlagIsFloat != 0 && format.mBitsPerChannel == 32
        let isInteger = format.mFormatFlags & kAudioFormatFlagIsSignedInteger != 0 && format.mBitsPerChannel == 16
        let channelCount = Int(format.mChannelsPerFrame)
        guard format.mFormatID == kAudioFormatLinearPCM,
              format.mFormatFlags & kAudioFormatFlagIsBigEndian == 0,
              isFloat || isInteger,
              channelCount >= 1, channelCount <= 2,
              channelCount == 1 || format.mFormatFlags & kAudioFormatFlagIsNonInterleaved == 0,
              format.mBytesPerFrame == UInt32(channelCount) * (isFloat ? 4 : 2),
              format.mSampleRate >= 8000.0 else {
            return nil
        }
        var channels: [OpaquePointer] = []
        for _ in 0 ..< channelCount {
            if let channel = RGVoiceFXCreate(kind, format.mSampleRate) {
                channels.append(channel)
            }
        }
        guard channels.count == channelCount else {
            channels.forEach { RGVoiceFXDestroy($0) }
            return nil
        }
        self.format = format
        self.channels = channels
        self.isFloat = isFloat
        self.kind = kind
    }

    deinit {
        self.channels.forEach { RGVoiceFXDestroy($0) }
    }

    func matches(_ format: AudioStreamBasicDescription) -> Bool {
        return format.mSampleRate == self.format.mSampleRate
            && format.mChannelsPerFrame == self.format.mChannelsPerFrame
            && format.mFormatFlags == self.format.mFormatFlags
            && format.mBitsPerChannel == self.format.mBitsPerChannel
            && format.mFormatID == self.format.mFormatID
    }

    func setKind(_ kind: RGVoiceKind) {
        if self.kind != kind {
            self.kind = kind
            self.channels.forEach { RGVoiceFXSetKind($0, kind) }
        }
    }

    /// The same number of samples, `RGVoiceFXLatency` later: the time of the result says so.
    func process(_ sampleBuffer: CMSampleBuffer, formatDescription: CMAudioFormatDescription) -> CMSampleBuffer? {
        let frameCount = CMSampleBufferGetNumSamples(sampleBuffer)
        let length = frameCount * Int(self.format.mBytesPerFrame)
        guard frameCount > 0, let source = CMSampleBufferGetDataBuffer(sampleBuffer), CMBlockBufferGetDataLength(source) >= length else {
            return nil
        }
        var blockBuffer: CMBlockBuffer?
        guard CMBlockBufferCreateWithMemoryBlock(
            allocator: kCFAllocatorDefault,
            memoryBlock: nil,
            blockLength: length,
            blockAllocator: kCFAllocatorDefault,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: length,
            flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &blockBuffer
        ) == kCMBlockBufferNoErr, let blockBuffer else {
            return nil
        }
        var data: UnsafeMutablePointer<CChar>?
        guard CMBlockBufferGetDataPointer(blockBuffer, atOffset: 0, lengthAtOffsetOut: nil, totalLengthOut: nil, dataPointerOut: &data) == kCMBlockBufferNoErr, let data,
              CMBlockBufferCopyDataBytes(source, atOffset: 0, dataLength: length, destination: data) == kCMBlockBufferNoErr else {
            return nil
        }
        let raw = UnsafeMutableRawPointer(data)
        if self.isFloat {
            self.process(raw.bindMemory(to: Float.self, capacity: length / 4), frameCount: frameCount, scale: 1.0, run: RGVoiceFXProcess)
        } else {
            self.process(raw.bindMemory(to: Int16.self, capacity: length / 2), frameCount: frameCount, scale: 1.0 / 32768.0, run: RGVoiceFXProcessInt16)
        }

        let latency = CMTime(value: CMTimeValue(RGVoiceFXLatency(self.channels[0])), timescale: CMTimeScale(self.format.mSampleRate))
        var result: CMSampleBuffer?
        guard CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault,
            dataBuffer: blockBuffer,
            formatDescription: formatDescription,
            sampleCount: frameCount,
            presentationTimeStamp: CMSampleBufferGetPresentationTimeStamp(sampleBuffer) - latency,
            packetDescriptions: nil,
            sampleBufferOut: &result
        ) == noErr else {
            return nil
        }
        return result
    }

    private func process<Sample: VoiceSample>(_ samples: UnsafeMutablePointer<Sample>, frameCount: Int, scale: Float, run: (OpaquePointer?, UnsafeMutablePointer<Sample>?, Int32) -> Void) {
        // Every fourth sample tells how loud it is.
        var sum: Float = 0.0
        let step = 4 * self.channels.count
        for index in stride(from: 0, to: frameCount * self.channels.count, by: step) {
            let value = samples[index].value * scale
            sum += value * value
        }
        self.lastRootMeanSquare = (sum / Float(max(1, frameCount / 4))).squareRoot()

        if self.channels.count == 1 {
            run(self.channels[0], samples, Int32(frameCount))
            return
        }
        var channelSamples = [Sample](repeating: samples[0], count: frameCount)
        for (index, channel) in self.channels.enumerated() {
            for i in 0 ..< frameCount {
                channelSamples[i] = samples[i * self.channels.count + index]
            }
            channelSamples.withUnsafeMutableBufferPointer { buffer in
                run(channel, buffer.baseAddress, Int32(frameCount))
            }
            for i in 0 ..< frameCount {
                samples[i * self.channels.count + index] = channelSamples[i]
            }
        }
    }
}

private protocol VoiceSample {
    var value: Float { get }
}

extension Float: VoiceSample {
    fileprivate var value: Float {
        return self
    }
}

extension Int16: VoiceSample {
    fileprivate var value: Float {
        return Float(self)
    }
}
