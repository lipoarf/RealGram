import Foundation
import AVFoundation
import Speech
import SwiftSignalKit
import TelegramAudio
import AccountContext

/// The ears and the mouth of the voice conversation: recognizes a phrase until a pause, reads an answer aloud.
/// Speech is recognized on the phone where it can be, else by Apple. Main queue only.
final class RealGramVoiceEngine: NSObject, AVSpeechSynthesizerDelegate {
    enum Problem {
        case noAccess
        case unavailable
    }

    /// What was heard so far.
    var onPartial: ((String) -> Void)?
    /// A whole phrase, after a pause.
    var onPhrase: ((String) -> Void)?
    /// Nothing was said for long, or the listening broke off.
    var onSilence: (() -> Void)?
    var onSpoken: (() -> Void)?
    /// How loud it is, 0 to 1.
    var onLevel: ((Float) -> Void)?
    var onProblem: ((Problem) -> Void)?

    /// A pause this long ends a phrase, in seconds.
    private static let pause: Double = 1.4
    /// This long without a word stops the listening.
    private static let patience: Double = 20.0

    private let context: AccountContext
    private let language: String
    private let recognizer: SFSpeechRecognizer?
    private let engine = AVAudioEngine()
    private let synthesizer = AVSpeechSynthesizer()
    private var sessionDisposable: Disposable?
    private var isSessionActive = false
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var hasTap = false
    private var heard = ""
    private var onDevice: Bool
    /// Callbacks of what was stopped are told by it.
    private var generation = 0
    private var utterance: AVSpeechUtterance?

    init(context: AccountContext, language: String) {
        self.context = context
        self.language = language
        let recognizer = SFSpeechRecognizer(locale: Locale(identifier: language))
        self.recognizer = recognizer
        self.onDevice = recognizer?.supportsOnDeviceRecognition ?? false
        super.init()
        self.synthesizer.delegate = self
    }

    /// Asks for the microphone and the recognition, and takes the audio session; then `completion`.
    func start(completion: @escaping () -> Void) {
        SFSpeechRecognizer.requestAuthorization { [weak self] status in
            AVAudioSession.sharedInstance().requestRecordPermission { granted in
                DispatchQueue.main.async {
                    guard let self else {
                        return
                    }
                    if status != .authorized || !granted {
                        self.onProblem?(.noAccess)
                        return
                    }
                    self.activate(completion: completion)
                }
            }
        }
    }

    private func activate(completion: @escaping () -> Void) {
        if self.isSessionActive {
            completion()
            return
        }
        self.sessionDisposable?.dispose()
        // Not through the ear: this type plays from the loudspeaker unless a headset is on.
        self.sessionDisposable = self.context.sharedContext.mediaManager.audioSession.push(audioSessionType: .record(speaker: false, video: false, withOthers: false), activate: { [weak self] _ in
            DispatchQueue.main.async {
                guard let self else {
                    return
                }
                self.isSessionActive = true
                completion()
            }
        }, deactivate: { [weak self] _ in
            return Signal { subscriber in
                DispatchQueue.main.async {
                    if let self {
                        self.isSessionActive = false
                        self.stop()
                        self.onSilence?()
                    }
                    subscriber.putNext(Void())
                    subscriber.putCompletion()
                }
                return EmptyDisposable
            }
        })
    }

    /// Lets the microphone and the audio session go.
    func finish() {
        self.stop()
        self.sessionDisposable?.dispose()
        self.sessionDisposable = nil
        self.isSessionActive = false
    }

    /// Stops listening and speaking; nothing is reported.
    func stop() {
        self.stopListening()
        self.utterance = nil
        if self.synthesizer.isSpeaking {
            self.synthesizer.stopSpeaking(at: .immediate)
        }
    }

    private func stopListening() {
        self.generation += 1
        if self.engine.isRunning {
            self.engine.stop()
        }
        if self.hasTap {
            self.engine.inputNode.removeTap(onBus: 0)
            self.hasTap = false
        }
        self.request?.endAudio()
        self.request = nil
        self.task?.cancel()
        self.task = nil
    }

    func listen() {
        self.stop()
        guard self.isSessionActive else {
            self.start(completion: { [weak self] in
                self?.listen()
            })
            return
        }
        guard let recognizer = self.recognizer, recognizer.isAvailable else {
            self.onProblem?(.unavailable)
            return
        }
        self.heard = ""
        let generation = self.generation
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = self.onDevice
        self.request = request

        let input = self.engine.inputNode
        let format = input.outputFormat(forBus: 0)
        // Without a microphone (a call has it) the format is empty, and a tap on it would crash.
        guard format.sampleRate > 0.0, format.channelCount > 0 else {
            self.request = nil
            self.onProblem?(.unavailable)
            return
        }
        input.installTap(onBus: 0, bufferSize: 1024, format: format, block: { [weak self] buffer, _ in
            request.append(buffer)
            let level = RealGramVoiceEngine.level(buffer)
            DispatchQueue.main.async {
                if let self, self.generation == generation {
                    self.onLevel?(level)
                }
            }
        })
        self.hasTap = true
        self.engine.prepare()
        do {
            try self.engine.start()
        } catch {
            self.stopListening()
            self.onProblem?(.unavailable)
            return
        }
        self.task = recognizer.recognitionTask(with: request, resultHandler: { [weak self] result, error in
            let text = result?.bestTranscription.formattedString
            let isFinal = result?.isFinal ?? false
            let failed = error != nil
            DispatchQueue.main.async {
                guard let self, self.generation == generation else {
                    return
                }
                self.recognized(text: text, isFinal: isFinal, failed: failed)
            }
        })
        self.wait(RealGramVoiceEngine.patience, generation: generation, text: "")
    }

    private func recognized(text: String?, isFinal: Bool, failed: Bool) {
        if let text, !text.isEmpty, text != self.heard {
            self.heard = text
            self.onPartial?(text)
            self.wait(RealGramVoiceEngine.pause, generation: self.generation, text: text)
        }
        if failed && self.heard.isEmpty && self.onDevice {
            // The language's model may not be on the phone: Apple's servers have it.
            self.onDevice = false
            self.listen()
        } else if failed || isFinal {
            self.endPhrase()
        }
    }

    /// Ends the phrase when nothing is added to `text` for so long.
    private func wait(_ seconds: Double, generation: Int, text: String) {
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: { [weak self] in
            if let self, self.generation == generation, self.heard == text {
                self.endPhrase()
            }
        })
    }

    /// Takes what was said so far as the phrase.
    func endPhrase() {
        let text = self.heard.trimmingCharacters(in: .whitespacesAndNewlines)
        self.heard = ""
        self.stopListening()
        if text.isEmpty {
            self.onSilence?()
        } else {
            self.onPhrase?(text)
        }
    }

    private static func level(_ buffer: AVAudioPCMBuffer) -> Float {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else {
            return 0.0
        }
        var sum: Float = 0.0
        for index in 0 ..< Int(buffer.frameLength) {
            sum += samples[index] * samples[index]
        }
        return min(1.0, (sum / Float(buffer.frameLength)).squareRoot() * 8.0)
    }

    func speak(_ text: String) {
        self.stop()
        let isRussian = text.unicodeScalars.contains(where: { $0.value >= 0x400 && $0.value <= 0x4ff })
        let language = isRussian ? "ru-RU" : (self.language.hasPrefix("ru") ? "en-US" : self.language)
        let utterance = AVSpeechUtterance(string: text)
        let voices = AVSpeechSynthesisVoice.speechVoices().filter { $0.language == language }
        utterance.voice = voices.max(by: { $0.quality.rawValue < $1.quality.rawValue }) ?? AVSpeechSynthesisVoice(language: language)
        self.utterance = utterance
        self.synthesizer.speak(utterance)
    }

    func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        DispatchQueue.main.async { [weak self] in
            // One that was interrupted is no longer the current one.
            if let self, self.utterance === utterance {
                self.utterance = nil
                self.onSpoken?()
            }
        }
    }
}
