import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import AccountContext
import RealGramCore

/// One message of a chat with the AI.
struct RealGramAIChatEntry: Codable, Equatable {
    var id: Int32
    var isUser: Bool
    var text: String
    var timestamp: Int32
    var version: UInt32
    /// A line saying what the AI is doing ("Thinking…", "Reading «Anna»…"): drawn in italics, never kept.
    var isStatus: Bool
}

/// `**bold**` and `` `code` `` of an answer as text entities (the AI is told it may use only those).
func realGramParseAIMarkdown(_ text: String) -> (String, [MessageTextEntity]) {
    var result = ""
    var entities: [MessageTextEntity] = []
    var rest = Substring(text)
    while !rest.isEmpty {
        let bold = rest.range(of: "**")
        let code = rest.range(of: "`")
        let next: (Range<Substring.Index>, String)?
        if let bold, let code {
            next = bold.lowerBound <= code.lowerBound ? (bold, "**") : (code, "`")
        } else if let bold {
            next = (bold, "**")
        } else if let code {
            next = (code, "`")
        } else {
            next = nil
        }
        guard let found = next, let close = rest[found.0.upperBound...].range(of: found.1), close.lowerBound > found.0.upperBound else {
            result += rest
            break
        }
        let open = found.0
        let marker = found.1
        result += rest[rest.startIndex ..< open.lowerBound]
        let inner = String(rest[open.upperBound ..< close.lowerBound])
        let start = (result as NSString).length
        result += inner
        let end = (result as NSString).length
        entities.append(MessageTextEntity(range: start ..< end, type: marker == "**" ? .Bold : .Code))
        rest = rest[close.upperBound...]
    }
    return (result, entities)
}

/// A chat with the AI: what it shows, the agent behind it, and the messages kept between openings (per account and
/// per chat it is about).
final class RealGramAIChatSession {
    private static var sessions: [String: RealGramAIChatSession] = [:]

    static func session(context: AccountContext, focusPeerId: EnginePeer.Id?) -> RealGramAIChatSession {
        let key = "\(context.account.peerId.toInt64()).\(focusPeerId?.toInt64() ?? 0)"
        if let session = RealGramAIChatSession.sessions[key] {
            return session
        }
        let session = RealGramAIChatSession(context: context, focusPeerId: focusPeerId, key: key)
        RealGramAIChatSession.sessions[key] = session
        return session
    }

    private let context: AccountContext
    let focusPeerId: EnginePeer.Id?
    private let key: String
    private let agent: RealGramAIAgent
    private(set) var entries: [RealGramAIChatEntry] = []
    let entriesPromise = Promise<[RealGramAIChatEntry]>()
    private var nextId: Int32 = 1
    private var busyEntryId: Int32?
    private var pendingConfirmation: ((Bool) -> Void)?
    /// Hears every finished answer and every "send it?", for the voice conversation, which also asks for answers short
    /// enough to listen to.
    var onAnswer: ((String) -> Void)?

    private var defaultsKey: String {
        return "realgram.ai.chat.\(self.key)"
    }

    private var presentationData: PresentationData {
        return self.context.sharedContext.currentPresentationData.with { $0 }
    }

    private init(context: AccountContext, focusPeerId: EnginePeer.Id?, key: String) {
        self.context = context
        self.focusPeerId = focusPeerId
        self.key = key
        self.agent = RealGramAIAgent(context: context, focusPeerId: focusPeerId)

        if let data = RealGramSettings.sharedDefaults().data(forKey: "realgram.ai.chat.\(key)"), let saved = try? JSONDecoder().decode([RealGramAIChatEntry].self, from: data) {
            self.entries = saved.filter { !$0.isStatus }
            self.nextId = (self.entries.map { $0.id }.max() ?? 0) + 1
            let turns = self.entries.suffix(20).map { (isUser: $0.isUser, text: $0.text, timestamp: $0.timestamp) }
            self.agent.restore(turns: Array(turns))
        }

        self.agent.onEvent = { [weak self] event in
            guard let self else {
                return
            }
            switch event {
            case let .action(text):
                if let id = self.busyEntryId, let index = self.entries.firstIndex(where: { $0.id == id }), self.entries[index].isStatus {
                    self.entries[index].text = text + "…"
                    self.entries[index].version += 1
                    self.publish(save: false)
                }
            }
        }
        self.agent.confirmSend = { [weak self] chatTitle, text, completion in
            guard let self else {
                completion(false)
                return
            }
            // No alert: the question is a message of the chat, the user's next message answers it.
            self.removeBusyStatus()
            let presentationData = self.presentationData
            let question = RealGramStrings.t(presentationData, "Отправить в «\(chatTitle)»:\n\n\(text)\n\nОтветьте «да», чтобы отправить, или напишите, что изменить.", "Send to «\(chatTitle)»:\n\n\(text)\n\nAnswer «yes» to send it, or say what to change.")
            self.append(isUser: false, text: question, isStatus: false)
            self.pendingConfirmation = completion
            self.publish(save: true)
            self.onAnswer?(question)
        }
        self.publish(save: false)
    }

    private func append(isUser: Bool, text: String, isStatus: Bool) {
        let entry = RealGramAIChatEntry(id: self.nextId, isUser: isUser, text: text, timestamp: Int32(Date().timeIntervalSince1970), version: 0, isStatus: isStatus)
        self.nextId += 1
        self.entries.append(entry)
    }

    private func removeBusyStatus() {
        if let id = self.busyEntryId, let index = self.entries.firstIndex(where: { $0.id == id }), self.entries[index].isStatus {
            self.entries.remove(at: index)
        }
        self.busyEntryId = nil
    }

    private func publish(save: Bool) {
        self.entriesPromise.set(.single(self.entries))
        if save {
            let kept = Array(self.entries.filter { !$0.isStatus }.suffix(300))
            if let data = try? JSONEncoder().encode(kept) {
                RealGramSettings.sharedDefaults().set(data, forKey: self.defaultsKey)
            }
        }
    }

    private func isYes(_ text: String) -> Bool {
        let normalized = text.lowercased().trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        return ["да", "ага", "ок", "окей", "отправь", "отправляй", "давай", "да отправь", "да отправляй", "да давай", "yes send it", "send it", "yes", "ok", "okay", "send", "go", "y", "+"].contains(normalized)
    }

    func delete(ids: Set<Int32>) {
        self.entries.removeAll(where: { ids.contains($0.id) })
        self.publish(save: true)
    }

    func clear() {
        self.agent.reset()
        self.pendingConfirmation = nil
        self.busyEntryId = nil
        self.entries.removeAll()
        self.publish(save: true)
    }

    func send(_ rawText: String) {
        let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            return
        }
        if text == "/clear" || text.lowercased() == "/очистить" {
            self.clear()
            return
        }
        let presentationData = self.presentationData
        if let pending = self.pendingConfirmation {
            // The answer to "send it?": the agent goes on with it.
            self.pendingConfirmation = nil
            self.append(isUser: true, text: text, isStatus: false)
            let yes = self.isYes(text)
            self.append(isUser: false, text: RealGramStrings.t(presentationData, "Думаю", "Thinking") + "…", isStatus: true)
            self.busyEntryId = self.entries.last?.id
            self.publish(save: true)
            if yes {
                pending(true)
            } else {
                // "No" or a change: the agent hears the user's words as the reason.
                pending(false)
                self.agent.stop()
                self.startAgent(text: RealGramStrings.t(presentationData, "Не отправляй это. ", "Don't send that. ") + text)
            }
            return
        }
        if self.busyEntryId != nil {
            self.agent.stop()
            self.removeBusyStatus()
        }
        self.append(isUser: true, text: text, isStatus: false)
        self.append(isUser: false, text: RealGramStrings.t(presentationData, "Думаю", "Thinking") + "…", isStatus: true)
        self.busyEntryId = self.entries.last?.id
        self.publish(save: true)
        self.startAgent(text: text)
    }

    private func startAgent(text: String) {
        let request = self.onAnswer == nil ? text : text + "\n\n(Said aloud, and your answer will be read aloud: one to three short spoken sentences, no lists, links or Markdown. Speech recognition may have misheard a word.)"
        self.agent.send(request, onPartial: { [weak self] partial in
            guard let self, let id = self.busyEntryId, let index = self.entries.firstIndex(where: { $0.id == id }) else {
                return
            }
            if partial.isEmpty {
                return
            }
            self.entries[index].text = partial
            self.entries[index].isStatus = false
            self.entries[index].version += 1
            self.publish(save: false)
        }, completion: { [weak self] result in
            guard let self else {
                return
            }
            let presentationData = self.presentationData
            var answer: String
            switch result {
            case let .success(text):
                answer = text
            case let .failure(error):
                answer = error.text
            }
            if answer.isEmpty {
                answer = RealGramStrings.t(presentationData, "Готово.", "Done.")
            }
            if let id = self.busyEntryId, let index = self.entries.firstIndex(where: { $0.id == id }) {
                self.entries[index].text = answer
                self.entries[index].isStatus = false
                self.entries[index].version += 1
            } else if self.pendingConfirmation == nil {
                self.append(isUser: false, text: answer, isStatus: false)
            }
            self.busyEntryId = nil
            self.publish(save: true)
            if self.pendingConfirmation == nil {
                self.onAnswer?(answer)
            }
        })
    }
}

/// The AI's chat as a chat: Telegram's own chat screen (wallpaper, bubbles, input panel, message menu) over these
/// messages, which never leave the device but as requests to the AI.
private final class RealGramAIChatContentsImpl: ChatCustomContentsProtocol, RealGramAIChatContents {
    let kind: ChatCustomContentsKind = .welcomeMessages
    let realGramTitle: String
    let realGramEmptyTitle: String
    let realGramEmptyText: String
    let realGramPlaceholder: String

    private let session: RealGramAIChatSession
    private let aiPeer: TelegramUser
    private let accountPeer = Promise<EnginePeer?>()

    static let aiPeerId = EnginePeer.Id(namespace: Namespaces.Peer.CloudUser, id: EnginePeer.Id.Id._internalFromInt64Value(1_000_000_000_007))

    init(context: AccountContext, session: RealGramAIChatSession, title: String, emptyTitle: String, emptyText: String, placeholder: String) {
        self.session = session
        self.realGramTitle = title
        self.realGramEmptyTitle = emptyTitle
        self.realGramEmptyText = emptyText
        self.realGramPlaceholder = placeholder
        self.aiPeer = TelegramUser(id: RealGramAIChatContentsImpl.aiPeerId, accessHash: nil, firstName: title, lastName: nil, username: nil, phone: nil, photo: [], botInfo: nil, restrictionInfo: nil, flags: [], emojiStatus: nil, usernames: [], storiesHidden: nil, nameColor: nil, backgroundEmojiId: nil, profileColor: nil, profileBackgroundEmojiId: nil, subscriberCount: nil, verificationIconFileId: nil)
        self.accountPeer.set(context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: context.account.peerId)))
    }

    var historyView: Signal<(EngineRawMessageHistoryView, EngineViewUpdateType), NoError> {
        let aiPeer = self.aiPeer
        var isFirst = true
        // An answer streams in ten times a second; only the message that changed is built anew.
        var built: [Int32: (entry: RealGramAIChatEntry, message: EngineRawMessageHistoryEntry)] = [:]
        return combineLatest(self.session.entriesPromise.get(), self.accountPeer.get() |> take(1))
        |> map { entries, accountPeer -> (EngineRawMessageHistoryView, EngineViewUpdateType) in
            var updated: [Int32: (entry: RealGramAIChatEntry, message: EngineRawMessageHistoryEntry)] = [:]
            let messages = entries.map { entry -> EngineRawMessageHistoryEntry in
                if let existing = built[entry.id], existing.entry == entry {
                    updated[entry.id] = existing
                    return existing.message
                }
                var text = entry.text
                var entities: [MessageTextEntity] = []
                if entry.isStatus {
                    entities.append(MessageTextEntity(range: 0 ..< (text as NSString).length, type: .Italic))
                } else if !entry.isUser {
                    (text, entities) = realGramParseAIMarkdown(text)
                }
                let author: EngineRawPeer?
                if entry.isUser {
                    author = accountPeer?._asPeer()
                } else {
                    author = aiPeer
                }
                let message = EngineRawMessage(
                    stableId: UInt32(100_000) + UInt32(entry.id),
                    stableVersion: entry.version,
                    id: EngineMessage.Id(peerId: RealGramAIChatContentsImpl.aiPeerId, namespace: Namespaces.Message.Local, id: entry.id),
                    globallyUniqueId: nil,
                    groupingKey: nil,
                    groupInfo: nil,
                    threadId: nil,
                    timestamp: entry.timestamp,
                    flags: entry.isUser ? [] : [.Incoming],
                    tags: [],
                    globalTags: [],
                    localTags: [],
                    customTags: [],
                    forwardInfo: nil,
                    author: author,
                    text: text,
                    attributes: [TextEntitiesMessageAttribute(entities: entities)],
                    media: [],
                    peers: EngineSimpleDictionary(),
                    associatedMessages: EngineSimpleDictionary(),
                    associatedMessageIds: [],
                    associatedMedia: [:],
                    associatedThreadInfo: nil,
                    associatedStories: [:]
                )
                let result = EngineRawMessageHistoryEntry(message: message, isRead: true, location: nil, monthLocation: nil, attributes: EngineRawMutableMessageHistoryEntryAttributes(authorIsContact: false))
                updated[entry.id] = (entry, result)
                return result
            }
            built = updated
            let view = EngineRawMessageHistoryView(tag: nil, namespaces: .just(Set([Namespaces.Message.Local])), entries: messages, holeEarlier: false, holeLater: false, isLoading: false)
            let updateType: EngineViewUpdateType = isFirst ? .Initial : .Generic
            isFirst = false
            return (view, updateType)
        }
    }

    var messageLimit: Int? {
        return nil
    }

    func enqueueMessages(messages: [EnqueueMessage]) {
        var texts: [String] = []
        for message in messages {
            if case let .message(text, _, _, _, _, _, _, _, _, _) = message, !text.isEmpty {
                texts.append(text)
            }
        }
        let text = texts.joined(separator: "\n")
        if !text.isEmpty {
            self.session.send(text)
        }
    }

    func deleteMessages(ids: [EngineMessage.Id]) {
        self.session.delete(ids: Set(ids.map { $0.id }))
    }

    func editMessage(id: EngineMessage.Id, text: String, media: RequestEditMessageMedia, entities: TextEntitiesMessageAttribute?, webpagePreviewAttribute: WebpagePreviewMessageAttribute?, disableUrlPreview: Bool) {
    }

    func quickReplyUpdateShortcut(value: String) {
    }

    func businessLinkUpdate(message: String, entities: [MessageTextEntity], title: String?) {
    }

    func loadMore() {
    }

    func hashtagSearchUpdate(query: String) {
    }

    var hashtagSearchResultsUpdate: ((SearchMessagesResult, SearchMessagesState)) -> Void = { _ in }
}

/// The AI's chat, about `focusPeerId`'s chat when given (it then knows that chat's latest messages). `initialRequest` is
/// sent at once (the message menu's Explain, Translate, Sum Up).
public func realGramAssistantController(context: AccountContext, focusPeerId: EnginePeer.Id?, initialRequest: String? = nil) -> ViewController {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let session = RealGramAIChatSession.session(context: context, focusPeerId: focusPeerId)
    let title = RealGramStrings.t(presentationData, "ИИ RealGram", "RealGram AI")
    let emptyTitle = RealGramStrings.t(presentationData, "ИИ-ассистент", "AI Assistant")
    var emptyText: String
    if focusPeerId != nil {
        emptyText = RealGramStrings.t(presentationData, "Читает этот чат целиком и ищет в нём что угодно: слова, ссылки, кто что сказал и когда. Спросите, что ответить, попросите пересказать, найти или написать за вас.", "Reads this whole chat and finds anything in it: words, links, who said what and when. Ask what to answer, or ask to sum up, find or write for you.")
    } else {
        emptyText = RealGramStrings.t(presentationData, "Читает и ищет по всем вашим чатам, пишет людям от вашего имени, пересказывает переписки и включает автоответ.", "Reads and searches all your chats, writes to people for you, sums up conversations and switches auto-replies on.")
    }
    if !RealGramAISettings.shared.config.isReady {
        emptyText += "\n\n" + RealGramStrings.t(presentationData, "Сначала добавьте ключ: Настройки ▸ RealGram ▸ Настройки ИИ.", "First add a key: Settings ▸ RealGram ▸ AI Settings.")
    }
    emptyText += "\n\n" + RealGramStrings.t(presentationData, "/clear — очистить этот чат.", "/clear clears this chat.")
    let placeholder = RealGramStrings.t(presentationData, "Сообщение ИИ", "Message the AI")
    let contents = RealGramAIChatContentsImpl(context: context, session: session, title: title, emptyTitle: emptyTitle, emptyText: emptyText, placeholder: placeholder)
    let controller = context.sharedContext.makeChatController(context: context, chatLocation: .customChatContents, subject: .customChatContents(contents: contents), botStart: nil, mode: .standard(.default), params: nil)
    if let initialRequest, !initialRequest.isEmpty {
        session.send(initialRequest)
    }
    return controller
}
