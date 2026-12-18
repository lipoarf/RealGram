import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext
import RealGramCore

/// The earlier versions this account kept of a message's text, oldest first (the current text is not among them).
public func realGramEditHistoryVersions(context: AccountContext, messageId: EngineMessage.Id) -> [RealGramEditVersion] {
    guard let store = realGramEditHistoryStore(account: context.account) else {
        return []
    }
    return store.versions(peerKey: messageId.peerId.toInt64(), namespace: messageId.namespace, messageId: messageId.id)
}

/// Whether the message has earlier versions: a file check, for the context menu.
public func realGramHasEditHistory(context: AccountContext, messageId: EngineMessage.Id) -> Bool {
    guard let store = realGramEditHistoryStore(account: context.account) else {
        return false
    }
    return store.hasVersions(peerKey: messageId.peerId.toInt64(), namespace: messageId.namespace, messageId: messageId.id)
}

/// What an edit put in: the part of `text` between what it shares with `previous` at its start and at its end, out to
/// whole words (UTF-16 offsets). Nil when nothing was added, or when so much changed that marking it tells nothing.
func realGramEditedRange(previous: String, text: String) -> Range<Int>? {
    let old = Array(previous.utf16)
    let new = Array(text.utf16)
    func isSpace(_ unit: UInt16) -> Bool {
        return unit == 0x20 || unit == 0x0A || unit == 0x09 || unit == 0xA0
    }
    var start = 0
    while start < old.count && start < new.count && old[start] == new[start] {
        start += 1
    }
    var shared = 0
    while shared < old.count - start && shared < new.count - start && old[old.count - 1 - shared] == new[new.count - 1 - shared] {
        shared += 1
    }
    var end = new.count - shared
    if start >= end {
        return nil
    }
    while start > 0 && !isSpace(new[start - 1]) {
        start -= 1
    }
    while end < new.count && !isSpace(new[end]) {
        end += 1
    }
    while start < end && isSpace(new[start]) {
        start += 1
    }
    while end > start && isSpace(new[end - 1]) {
        end -= 1
    }
    if start >= end || Double(end - start) > Double(new.count) * 0.8 {
        return nil
    }
    return start ..< end
}

/// A message's versions as a chat: each is a bubble of its author's at the time it was written, oldest first and the
/// current one last, under a line that says which version it is. What an edit added is underlined.
private final class RealGramEditHistoryChatContents: ChatCustomContentsProtocol, RealGramTitledChatContents {
    let kind: ChatCustomContentsKind = .hashTagSearch(publicPosts: false)
    let realGramTitle: String
    let realGramEmptyTitle: String
    /// The versions are no messages of the chat: nothing to go to, to answer or to delete.
    let realGramShowsStoredMessages: Bool = false

    private let entries: [EngineRawMessageHistoryEntry]

    init(context: AccountContext, message: EngineRawMessage) {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        self.realGramTitle = RealGramStrings.s(presentationData).editHistory
        self.realGramEmptyTitle = ""

        // A kept copy of a deleted message: its history is under the id it had.
        let messageId = message.realGramDeletedAttribute?.originalId ?? message.id
        var currentDate = message.timestamp
        for attribute in message.attributes {
            if let attribute = attribute as? EditedMessageAttribute {
                currentDate = attribute.date
            }
        }
        let earlier = realGramEditHistoryVersions(context: context, messageId: messageId)
        let versions = earlier + [RealGramEditVersion(date: max(currentDate, earlier.last?.date ?? 0), text: message.text)]

        var messages: [EngineRawMessage] = []
        func add(date: Int32, text: String, attributes: [EngineMessage.Attribute], media: [EngineRawMedia]) {
            // Ids no stored message has: whatever looks one up finds nothing.
            let number = Int32(messages.count)
            messages.append(EngineRawMessage(
                stableId: UInt32(200_000) + UInt32(number),
                stableVersion: 0,
                id: EngineMessage.Id(peerId: message.id.peerId, namespace: Namespaces.Message.Local, id: Int32.max - 10_000 + number),
                globallyUniqueId: nil,
                groupingKey: nil,
                groupInfo: nil,
                threadId: nil,
                timestamp: date,
                flags: message.flags.intersection([.Incoming]),
                tags: [],
                globalTags: [],
                localTags: [],
                customTags: [],
                forwardInfo: nil,
                author: message.author,
                text: text,
                attributes: attributes,
                media: media,
                peers: message.peers,
                associatedMessages: message.associatedMessages,
                associatedMessageIds: message.associatedMessageIds,
                associatedMedia: message.associatedMedia,
                associatedThreadInfo: nil,
                associatedStories: message.associatedStories
            ))
        }

        let reply = message.attributes.filter { $0 is ReplyMessageAttribute || $0 is QuotedReplyMessageAttribute }
        let currentEntities = message.attributes.compactMap { $0 as? TextEntitiesMessageAttribute }.first?.entities ?? []
        var saidWhatIsUnderlined = false
        for (index, version) in versions.enumerated() {
            let isCurrent = index == versions.count - 1
            // The first one kept is the original unless edits came before RealGram saw the message.
            let isOriginal = index == 0 && version.date == message.timestamp
            var entities: [MessageTextEntity] = isCurrent ? currentEntities : []
            var title: String
            if isOriginal {
                title = RealGramStrings.t(presentationData, "Исходное сообщение", "Original message")
            } else if index == 0 {
                title = RealGramStrings.t(presentationData, "Самая ранняя сохранённая версия", "Earliest version kept")
            } else {
                title = RealGramStrings.t(presentationData, "Правка \(index)", "Edit \(index)")
                if let range = realGramEditedRange(previous: versions[index - 1].text, text: version.text) {
                    entities.append(MessageTextEntity(range: range, type: .Underline))
                    if !saidWhatIsUnderlined {
                        saidWhatIsUnderlined = true
                        title += RealGramStrings.t(presentationData, " · новое подчёркнуто", " · what is new is underlined")
                    }
                }
            }
            if isCurrent {
                title += RealGramStrings.t(presentationData, " · сейчас", " · now")
            }
            add(date: version.date, text: "", attributes: [], media: [TelegramMediaAction(action: .customText(text: title, entities: [], additionalAttributes: nil))])

            var attributes: [EngineMessage.Attribute] = reply
            if !entities.isEmpty {
                attributes.append(TextEntitiesMessageAttribute(entities: entities))
            }
            if !isOriginal {
                attributes.append(EditedMessageAttribute(date: version.date, isHidden: false))
            }
            // A link's preview belongs to the text it was made for.
            let media = isCurrent ? message.media : message.media.filter { !($0 is TelegramMediaWebpage) }
            add(date: version.date, text: version.text, attributes: attributes, media: media)
        }
        self.entries = messages.map { message in
            return EngineRawMessageHistoryEntry(message: message, isRead: true, location: nil, monthLocation: nil, attributes: EngineRawMutableMessageHistoryEntryAttributes(authorIsContact: false))
        }
    }

    var historyView: Signal<(EngineRawMessageHistoryView, EngineViewUpdateType), NoError> {
        let view = EngineRawMessageHistoryView(tag: nil, namespaces: .just(Set([Namespaces.Message.Local])), entries: self.entries, holeEarlier: false, holeLater: false, isLoading: false)
        return .single((view, .Initial))
    }

    var messageLimit: Int? {
        return nil
    }

    func enqueueMessages(messages: [EnqueueMessage]) {
    }

    func deleteMessages(ids: [EngineMessage.Id]) {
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

/// A message's menu ▸ Edit History.
public func realGramEditHistoryController(context: AccountContext, message: EngineRawMessage) -> ViewController {
    let contents = RealGramEditHistoryChatContents(context: context, message: message)
    return context.sharedContext.makeChatController(context: context, chatLocation: .customChatContents, subject: .customChatContents(contents: contents), botStart: nil, mode: .standard(.default), params: nil)
}
