import Foundation
import UIKit
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramStringFormatting
import LocalizedPeerData
import AccountContext
import RealGramCore

/// A chat id as the AI sees it: the peer id's 64-bit value, which `realGramPeerId(from:)` reads back.
func realGramChatIdString(_ peerId: EnginePeer.Id) -> String {
    return "\(peerId.toInt64())"
}

func realGramPeerId(from value: Any?) -> EnginePeer.Id? {
    if let number = value as? NSNumber {
        return EnginePeer.Id(number.int64Value)
    }
    if let string = value as? String, let int = Int64(string.trimmingCharacters(in: .whitespacesAndNewlines)) {
        return EnginePeer.Id(int)
    }
    return nil
}

/// The ID a user sees for a chat: -100… for channels and supergroups, -… for basic groups.
public func realGramPeerIdText(_ peerId: EnginePeer.Id) -> String {
    let rawId = peerId.id._internalGetInt64Value()
    if peerId.namespace == Namespaces.Peer.CloudChannel {
        return "-100\(rawId)"
    } else if peerId.namespace == Namespaces.Peer.CloudGroup {
        return "-\(rawId)"
    } else {
        return "\(rawId)"
    }
}

private let realGramTranscriptDateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateFormat = "dd.MM HH:mm"
    return formatter
}()

/// Texts the AI reads: chats and messages as plain lines.
enum RealGramAIText {
    static func kind(_ peer: EnginePeer) -> String {
        switch peer {
        case let .user(user):
            return user.botInfo != nil ? "bot" : "private"
        case .secretChat:
            return "secret"
        case .legacyGroup:
            return "group"
        case let .channel(channel):
            if case .broadcast = channel.info {
                return "channel"
            }
            return "group"
        default:
            return "other"
        }
    }

    static func messageText(context: AccountContext, message: EngineMessage, presentationData: PresentationData) -> String {
        let contentSettings = context.currentContentSettings.with { $0 }
        return descriptionStringForMessage(contentSettings: contentSettings, message: message, strings: presentationData.strings, nameDisplayOrder: presentationData.nameDisplayOrder, dateTimeFormat: presentationData.dateTimeFormat, accountPeerId: context.account.peerId).0.string
    }

    static func transcript(context: AccountContext, messages: [EngineMessage], presentationData: PresentationData) -> String {
        var lines: [String] = []
        for message in messages {
            let date = realGramTranscriptDateFormatter.string(from: Date(timeIntervalSince1970: TimeInterval(message.timestamp)))
            var author = "?"
            if !message.flags.contains(.Incoming) {
                author = presentationData.strings.baseLanguageCode == "ru" ? "Я" : "Me"
            } else if let peer = message.author {
                author = peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
            }
            let text = RealGramAIText.messageText(context: context, message: message, presentationData: presentationData).replacingOccurrences(of: "\n", with: " ")
            lines.append("#\(message.id.id) [\(date)] \(author): \(text)")
        }
        return lines.joined(separator: "\n")
    }
}

/// The AI assistant: a conversation with the model, which can act on the account through tools (list and read chats,
/// find people, send messages, switch auto-replies). Lives as long as its screen.
public final class RealGramAIAgent {
    public enum Event {
        /// A tool runs: a short description to show ("Reading «Anna»").
        case action(String)
    }

    private let context: AccountContext
    private let focusPeerId: EnginePeer.Id?
    private var history: [RealGramAIMessage] = []
    private var currentRequest: RealGramAICancel?
    private let disposables = DisposableSet()
    private var generation = 0

    /// Asks the user before a message goes out (when the settings say so); answers whether to send.
    public var confirmSend: ((_ chatTitle: String, _ text: String, _ completion: @escaping (Bool) -> Void) -> Void)?
    public var onEvent: ((Event) -> Void)?

    public init(context: AccountContext, focusPeerId: EnginePeer.Id?) {
        self.context = context
        self.focusPeerId = focusPeerId
    }

    deinit {
        self.currentRequest?.cancel()
        self.disposables.dispose()
    }

    private var presentationData: PresentationData {
        return self.context.sharedContext.currentPresentationData.with { $0 }
    }

    public func reset() {
        self.generation += 1
        self.currentRequest?.cancel()
        self.currentRequest = nil
        self.history.removeAll()
    }

    public func stop() {
        self.generation += 1
        self.currentRequest?.cancel()
        self.currentRequest = nil
    }

    /// Earlier turns of a conversation shown again (a reopened chat): the user's messages and the answers.
    public func restore(turns: [(isUser: Bool, text: String)]) {
        self.history = turns.map { turn in
            return turn.isUser ? .user(turn.text) : RealGramAIMessage(role: .assistant, content: turn.text)
        }
    }

    private func systemPrompt(accountPeer: EnginePeer?, focusPeer: EnginePeer?, focusTranscript: String?) -> String {
        let presentationData = self.presentationData
        let config = RealGramAISettings.shared.config
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd HH:mm, EEEE"
        var name = "the user"
        var username = ""
        if let accountPeer {
            name = accountPeer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
            if let addressName = accountPeer.addressName {
                username = " (@\(addressName))"
            }
        }
        var prompt = """
        You are the AI assistant built into RealGram, a Telegram app. You work for \(name)\(username) and act on their own Telegram account through the tools: list_chats, find_chat, resolve_username, read_chat, get_chat_info, send_message, set_auto_reply.
        Rules:
        - chat_id is the number list_chats, find_chat or resolve_username give. Never guess one: look the chat up first.
        - Read a chat (read_chat) before you summarize it or write in it, so your message fits the conversation.
        - Messages you send go out from the user's account, as the user: write as they would (their language, tone and length, as seen in their own messages), never mention being an AI unless asked.
        - Do exactly what the user asks. When a request is unclear (which chat, what to say), ask instead of acting.
        - After acting, say briefly what you did. Answer in the user's language, short and to the point. You may use **bold** and `code`, nothing else of Markdown.
        Now: \(formatter.string(from: Date())).
        """
        if let focusPeer {
            let title = focusPeer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
            prompt += """

            THIS CONVERSATION IS ABOUT ONE CHAT: «\(title)» (chat_id \(realGramChatIdString(focusPeer.id)), \(RealGramAIText.kind(focusPeer))). The user opened you from it.
            Everything the user asks is about this chat unless they clearly name another one: "him", "her", "them", "here", "this chat", "the last message", "what to answer" all refer to «\(title)».
            Its latest messages are below, oldest first ('Me'/'Я' is \(name), the user; everyone else is the other side). Answer from them directly, without tools. Use read_chat only to see older messages of this chat, send_message only to send into it when asked, and the other tools only when the user names another chat.
            --- «\(title)» ---
            \(focusTranscript ?? "(no messages)")
            --- end ---
            """
        }
        let persona = config.persona.trimmingCharacters(in: .whitespacesAndNewlines)
        if !persona.isEmpty {
            prompt += "\nThe user's own instructions:\n\(persona)"
        }
        return prompt
    }

    private static let tools: [RealGramAITool] = [
        RealGramAITool(name: "list_chats", description: "The user's recent chats, newest first: chat_id, title, type, unread count, last message.", properties: [
            (name: "limit", type: "integer", description: "How many chats (default 30, at most 100).")
        ], required: []),
        RealGramAITool(name: "find_chat", description: "Find chats, contacts and people the account knows by name or username.", properties: [
            (name: "query", type: "string", description: "A name, part of a name or a username.")
        ], required: ["query"]),
        RealGramAITool(name: "resolve_username", description: "Find any public user, bot, group or channel by its @username.", properties: [
            (name: "username", type: "string", description: "The username, with or without @.")
        ], required: ["username"]),
        RealGramAITool(name: "read_chat", description: "A chat's last messages, oldest first, as lines '#id [date] author: text'.", properties: [
            (name: "chat_id", type: "string", description: "The chat."),
            (name: "limit", type: "integer", description: "How many messages (default 40, at most 200).")
        ], required: ["chat_id"]),
        RealGramAITool(name: "get_chat_info", description: "A chat's title, type, username and whether it is muted.", properties: [
            (name: "chat_id", type: "string", description: "The chat.")
        ], required: ["chat_id"]),
        RealGramAITool(name: "send_message", description: "Send a text message to a chat from the user's account.", properties: [
            (name: "chat_id", type: "string", description: "The chat."),
            (name: "text", type: "string", description: "The message, exactly as it should be sent.")
        ], required: ["chat_id", "text"]),
        RealGramAITool(name: "set_auto_reply", description: "Turn the AI's automatic replies on or off for a private chat: while on, RealGram answers new messages there by itself.", properties: [
            (name: "chat_id", type: "string", description: "The private chat."),
            (name: "enabled", type: "boolean", description: "On or off.")
        ], required: ["chat_id", "enabled"])
    ]

    /// Sends the user's message; `onPartial` gets the answer's text as it streams in, `completion` the final answer
    /// (after any tool calls). With a chat in focus its latest messages go with every request, so the model answers
    /// about that chat without looking anything up.
    public func send(_ text: String, onPartial: @escaping (String) -> Void, completion: @escaping (Result<String, RealGramAIError>) -> Void) {
        self.generation += 1
        let generation = self.generation
        self.sanitizeHistory()
        self.history.append(.user(text))

        let context = self.context
        let presentationData = self.presentationData
        let accountPeerSignal = context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId))
        let focusSignal: Signal<(EnginePeer?, String?), NoError>
        if let focusPeerId = self.focusPeerId {
            let limit = RealGramAISettings.shared.config.contextMessageCount
            focusSignal = combineLatest(
                context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: focusPeerId)),
                context.engine.messages.realGramRecentMessages(peerId: focusPeerId, limit: limit) |> take(1)
            )
            |> map { peer, messages -> (EnginePeer?, String?) in
                return (peer, messages.isEmpty ? nil : RealGramAIText.transcript(context: context, messages: messages, presentationData: presentationData))
            }
        } else {
            focusSignal = .single((nil, nil))
        }
        self.disposables.add((combineLatest(accountPeerSignal, focusSignal)
        |> take(1)
        |> deliverOnMainQueue).startStrict(next: { [weak self] accountPeer, focus in
            guard let self, self.generation == generation else {
                return
            }
            let system = self.systemPrompt(accountPeer: accountPeer, focusPeer: focus.0, focusTranscript: focus.1)
            self.step(system: system, remaining: 10, generation: generation, onPartial: onPartial, completion: completion)
        }))
    }

    private func step(system: String, remaining: Int, generation: Int, onPartial: @escaping (String) -> Void, completion: @escaping (Result<String, RealGramAIError>) -> Void) {
        let client = RealGramAIClient()
        self.currentRequest = client.stream(messages: [.system(system)] + self.history, tools: RealGramAIAgent.tools, onContent: { [weak self] text in
            guard let self, self.generation == generation else {
                return
            }
            onPartial(text)
        }, completion: { [weak self] result in
            guard let self, self.generation == generation else {
                return
            }
            switch result {
            case let .failure(error):
                completion(.failure(error))
            case let .success(message):
                self.history.append(message)
                if message.toolCalls.isEmpty || remaining <= 0 {
                    for call in message.toolCalls {
                        self.history.append(.toolResult(id: call.id, "Not run: too many steps."))
                    }
                    completion(.success(message.content ?? ""))
                    return
                }
                self.runTools(message.toolCalls[...], generation: generation, completion: { [weak self] in
                    guard let self, self.generation == generation else {
                        return
                    }
                    self.step(system: system, remaining: remaining - 1, generation: generation, onPartial: onPartial, completion: completion)
                })
            }
        })
    }

    private func runTools(_ calls: ArraySlice<RealGramAIToolCall>, generation: Int, completion: @escaping () -> Void) {
        guard let call = calls.first else {
            completion()
            return
        }
        self.run(call, completion: { [weak self] output in
            guard let self, self.generation == generation else {
                return
            }
            self.history.append(.toolResult(id: call.id, output))
            self.runTools(calls.dropFirst(), generation: generation, completion: completion)
        })
    }

    /// A conversation stopped in the middle of tool calls leaves calls without results, which the API refuses: drop
    /// them from the first such call on.
    private func sanitizeHistory() {
        var index = 0
        while index < self.history.count {
            let message = self.history[index]
            if message.role == .assistant && !message.toolCalls.isEmpty {
                let ids = Set(message.toolCalls.map { $0.id })
                var answered = Set<String>()
                var next = index + 1
                while next < self.history.count, self.history[next].role == .tool {
                    if let id = self.history[next].toolCallId {
                        answered.insert(id)
                    }
                    next += 1
                }
                if answered != ids {
                    self.history.removeSubrange(index ..< self.history.count)
                    return
                }
                index = next
            } else {
                index += 1
            }
        }
    }

    private func say(_ russian: String, _ english: String) {
        self.onEvent?(.action(RealGramStrings.t(self.presentationData, russian, english)))
    }

    private func title(_ peer: EnginePeer) -> String {
        let presentationData = self.presentationData
        return peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
    }

    private func line(_ peer: EnginePeer) -> String {
        var line = "chat_id \(realGramChatIdString(peer.id)) | \(self.title(peer)) | \(RealGramAIText.kind(peer))"
        if let addressName = peer.addressName {
            line += " | @\(addressName)"
        }
        return line
    }

    private func withPeer(_ value: Any?, completion: @escaping (EnginePeer?) -> Void) {
        guard let peerId = realGramPeerId(from: value) else {
            completion(nil)
            return
        }
        self.disposables.add((self.context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
        |> take(1)
        |> deliverOnMainQueue).startStrict(next: { peer in
            completion(peer)
        }))
    }

    private func run(_ call: RealGramAIToolCall, completion: @escaping (String) -> Void) {
        let arguments = call.parsedArguments
        let presentationData = self.presentationData
        let context = self.context

        switch call.name {
        case "list_chats":
            let limit = min(100, max(1, (arguments["limit"] as? NSNumber)?.intValue ?? 30))
            self.say("Смотрю список чатов", "Looking at the chats")
            self.disposables.add((context.engine.messages.realGramRecentChats(limit: limit)
            |> deliverOnMainQueue).startStrict(next: { [weak self] chats in
                guard let self else {
                    return
                }
                if chats.isEmpty {
                    completion("No chats.")
                    return
                }
                let lines = chats.map { chat -> String in
                    var line = self.line(chat.peer)
                    if chat.unreadCount > 0 {
                        line += " | unread \(chat.unreadCount)"
                    }
                    if chat.isMuted {
                        line += " | muted"
                    }
                    if let message = chat.lastMessage {
                        let text = RealGramAIText.messageText(context: context, message: message, presentationData: presentationData).replacingOccurrences(of: "\n", with: " ")
                        let who = message.flags.contains(.Incoming) ? "" : "me: "
                        line += " | last: \(who)\(String(text.prefix(120)))"
                    }
                    return line
                }
                completion(lines.joined(separator: "\n"))
            }))
        case "find_chat":
            let query = (arguments["query"] as? String) ?? ""
            self.say("Ищу «\(query)»", "Searching «\(query)»")
            self.disposables.add((context.engine.contacts.searchLocalPeers(query: query)
            |> take(1)
            |> deliverOnMainQueue).startStrict(next: { [weak self] peers in
                guard let self else {
                    return
                }
                let lines = peers.prefix(20).compactMap { $0.peer.flatMap { self.line($0) } }
                completion(lines.isEmpty ? "Nothing found. Try resolve_username or list_chats." : lines.joined(separator: "\n"))
            }))
        case "resolve_username":
            var username = ((arguments["username"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if username.hasPrefix("@") {
                username.removeFirst()
            }
            self.say("Ищу @\(username)", "Looking up @\(username)")
            self.disposables.add((context.engine.peers.resolvePeerByName(name: username, referrer: nil)
            |> mapToSignal { result -> Signal<EnginePeer?, NoError> in
                switch result {
                case .progress:
                    return .complete()
                case let .result(peer):
                    return .single(peer)
                }
            }
            |> take(1)
            |> deliverOnMainQueue).startStrict(next: { [weak self] peer in
                guard let self else {
                    return
                }
                if let peer {
                    completion(self.line(peer))
                } else {
                    completion("No one has the username @\(username).")
                }
            }))
        case "read_chat":
            let limit = min(200, max(1, (arguments["limit"] as? NSNumber)?.intValue ?? RealGramAISettings.shared.config.contextMessageCount))
            self.withPeer(arguments["chat_id"], completion: { [weak self] peer in
                guard let self else {
                    return
                }
                guard let peer else {
                    completion("Unknown chat_id. Look the chat up with list_chats or find_chat.")
                    return
                }
                self.say("Читаю «\(self.title(peer))»", "Reading «\(self.title(peer))»")
                self.disposables.add((context.engine.messages.realGramRecentMessages(peerId: peer.id, limit: limit)
                |> take(1)
                |> deliverOnMainQueue).startStrict(next: { messages in
                    if messages.isEmpty {
                        completion("The chat has no messages.")
                    } else {
                        completion(RealGramAIText.transcript(context: context, messages: messages, presentationData: presentationData))
                    }
                }))
            })
        case "get_chat_info":
            self.withPeer(arguments["chat_id"], completion: { [weak self] peer in
                guard let self else {
                    return
                }
                guard let peer else {
                    completion("Unknown chat_id.")
                    return
                }
                var info = self.line(peer)
                if case let .user(user) = peer {
                    if let phone = user.phone, !phone.isEmpty {
                        info += " | phone +\(phone)"
                    }
                    let autoReply = RealGramAISettings.shared.isAutoReplyEnabled(accountPeerId: context.account.peerId.toInt64(), peerId: peer.id.toInt64())
                    info += " | AI auto-reply \(autoReply ? "on" : "off")"
                }
                completion(info)
            })
        case "send_message":
            let text = ((arguments["text"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            self.withPeer(arguments["chat_id"], completion: { [weak self] peer in
                guard let self else {
                    return
                }
                guard let peer else {
                    completion("Not sent: unknown chat_id.")
                    return
                }
                if text.isEmpty {
                    completion("Not sent: the text is empty.")
                    return
                }
                let title = self.title(peer)
                let send: () -> Void = {
                    self.say("Отправляю в «\(title)»", "Sending to «\(title)»")
                    let _ = enqueueMessages(account: context.account, peerId: peer.id, messages: [.message(text: text, attributes: [], inlineStickers: [:], mediaReference: nil, threadId: nil, replyToMessageId: nil, replyToStoryId: nil, localGroupingKey: nil, correlationId: nil, bubbleUpEmojiOrStickersets: [])]).startStandalone()
                    completion("Sent to \(title).")
                }
                if RealGramAISettings.shared.config.confirmBeforeSending, let confirmSend = self.confirmSend {
                    confirmSend(title, text, { confirmed in
                        if confirmed {
                            send()
                        } else {
                            completion("The user cancelled sending this message.")
                        }
                    })
                } else {
                    send()
                }
            })
        case "set_auto_reply":
            let enabled = (arguments["enabled"] as? NSNumber)?.boolValue ?? ((arguments["enabled"] as? String) == "true")
            self.withPeer(arguments["chat_id"], completion: { [weak self] peer in
                guard let self else {
                    return
                }
                guard let peer, case .user = peer else {
                    completion("Auto-reply works in private chats only.")
                    return
                }
                RealGramAISettings.shared.setAutoReply(accountPeerId: context.account.peerId.toInt64(), peerId: peer.id.toInt64(), enabled: enabled)
                self.say(enabled ? "Автоответ включён: «\(self.title(peer))»" : "Автоответ выключен: «\(self.title(peer))»", enabled ? "Auto-reply on: «\(self.title(peer))»" : "Auto-reply off: «\(self.title(peer))»")
                completion("Auto-reply is \(enabled ? "on" : "off") for \(self.title(peer)).")
            })
        default:
            completion("Unknown tool \(call.name).")
        }
    }
}

/// A reply to suggest in a chat: written from the chat's latest messages (and `message`, when the user asked about
/// one) as the user would write it. `onPartial` gets the text as it streams in; everything comes on the main queue.
public func realGramAISuggestReply(context: AccountContext, peerId: EnginePeer.Id, message: EngineMessage?, onPartial: @escaping (String) -> Void, completion: @escaping (Result<String, RealGramAIError>) -> Void) -> Disposable {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let config = RealGramAISettings.shared.config
    let cancel = MetaDisposable()

    let signal = combineLatest(
        context.engine.messages.realGramRecentMessages(peerId: peerId, limit: config.contextMessageCount) |> take(1),
        context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId)),
        context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
    )
    |> deliverOnMainQueue
    cancel.set(signal.startStrict(next: { messages, accountPeer, chatPeer in
        let me = accountPeer.flatMap { $0.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) } ?? "the user"
        let chatTitle = chatPeer.flatMap { $0.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) } ?? "the chat"
        let transcript = RealGramAIText.transcript(context: context, messages: messages, presentationData: presentationData)
        var focus = ""
        if let message {
            focus = "\nAnswer this message (#\(message.id.id)): \(RealGramAIText.messageText(context: context, message: message, presentationData: presentationData))"
        }
        var system = """
        You write Telegram messages for \(me) in the chat «\(chatTitle)». Its latest messages, oldest first ('Me'/'Я' is \(me)):
        \(transcript)
        Write the one next message \(me) sends here, as \(me) would: the conversation's language, their tone and usual length.\(focus)
        Output only the message text: no quotes, no name, no comments.
        """
        let persona = config.persona.trimmingCharacters(in: .whitespacesAndNewlines)
        if !persona.isEmpty {
            system += "\nThe user's own instructions:\n\(persona)"
        }
        let client = RealGramAIClient(config: config)
        let request = client.stream(messages: [.system(system), .user("Write the message now.")], maxTokens: 800, onContent: { text in
            onPartial(text)
        }, completion: { result in
            switch result {
            case let .success(answer):
                completion(.success(RealGramAIClient.cleanText(answer.content ?? "")))
            case let .failure(error):
                completion(.failure(error))
            }
        })
        cancel.set(ActionDisposable {
            request.cancel()
        })
    }))
    return cancel
}
