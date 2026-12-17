import Foundation
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import RealGramCore

/// One message the AI decided to send: its text and, when it answers a particular earlier message, that message.
struct RealGramAIReplyPart: Equatable {
    var text: String
    var replyTo: Int32?
}

/// The model's answer as messages: a JSON array of `{"text", "reply_to"}`; anything else is read as plain text, one
/// message per paragraph (at most four).
func realGramParseReplyParts(_ raw: String) -> [RealGramAIReplyPart] {
    let text = RealGramAIClient.cleanText(raw)
    if let start = text.firstIndex(of: "["), let end = text.lastIndex(of: "]"), start < end {
        let json = String(text[start ... end])
        if let data = json.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data), let items = object as? [Any] {
            var parts: [RealGramAIReplyPart] = []
            for item in items {
                if let string = item as? String {
                    let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        parts.append(RealGramAIReplyPart(text: trimmed, replyTo: nil))
                    }
                } else if let dictionary = item as? [String: Any] {
                    let partText = ((dictionary["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if partText.isEmpty {
                        continue
                    }
                    var replyTo: Int32?
                    if let number = dictionary["reply_to"] as? NSNumber {
                        replyTo = number.int32Value
                    } else if let string = dictionary["reply_to"] as? String {
                        replyTo = Int32(string.trimmingCharacters(in: CharacterSet(charactersIn: "# ")))
                    }
                    parts.append(RealGramAIReplyPart(text: partText, replyTo: replyTo))
                }
            }
            return Array(parts.prefix(5))
        }
    }
    var plain = text
    if plain.hasPrefix("\""), plain.hasSuffix("\""), plain.count > 1 {
        plain = String(plain.dropFirst().dropLast())
    }
    let paragraphs = plain.components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    return paragraphs.prefix(4).map { RealGramAIReplyPart(text: $0, replyTo: nil) }
}

/// The AI's automatic replies in the private chats the user turned them on for (Profile ▸ More ▸ AI Auto-Reply, or the
/// assistant), written to pass for the user in a live conversation:
/// - it waits while the other person is still typing, and a few seconds after their last message;
/// - it reads everything they wrote since the user's last message and answers it in one go, in one or several
///   messages, replying to a particular message where that helps;
/// - it "types" each message for a time that fits its length, with the typing status on;
/// - a new message from them while it thinks or types stops it, and it answers again with everything in view.
/// New messages come from the account's notification stream, in the foreground and, while RealGram stays alive in the
/// background, there too.
public final class RealGramAIAutoReply {
    public static let shared = RealGramAIAutoReply()

    private struct Key: Hashable {
        let accountPeerId: EnginePeer.Id
        let peerId: EnginePeer.Id
    }

    private final class ChatState {
        var generation = 0
        let work = MetaDisposable()
        var typingDisposable: Disposable?
        var isOtherTyping = false
        var waitingSince: Double = 0.0
        var isTypingShown = false
    }

    private var chats: [Key: ChatState] = [:]

    private init() {
    }

    /// New incoming messages of `context`'s account (any chats; the ones without auto-reply are skipped).
    public func handle(context: AccountContext, messages: [EngineMessage]) {
        let accountPeerId = context.account.peerId
        var keys = Set<Key>()
        for message in messages {
            guard message.flags.contains(.Incoming), message.id.namespace == Namespaces.Message.Cloud, message.id.peerId.namespace == Namespaces.Peer.CloudUser else {
                continue
            }
            guard let author = message.author, author.id == message.id.peerId else {
                continue
            }
            if case let .user(user) = author, user.botInfo != nil {
                continue
            }
            guard RealGramAISettings.shared.isAutoReplyEnabled(accountPeerId: accountPeerId.toInt64(), peerId: message.id.peerId.toInt64()) else {
                continue
            }
            keys.insert(Key(accountPeerId: accountPeerId, peerId: message.id.peerId))
        }
        for key in keys {
            self.restart(context: context, key: key)
        }
    }

    private func state(context: AccountContext, key: Key) -> ChatState {
        if let state = self.chats[key] {
            return state
        }
        let state = ChatState()
        self.chats[key] = state
        // Whether the other person is typing right now: the AI waits for them to finish, as a person would.
        state.typingDisposable = (context.account.peerInputActivities(peerId: PeerActivitySpace(peerId: key.peerId, category: .global))
        |> map { activities -> Bool in
            return activities.contains(where: { $0.0 == key.peerId })
        }
        |> distinctUntilChanged
        |> deliverOnMainQueue).startStrict(next: { [weak state] isTyping in
            state?.isOtherTyping = isTyping
        })
        return state
    }

    /// A new message: whatever was under way stops (an unsent part is never sent), and the wait starts again.
    private func restart(context: AccountContext, key: Key) {
        let state = self.state(context: context, key: key)
        state.generation += 1
        state.work.set(nil)
        self.setTyping(context: context, key: key, state: state, isTyping: false)
        state.waitingSince = CFAbsoluteTimeGetCurrent()
        self.waitForQuiet(context: context, key: key, generation: state.generation)
    }

    /// Waits `autoReplyDelay` seconds after the last message, and on while the other person types (at most 40 s).
    private func waitForQuiet(context: AccountContext, key: Key, generation: Int) {
        let quiet = Double(max(1, min(10, RealGramAISettings.shared.config.autoReplyDelay)))
        DispatchQueue.main.asyncAfter(deadline: .now() + quiet, execute: { [weak self] in
            guard let self, let state = self.chats[key], state.generation == generation else {
                return
            }
            if state.isOtherTyping && CFAbsoluteTimeGetCurrent() - state.waitingSince < 40.0 {
                self.waitForQuiet(context: context, key: key, generation: generation)
                return
            }
            self.answer(context: context, key: key, generation: generation)
        })
    }

    private func setTyping(context: AccountContext, key: Key, state: ChatState, isTyping: Bool) {
        if state.isTypingShown == isTyping {
            return
        }
        state.isTypingShown = isTyping
        context.account.updateLocalInputActivity(peerId: PeerActivitySpace(peerId: key.peerId, category: .global), activity: .typingText, isPresent: isTyping)
    }

    private func answer(context: AccountContext, key: Key, generation: Int) {
        let config = RealGramAISettings.shared.config
        guard config.isReady, let state = self.chats[key] else {
            return
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }

        let signal = combineLatest(
            context.engine.messages.realGramRecentMessages(peerId: key.peerId, limit: min(config.contextMessageCount, 150)) |> take(1),
            context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: key.accountPeerId)),
            context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: key.peerId))
        )
        |> deliverOnMainQueue
        state.work.set(signal.startStrict(next: { [weak self] messages, accountPeer, chatPeer in
            guard let self, let state = self.chats[key], state.generation == generation else {
                return
            }
            // The user answered meanwhile: nothing to say.
            guard let last = messages.last, last.flags.contains(.Incoming) else {
                return
            }
            // What they wrote since the user's last message: the messages to answer.
            var unanswered: [EngineMessage] = []
            for message in messages.reversed() {
                if !message.flags.contains(.Incoming) {
                    break
                }
                unanswered.insert(message, at: 0)
            }
            let unansweredIds = Set(unanswered.map { $0.id.id })
            let knownIds = Set(messages.map { $0.id.id })

            let me = accountPeer.flatMap { $0.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) } ?? "the user"
            let them = chatPeer.flatMap { $0.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) } ?? "the other person"
            let transcript = RealGramAIText.transcript(context: context, messages: messages, presentationData: presentationData)
            let unansweredList = unanswered.map { "#\($0.id.id)" }.joined(separator: ", ")
            var system = """
            You are \(me), chatting on Telegram with \(them) in real time. You are a real person: never say or hint that you are an AI or a bot.
            \(RealGramAIText.now())
            Keep time straight: greet, say goodnight, speak of "today", "tomorrow" or "yesterday" only as fits this moment, and notice when a message is hours or days old.
            \(RealGramAIText.readingRules(userName: me))
            In this chat you are ME. Stay consistent with everything ME already said here (facts, plans, promises, opinions); never contradict it unless the newest messages changed it.
            \(RealGramAIText.generalMemory(context: context))
            The conversation:
            \(transcript)
            \(them) has just written \(unansweredList), which you have not answered yet.
            Answer like a real person in a messenger:
            - Write in \(me)'s own manner, as seen in their messages above: language, length, slang, punctuation, emoji or none, capital letters or not.
            - Several separate things to answer, or a long thought: split it into several short messages, as people do. One message when one is enough. Never more than 4.
            - When \(them) asked several things, or you answer something that is not their last message, set reply_to to the id of the message you answer; otherwise null.
            - Do not repeat what was already said; do not answer what you answered before.
            - If nothing needs an answer (a goodbye already answered, a sticker that needs none), output [].
            Output only a JSON array, nothing else: [{"text": "message", "reply_to": 123 or null}, ...]
            """
            let persona = config.persona.trimmingCharacters(in: .whitespacesAndNewlines)
            if !persona.isEmpty {
                system += "\nYour own instructions (from \(me)):\n\(persona)"
            }

            let client = RealGramAIClient(config: config)
            let request = client.stream(messages: [.system(system), .user("Reply now.")], maxTokens: 900, onContent: { _ in
            }, completion: { [weak self] result in
                guard let self, let state = self.chats[key], state.generation == generation else {
                    return
                }
                guard case let .success(message) = result else {
                    return
                }
                var parts = realGramParseReplyParts(message.content ?? "")
                for i in 0 ..< parts.count {
                    if let replyTo = parts[i].replyTo, !knownIds.contains(replyTo) {
                        parts[i].replyTo = nil
                    }
                    // A reply to the very last message of a single unanswered one is just the next message.
                    if let replyTo = parts[i].replyTo, unansweredIds.count == 1, replyTo == last.id.id {
                        parts[i].replyTo = nil
                    }
                }
                if config.autoReplySignature, !parts.isEmpty {
                    parts[parts.count - 1].text += "\n\n" + RealGramStrings.t(presentationData, "— ответ ИИ-ассистента RealGram", "— an AI assistant's reply (RealGram)")
                }
                self.send(context: context, key: key, generation: generation, parts: parts[...], isFirst: true)
            })
            state.work.set(ActionDisposable {
                request.cancel()
            })
        }))
    }

    /// Sends the parts one by one: "typing" for a time that fits each, a short pause between them. A new message from
    /// the other person stops it (`generation`).
    private func send(context: AccountContext, key: Key, generation: Int, parts: ArraySlice<RealGramAIReplyPart>, isFirst: Bool) {
        guard let state = self.chats[key], state.generation == generation else {
            return
        }
        guard let part = parts.first else {
            self.setTyping(context: context, key: key, state: state, isTyping: false)
            return
        }
        let characters = Double(part.text.count)
        let typingTime = min(7.0, max(1.2, characters * 0.055)) + (isFirst ? Double.random(in: 0.4 ... 1.2) : 0.0)
        self.setTyping(context: context, key: key, state: state, isTyping: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + typingTime, execute: { [weak self] in
            guard let self, let state = self.chats[key], state.generation == generation else {
                return
            }
            var replySubject: EngineMessageReplySubject?
            if let replyTo = part.replyTo {
                replySubject = EngineMessageReplySubject(messageId: EngineMessage.Id(peerId: key.peerId, namespace: Namespaces.Message.Cloud, id: replyTo), quote: nil, innerSubject: nil)
            }
            let _ = enqueueMessages(account: context.account, peerId: key.peerId, messages: [.message(text: part.text, attributes: [], inlineStickers: [:], mediaReference: nil, threadId: nil, replyToMessageId: replySubject, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])]).startStandalone()
            let rest = parts.dropFirst()
            if rest.isEmpty {
                self.setTyping(context: context, key: key, state: state, isTyping: false)
                return
            }
            // A breath between messages, typing stays on.
            DispatchQueue.main.asyncAfter(deadline: .now() + Double.random(in: 0.4 ... 1.0), execute: { [weak self] in
                self?.send(context: context, key: key, generation: generation, parts: rest, isFirst: false)
            })
        })
    }
}
