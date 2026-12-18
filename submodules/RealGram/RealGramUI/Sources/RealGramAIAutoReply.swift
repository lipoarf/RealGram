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

/// The auto-reply's decision: the messages to send and, when the conversation needs the user themselves, why.
struct RealGramAIReplyPlan {
    var parts: [RealGramAIReplyPart]
    var handoff: String?
}

/// The auto-reply's answer: `{"messages": [...], "handoff": "…" or null}`, or just the array of messages.
func realGramParseReplyPlan(_ raw: String) -> RealGramAIReplyPlan {
    let text = RealGramAIClient.cleanText(raw)
    if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end, let data = String(text[start ... end]).data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any], object["messages"] != nil || object["handoff"] != nil {
        var parts: [RealGramAIReplyPart] = []
        if let items = object["messages"] as? [Any], let itemsData = try? JSONSerialization.data(withJSONObject: items), let itemsText = String(data: itemsData, encoding: .utf8) {
            parts = realGramParseReplyParts(itemsText)
        }
        var handoff: String?
        if let reason = (object["handoff"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !reason.isEmpty, reason.lowercased() != "null" {
            handoff = reason
        }
        return RealGramAIReplyPlan(parts: parts, handoff: handoff)
    }
    return RealGramAIReplyPlan(parts: realGramParseReplyParts(raw), handoff: nil)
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
/// New messages come from each auto-reply chat's newest message (`watch`), muted chats included, and from the account's
/// notification stream, in the foreground and, while RealGram stays alive in the background, there too.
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
        /// The newest message the auto-reply has seen: each message starts it once, whichever way it came.
        var lastSeenId: Int32 = 0
        /// After a handoff the user answers: the auto-reply keeps out of the chat until then.
        var pausedUntil: Double = 0.0
        /// The user's style in this chat, measured at most once an hour.
        var style: RealGramAIStyle?
        var styleMeasuredAt: Double = 0.0
    }

    /// One account's auto-reply chats, watched for their newest message.
    private final class AccountWatch {
        weak var context: AccountContext?
        var settingsDisposable: RealGramDisposable?
        let messagesDisposable = MetaDisposable()
        var peerIds = Set<EnginePeer.Id>()

        init(context: AccountContext) {
            self.context = context
        }

        func stop() {
            self.settingsDisposable?.dispose()
            self.messagesDisposable.dispose()
        }
    }

    private var chats: [Key: ChatState] = [:]
    private var watches: [EnginePeer.Id: AccountWatch] = [:]
    /// What the auto-reply last did, per account, for AI Settings.
    private var statuses: [EnginePeer.Id: String] = [:]

    /// A message older than this is not answered (one that arrives after a long time offline, or the last message of
    /// a chat whose auto-reply was just turned on).
    private static let freshness: Int32 = 10 * 60

    private init() {
    }

    /// What the auto-reply last did for the account (when, in which chat, and what), if anything since launch.
    public func lastStatus(accountPeerId: Int64) -> String? {
        return self.statuses[EnginePeer.Id(accountPeerId)]
    }

    private func report(context: AccountContext, key: Key, chat: String?, _ russian: String, _ english: String) {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm"
        var text = formatter.string(from: Date())
        if let chat {
            text += " «\(chat)»"
        }
        text += ": " + RealGramStrings.t(presentationData, russian, english)
        self.statuses[key.accountPeerId] = text
    }

    /// Watches the newest message of every chat the account's auto-reply is on for, so a muted chat, whose messages
    /// never reach the notification stream, is answered too. Call it once per account context; a later context of the
    /// same account replaces the earlier one.
    public func watch(context: AccountContext) {
        let accountPeerId = context.account.peerId
        if let existing = self.watches[accountPeerId], existing.context === context {
            return
        }
        self.watches[accountPeerId]?.stop()
        let watch = AccountWatch(context: context)
        self.watches[accountPeerId] = watch
        watch.settingsDisposable = RealGramAISettings.shared.observe { [weak self, weak watch] _ in
            DispatchQueue.main.async {
                self?.updateWatch(watch)
            }
        }
    }

    private func updateWatch(_ watch: AccountWatch?) {
        guard let watch, let context = watch.context else {
            return
        }
        let peerIds = Set(RealGramAISettings.shared.autoReplyPeerIds(accountPeerId: context.account.peerId.toInt64()).map { EnginePeer.Id($0) })
        if peerIds == watch.peerIds {
            return
        }
        watch.peerIds = peerIds
        if peerIds.isEmpty {
            watch.messagesDisposable.set(nil)
            return
        }
        watch.messagesDisposable.set((context.engine.data.subscribe(EngineDataMap(peerIds.map { TelegramEngine.EngineData.Item.Messages.TopMessage(id: $0) }))
        |> deliverOnMainQueue).startStrict(next: { [weak self, weak context] messages in
            guard let self, let context else {
                return
            }
            self.handle(context: context, messages: messages.values.compactMap { $0 })
        }))
    }

    /// New incoming messages of `context`'s account (any chats; the ones without auto-reply are skipped).
    public func handle(context: AccountContext, messages: [EngineMessage]) {
        let accountPeerId = context.account.peerId
        let now = Int32(Date().timeIntervalSince1970)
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
            if now - message.timestamp > RealGramAIAutoReply.freshness {
                continue
            }
            let key = Key(accountPeerId: accountPeerId, peerId: message.id.peerId)
            let state = self.state(context: context, key: key)
            if message.id.id <= state.lastSeenId {
                continue
            }
            state.lastSeenId = message.id.id
            keys.insert(key)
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

    /// The user's style in the chat: measured on up to 300 of their own messages (the server's search), at most once
    /// an hour; the messages at hand meanwhile.
    private func style(context: AccountContext, key: Key, state: ChatState, messages: [EngineMessage]) -> Signal<RealGramAIStyle, NoError> {
        if let style = state.style, CFAbsoluteTimeGetCurrent() - state.styleMeasuredAt < 3600.0 {
            return .single(style)
        }
        let accountPeerId = key.accountPeerId.toInt64()
        let peerId = key.peerId.toInt64()
        return RealGramAIHistory.searchChat(context: context, peerId: key.peerId, query: "", fromId: key.accountPeerId, minDate: nil, maxDate: nil, limit: 200)
        |> deliverOnMainQueue
        |> map { [weak state] own -> RealGramAIStyle in
            // What the auto-reply wrote is not the user's style.
            let handwritten = own.filter { !RealGramAIAutoReplyLog.shared.contains(accountPeerId: accountPeerId, peerId: peerId, text: $0.text) }
            let chatHandwritten = messages.filter { $0.flags.contains(.Incoming) || !RealGramAIAutoReplyLog.shared.contains(accountPeerId: accountPeerId, peerId: peerId, text: $0.text) }
            let style = RealGramAIStyle(messages: chatHandwritten, ownMessages: handwritten)
            state?.style = style
            state?.styleMeasuredAt = CFAbsoluteTimeGetCurrent()
            return style
        }
    }

    private func answer(context: AccountContext, key: Key, generation: Int) {
        let config = RealGramAISettings.shared.config
        guard let state = self.chats[key] else {
            return
        }
        guard config.isReady else {
            self.report(context: context, key: key, chat: nil, "не ответил: ИИ не настроен (ключ API в настройках ИИ)", "did not answer: the AI is not set up (API key in AI Settings)")
            return
        }
        if CFAbsoluteTimeGetCurrent() < state.pausedUntil {
            self.report(context: context, key: key, chat: nil, "не ответил: ждёт вашего ответа после передачи чата", "did not answer: waiting for your own reply after a handoff")
            return
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let accountPeerId = key.accountPeerId.toInt64()
        let peerId = key.peerId.toInt64()

        let messagesSignal = context.engine.messages.realGramRecentMessages(peerId: key.peerId, limit: min(config.contextMessageCount, 100)) |> take(1)
        let signal = combineLatest(
            messagesSignal |> deliverOnMainQueue |> mapToSignal { [weak self, weak state] messages -> Signal<([EngineMessage], RealGramAIStyle), NoError> in
                guard let self, let state else {
                    return .complete()
                }
                return self.style(context: context, key: key, state: state, messages: messages)
                |> map { style in
                    return (messages, style)
                }
            },
            context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: key.accountPeerId)),
            context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: key.peerId))
        )
        |> take(1)
        |> deliverOnMainQueue
        state.work.set(signal.startStrict(next: { [weak self] messagesAndStyle, accountPeer, chatPeer in
            guard let self, let state = self.chats[key], state.generation == generation else {
                return
            }
            let messages = messagesAndStyle.0
            let style = messagesAndStyle.1
            let them = chatPeer.flatMap { $0.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) } ?? "the other person"
            // The user answered meanwhile: nothing to say.
            guard let last = messages.last, last.flags.contains(.Incoming) else {
                self.report(context: context, key: key, chat: them, "не ответил: последнее сообщение уже ваше", "did not answer: the last message is already yours")
                return
            }
            // The user is in this conversation themselves (wrote by hand in the last 5 minutes): keep out of it.
            if let lastOwn = messages.last(where: { !$0.flags.contains(.Incoming) }), Int32(Date().timeIntervalSince1970) - lastOwn.timestamp < 5 * 60, !RealGramAIAutoReplyLog.shared.contains(accountPeerId: accountPeerId, peerId: peerId, text: lastOwn.text) {
                self.report(context: context, key: key, chat: them, "не ответил: вы сами писали в этот чат меньше 5 минут назад", "did not answer: you wrote in this chat yourself less than 5 minutes ago")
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
            let recentOwn = Set(messages.suffix(60).filter { !$0.flags.contains(.Incoming) }.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })

            let me = accountPeer.flatMap { $0.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) } ?? "the user"
            let transcript = RealGramAIText.transcript(context: context, messages: messages, presentationData: presentationData)
            let labels = RealGramAIText.Labels(context: context, messages: messages, presentationData: presentationData)
            let unansweredList = unanswered.map { RealGramAIText.line(context: context, message: $0, presentationData: presentationData, labels: labels) }.joined(separator: "\n")
            var system = """
            You answer Telegram messages for \(me) while they are away, in their name, in the chat with \(them). To \(them) it must read exactly as if \(me) wrote it: never say or hint that an AI or a bot is answering.
            \(RealGramAIText.now())
            \(RealGramAIText.readingRules(userName: me))
            In this chat you are ME. Stay consistent with everything ME already said here (facts, plans, promises, opinions); never contradict it unless the newest messages changed it.
            \(RealGramAIText.generalMemory(context: context))
            The conversation:
            \(transcript)
            \(them)'s new messages, which ME has not answered yet (the same lines as at the end of the conversation; for each reply, see whose message and which text it answers):
            \(unansweredList)

            \(style.prompt(name: me))

            What you may say. You are standing in for a real person, so:
            - You know about \(me) only what this chat, the memory above and \(me)'s own instructions say. Never make up anything about \(me)'s life: no events (a breakup, a party, a trip), no feelings or moods, no state (drunk, ill, tired, sad), no place, no plans, no people. If \(them) asks something you do not know (why, where, with whom, what happened), stay vague the way \(me) would ("да так", "потом расскажу", "долгая история") or ask back; never invent the answer.
            - Never decide for \(me): no confessing or rejecting feelings, no flirting beyond how ME already talks to \(them), no starting or ending a relationship, no jealousy, no agreeing to meet or to a time, no promises, no money, no secrets, no serious apologies or accusations.
            - Understand \(them): read how they feel from their words (sad, tired, glad, worried, proud) and what they are going for, and answer that first, with warmth: care when it is hard, support and encouragement for what they want to achieve, real interest in them. When they need help with studies, homework or work, help briefly and to the point.
            - Keep the conversation alive: never end it yourself, never say ME is going to sleep, busy or leaving. When it would die out, add a natural question about \(them) or what they said, never one already asked.
            - Calm and even, as people text: no drama, no self-pity, no exaggeration, never the same thought or topic over and over (in this answer or as something ME already wrote), no made-up typos, no "ой" corrections, no playing drunk; write only as cleanly or as sloppily as ME's real messages above.
            - Flirting and romance: only as much as ME already does with \(them) in their own messages above, never more, and never a declaration.
            - Fewer messages is better: one when one is enough, at most \(style.maxParts).
            - When \(them) asked several things, or you answer something that is not their last message, set reply_to to the id of the message you answer; otherwise null.
            - If nothing needs an answer (a goodbye already answered, a sticker, "ок", a laugh), send nothing.
            - An invitation to meet, a request for a promise, or a question only \(me) can answer truthfully: answer warmly but without committing or inventing (show interest, say you will sort it out a bit later, ask back), and keep talking.
            Hand the chat back to \(me) (handoff) only when it truly needs \(me) themselves: a declaration or a decision about feelings or the relationship between them, a real quarrel, someone in danger or crisis, money. Ordinary sadness or worry is not a reason: support them. On a handoff send nothing and give the reason. Handoffs are rare: in a normal conversation always answer.
            Output only JSON, nothing else: {"messages": [{"text": "message", "reply_to": 123 or null}, ...], "handoff": null or "why \(me) should answer, in \(me)'s language, one short sentence"}
            """
            let persona = config.persona.trimmingCharacters(in: .whitespacesAndNewlines)
            if !persona.isEmpty {
                system += "\n\(me)'s own instructions (they win over everything above except the rules on making things up, on deciding for \(me), on flirting and on handing off):\n\(persona)"
            }

            let client = RealGramAIClient(config: config)
            let request = client.stream(messages: [.system(system), .user("Decide and answer now.")], maxTokens: 3000, onContent: { _ in
            }, completion: { [weak self] result in
                guard let self, let state = self.chats[key], state.generation == generation else {
                    return
                }
                let message: RealGramAIMessage
                switch result {
                case let .success(value):
                    message = value
                case let .failure(error):
                    self.report(context: context, key: key, chat: them, "ошибка ИИ: \(error.text)", "AI error: \(error.text)")
                    return
                }
                let plan = realGramParseReplyPlan(message.content ?? "")
                var parts: [RealGramAIReplyPart] = []
                var seen = Set<String>()
                for var part in plan.parts {
                    let normalized = part.text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    // Never the same thing twice, nor what ME already wrote.
                    if normalized.isEmpty || recentOwn.contains(normalized) || !seen.insert(normalized).inserted {
                        continue
                    }
                    if let replyTo = part.replyTo, !knownIds.contains(replyTo) {
                        part.replyTo = nil
                    }
                    // A reply to the very last message of a single unanswered one is just the next message.
                    if let replyTo = part.replyTo, unansweredIds.count == 1, replyTo == last.id.id {
                        part.replyTo = nil
                    }
                    parts.append(part)
                }
                if plan.handoff != nil {
                    // The user answers this one themselves: nothing goes out in their name meanwhile.
                    parts = []
                } else {
                    parts = Array(parts.prefix(style.maxParts))
                }
                if config.autoReplySignature, !parts.isEmpty {
                    parts[parts.count - 1].text += "\n\n" + RealGramStrings.t(presentationData, "— ответ ИИ-ассистента RealGram", "— an AI assistant's reply (RealGram)")
                }
                if let reason = plan.handoff {
                    self.handOff(context: context, key: key, chatTitle: them, reason: reason)
                    return
                }
                if parts.isEmpty {
                    self.report(context: context, key: key, chat: them, "решил, что отвечать не нужно", "decided nothing needs an answer")
                    return
                }
                self.report(context: context, key: key, chat: them, "ответил (\(parts.count) сообщ.)", "answered (\(parts.count) message(s))")
                // As long as the user takes to answer, on the scale of this chat (at most a minute more).
                var delay = 0.0
                if let replyDelay = style.medianReplyDelay {
                    let waited = CFAbsoluteTimeGetCurrent() - state.waitingSince
                    delay = min(60.0, max(0.0, replyDelay - waited)) * Double.random(in: 0.7 ... 1.2)
                }
                DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: { [weak self] in
                    self?.send(context: context, key: key, generation: generation, parts: parts[...], isFirst: true)
                })
            })
            state.work.set(ActionDisposable {
                request.cancel()
            })
        }))
    }

    /// The conversation needs the user: the auto-reply keeps out of this chat for 30 minutes and stays on after that
    /// (a message the user writes there by hand keeps it out 5 more minutes), and a notification says why.
    private func handOff(context: AccountContext, key: Key, chatTitle: String, reason: String) {
        self.chats[key]?.pausedUntil = CFAbsoluteTimeGetCurrent() + 30.0 * 60.0
        self.report(context: context, key: key, chat: chatTitle, "передал чат вам на 30 минут: \(reason)", "handed the chat to you for 30 minutes: \(reason)")
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        RealGramLocalNotifications.postNotice(context: context, peerId: key.peerId, title: RealGramStrings.t(presentationData, "ИИ передал вам чат «\(chatTitle)»", "The AI handed «\(chatTitle)» back to you"), body: reason + RealGramStrings.t(presentationData, " Автоответ здесь молчит 30 минут, потом продолжит.", " Auto-reply stays quiet here for 30 minutes, then goes on."))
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
            RealGramAIAutoReplyLog.shared.record(accountPeerId: key.accountPeerId.toInt64(), peerId: key.peerId.toInt64(), text: part.text)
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
