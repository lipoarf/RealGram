import Foundation
import AVFoundation

/// Keeps RealGram running in the background by playing silence, mixed with other apps' audio. A re-signed build gets
/// no push from Telegram's servers (they push only to Telegram's own apps), so while this plays the app keeps its
/// connection, receives new messages as they come and posts their notifications itself.
///
/// The wakeup manager starts it when the app goes to the background and stops it in the foreground, and while
/// Telegram's own audio (a voice message, a call) holds the session: that audio keeps the app running meanwhile.
public final class RealGramBackgroundKeepAlive {
    private var player: AVAudioPlayer?
    private var interruptionObserver: NSObjectProtocol?

    public var isRunning: Bool {
        return self.player != nil
    }

    public init() {
        self.interruptionObserver = NotificationCenter.default.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main, using: { [weak self] notification in
            guard let self, let player = self.player else {
                return
            }
            guard let rawType = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt, let type = AVAudioSession.InterruptionType(rawValue: rawType) else {
                return
            }
            // Another app's audio or a call paused the silence: carry on once it is over.
            if type == .ended {
                let _ = try? AVAudioSession.sharedInstance().setActive(true)
                player.play()
            }
        })
    }

    deinit {
        if let interruptionObserver = self.interruptionObserver {
            NotificationCenter.default.removeObserver(interruptionObserver)
        }
        self.player?.stop()
    }

    /// Starts the silence; false if the audio session could not be had (then the app sleeps as usual).
    @discardableResult
    public func start() -> Bool {
        if self.player != nil {
            return true
        }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)
            let player = try AVAudioPlayer(data: RealGramBackgroundKeepAlive.silence)
            player.numberOfLoops = -1
            player.volume = 0.0
            player.prepareToPlay()
            if !player.play() {
                return false
            }
            self.player = player
            return true
        } catch {
            return false
        }
    }

    /// Stops the silence. The session is left as it is: Telegram's audio may be taking it over at this moment.
    public func stop() {
        self.player?.stop()
        self.player = nil
    }

    /// One second of silence: a 16-bit mono 8 kHz WAV file.
    private static let silence: Data = {
        let sampleRate: UInt32 = 8000
        let bytesPerSample: UInt16 = 2
        let sampleCount: UInt32 = sampleRate
        let dataSize = sampleCount * UInt32(bytesPerSample)

        var data = Data()
        func append(_ string: String) {
            data.append(contentsOf: Array(string.utf8))
        }
        func append32(_ value: UInt32) {
            var value = value.littleEndian
            withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
        }
        func append16(_ value: UInt16) {
            var value = value.littleEndian
            withUnsafeBytes(of: &value) { data.append(contentsOf: $0) }
        }

        append("RIFF")
        append32(36 + dataSize)
        append("WAVE")
        append("fmt ")
        append32(16)
        append16(1)
        append16(1)
        append32(sampleRate)
        append32(sampleRate * UInt32(bytesPerSample))
        append16(bytesPerSample)
        append16(16)
        append("data")
        append32(dataSize)
        data.append(Data(count: Int(dataSize)))
        return data
    }()
}
