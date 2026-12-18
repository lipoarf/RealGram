import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext

/// How the AI listens to voice and round video messages: as their transcription, kept on the message
/// (`AudioTranscriptionMessageAttribute`, the same the chat shows under it). The transcribing itself lives in the app's
/// main module (`realGramTranscribeVoice`), which this module cannot depend on; it is set at launch.
public enum RealGramAIVoice {
    /// Transcribes a message and stores the text on it; whether there is a text now.
    public static var transcriber: ((AccountContext, EngineMessage) -> Signal<Bool, NoError>)?

    /// Messages that could not be transcribed, so each is tried once a launch. Main queue.
    private static var failed = Set<EngineMessage.Id>()

    private static func file(_ message: EngineMessage) -> TelegramMediaFile? {
        for media in message.media {
            if let file = media as? TelegramMediaFile, file.isVoice || file.isInstantVideo {
                return file
            }
        }
        return nil
    }

    /// What was said in a voice or round video message; nil when it is not transcribed.
    private static func spokenText(_ message: EngineMessage) -> String? {
        for attribute in message.attributes {
            if let attribute = attribute as? AudioTranscriptionMessageAttribute, !attribute.isPending, attribute.error == nil {
                let text = attribute.text.trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty ? nil : text
            }
        }
        return nil
    }

    private static func needsListening(_ message: EngineMessage) -> Bool {
        return message.id.namespace == Namespaces.Message.Cloud && RealGramAIVoice.file(message) != nil && RealGramAIVoice.spokenText(message) == nil && !RealGramAIVoice.failed.contains(message.id)
    }

    /// Such a message as the AI reads it: '(voice message 0:12) words', or that it was not heard; nil for any other.
    static func description(_ message: EngineMessage) -> String? {
        guard let file = RealGramAIVoice.file(message) else {
            return nil
        }
        var seconds = 0
        for attribute in file.attributes {
            switch attribute {
            case let .Audio(_, duration, _, _, _):
                seconds = Int(duration)
            case let .Video(duration, _, _, _, _, _):
                seconds = Int(duration)
            default:
                break
            }
        }
        let kind = file.isVoice ? "voice message" : "round video message"
        let length = String(format: "%d:%02d", seconds / 60, seconds % 60)
        guard let text = RealGramAIVoice.spokenText(message) else {
            return "(\(kind) \(length), not heard)"
        }
        return "(\(kind) \(length)) \(text)"
    }

    /// Whether `listen` would have something to do.
    static func hasUnheard(_ messages: [EngineMessage]) -> Bool {
        return messages.suffix(20).contains(where: { RealGramAIVoice.needsListening($0) })
    }

    /// `messages` (oldest first) with the newest `limit` unheard ones of the last 20 transcribed; after `wait` seconds
    /// as far as it got, the rest going on for the next time. At once when there is nothing to listen to.
    static func listen(context: AccountContext, messages: [EngineMessage], limit: Int, wait: Double) -> Signal<[EngineMessage], NoError> {
        return Signal<[EngineMessage], NoError> { subscriber in
            let targets = Array(messages.suffix(20).filter { RealGramAIVoice.needsListening($0) }.suffix(limit))
            guard let transcriber = RealGramAIVoice.transcriber, !targets.isEmpty else {
                subscriber.putNext(messages)
                subscriber.putCompletion()
                return EmptyDisposable
            }
            let heard = combineLatest(targets.map { message -> Signal<Bool?, NoError> in
                return transcriber(context, message)
                |> take(1)
                |> map { value -> Bool? in
                    return value
                }
                |> timeout(wait, queue: Queue.mainQueue(), alternate: .single(nil))
            })
            return (heard
            |> take(1)
            |> deliverOnMainQueue
            |> mapToSignal { results -> Signal<[EngineMessage.Id: EngineMessage], NoError> in
                for (message, result) in zip(targets, results) {
                    if result == false {
                        RealGramAIVoice.failed.insert(message.id)
                    }
                }
                return context.engine.data.get(TelegramEngine.EngineData.Item.Messages.Messages(ids: Set(targets.map { $0.id })))
            }
            |> take(1)).startStrict(next: { updated in
                subscriber.putNext(messages.map { updated[$0.id] ?? $0 })
                subscriber.putCompletion()
            })
        }
        |> runOn(Queue.mainQueue())
    }
}
