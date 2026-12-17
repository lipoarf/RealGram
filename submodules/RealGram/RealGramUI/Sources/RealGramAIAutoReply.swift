import Foundation
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import RealGramCore

/// The AI's automatic replies in the private chats the user turned them on for (Profile ▸ More ▸ AI Auto-Reply, or the
/// assistant). New messages come from the account's notification stream, in the foreground and, while RealGram stays
/// alive in the background, there too. Several messages in a row get one answer, after `autoReplyDelay` seconds.
public final class RealGramAIAutoReply {
    public static let shared = RealGramAIAutoReply()

    private struct Key: Hashable {
        let accountPeerId: EnginePeer.Id
        let peerId: EnginePeer.Id
    }

    private var generations: [Key: Int] = [:]
    private var answeredMessageIds: [Key: Int32] = [:]
    private var running: [Key: Disposable] = [:]

    private init() {
    }

    /// New incoming messages of `context`'s account (any chats; the ones without auto-reply are skipped).
    public func handle(context: AccountContext, messages: [EngineMessage]) {
        let accountPeerId = context.account.peerId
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
            self.schedule(context: context, key: Key(accountPeerId: accountPeerId, peerId: message.id.peerId))
        }
    }

    private func schedule(context: AccountContext, key: Key) {
        let generation = (self.generations[key] ?? 0) + 1
        self.generations[key] = generation
        self.running[key]?.dispose()
        self.running[key] = nil

        let delay = Double(max(0, RealGramAISettings.shared.config.autoReplyDelay))
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: { [weak self] in
            guard let self, self.generations[key] == generation else {
                return
            }
            self.answer(context: context, key: key, generation: generation)
        })
    }

    private func answer(context: AccountContext, key: Key, generation: Int) {
        let config = RealGramAISettings.shared.config
        guard config.isReady else {
            return
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let disposable = MetaDisposable()
        self.running[key] = disposable

        let signal = combineLatest(
            context.engine.messages.realGramRecentMessages(peerId: key.peerId, limit: config.contextMessageCount) |> take(1),
            context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: key.accountPeerId)),
            context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: key.peerId))
        )
        |> deliverOnMainQueue
        disposable.set(signal.startStrict(next: { [weak self] messages, accountPeer, chatPeer in
            guard let self, self.generations[key] == generation else {
                return
            }
            // The user answered meanwhile, or this message was answered already: nothing to say.
            guard let last = messages.last, last.flags.contains(.Incoming) else {
                return
            }
            if let answered = self.answeredMessageIds[key], answered >= last.id.id {
                return
            }
            let me = accountPeer.flatMap { $0.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) } ?? "the user"
            let them = chatPeer.flatMap { $0.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) } ?? "the other person"
            let transcript = RealGramAIText.transcript(context: context, messages: messages, presentationData: presentationData)
            var system = """
            You answer Telegram messages for \(me) in their private chat with \(them), from \(me)'s account, while \(me) is away.
            The conversation so far, oldest first ('Me'/'Я' is \(me)):
            \(transcript)
            Write the one next message \(me) sends to \(them): natural, in \(me)'s style and in the language \(them) writes in, answering what is still unanswered.
            Output only the message text: no quotes, no name, no comments. If nothing needs an answer (a goodbye, a thank-you already answered), output an empty line.
            """
            let persona = config.persona.trimmingCharacters(in: .whitespacesAndNewlines)
            if !persona.isEmpty {
                system += "\nThe user's own instructions:\n\(persona)"
            }
            let lastId = last.id.id
            let client = RealGramAIClient(config: config)
            let request = client.complete(messages: [.system(system), .user("Write the reply now.")], maxTokens: 800, completion: { [weak self] result in
                guard let self, self.generations[key] == generation else {
                    return
                }
                self.running[key] = nil
                guard case let .success(message) = result else {
                    return
                }
                var text = RealGramAIClient.cleanText(message.content ?? "")
                if text.hasPrefix("\""), text.hasSuffix("\""), text.count > 1 {
                    text = String(text.dropFirst().dropLast())
                }
                if text.isEmpty {
                    return
                }
                if config.autoReplySignature {
                    text += "\n\n" + RealGramStrings.t(presentationData, "— ответ ИИ-ассистента RealGram", "— an AI assistant's reply (RealGram)")
                }
                self.answeredMessageIds[key] = lastId
                let _ = enqueueMessages(account: context.account, peerId: key.peerId, messages: [.message(text: text, attributes: [], inlineStickers: [:], mediaReference: nil, threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])]).startStandalone()
            })
            disposable.set(ActionDisposable {
                request.cancel()
            })
        }))
    }
}
