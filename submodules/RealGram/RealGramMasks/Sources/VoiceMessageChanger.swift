import Foundation
import RealGramCore
import RealGramFX

extension RealGramVoiceEffect {
    var kind: RGVoiceKind {
        switch self {
        case .none:
            return RGVoiceKindNone
        case .robot:
            return RGVoiceKindRobot
        case .demon:
            return RGVoiceKindDemon
        case .radio:
            return RGVoiceKindRadio
        case .helium:
            return RGVoiceKindHelium
        }
    }
}

/// Changes the voice of a voice message while it is recorded, 16-bit mono. One thread at a time.
///
/// Without a voice chosen the sound only passes through the same short delay, unchanged: choosing one in the middle of a
/// recording then fades over instead of cutting in.
public final class VoiceMessageChanger {
    private let fx: OpaquePointer
    private var voice: RealGramVoiceEffect
    /// Something has been recorded since the start or the last `finish`.
    private var hasInput = false

    public init?(sampleRate: Double, voice: RealGramVoiceEffect) {
        guard let fx = RGVoiceFXCreate(voice.kind, sampleRate) else {
            return nil
        }
        self.fx = fx
        self.voice = voice
    }

    deinit {
        RGVoiceFXDestroy(self.fx)
    }

    public func process(_ samples: UnsafeMutablePointer<Int16>, count: Int, voice: RealGramVoiceEffect) {
        if self.voice != voice {
            self.voice = voice
            RGVoiceFXSetKind(self.fx, voice.kind)
        }
        self.hasInput = true
        RGVoiceFXProcessInt16(self.fx, samples, Int32(count))
    }

    /// What is still to be heard once the microphone is off: the last words, held back by the delay, and an echo dying
    /// away. Empty when nothing was recorded since the last time.
    public func finish() -> [Int16] {
        guard self.hasInput else {
            return []
        }
        self.hasInput = false
        let capacity = Int(RGVoiceFXMaxTail(self.fx))
        return [Int16](unsafeUninitializedCapacity: capacity, initializingWith: { buffer, count in
            count = Int(RGVoiceFXFinishInt16(self.fx, buffer.baseAddress, Int32(capacity)))
        })
    }
}
