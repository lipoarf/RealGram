import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import AccountContext

/// The kept copies of a chat's deleted messages, as a chat: shown the way hashtag search shows its results (bubbles
/// with their authors, read-only, a button on each to go to the message in its chat), under a title of their own.
private final class RealGramDeletedMessagesChatContents: ChatCustomContentsProtocol, RealGramTitledChatContents {
    let kind: ChatCustomContentsKind = .hashTagSearch(publicPosts: false)
    let realGramTitle: String
    let realGramEmptyTitle: String

    private let messages: Signal<[EngineRawMessage], NoError>

    init(context: AccountContext, peerId: EnginePeer.Id, title: String, emptyTitle: String) {
        self.realGramTitle = title
        self.realGramEmptyTitle = emptyTitle
        self.messages = context.engine.messages.realGramDeletedMessages(peerId: peerId)
    }

    var historyView: Signal<(EngineRawMessageHistoryView, EngineViewUpdateType), NoError> {
        return self.messages
        |> map { messages -> (EngineRawMessageHistoryView, EngineViewUpdateType) in
            let entries = messages.map { message in
                return EngineRawMessageHistoryEntry(message: message, isRead: true, location: nil, monthLocation: nil, attributes: EngineRawMutableMessageHistoryEntryAttributes(authorIsContact: false))
            }
            let view = EngineRawMessageHistoryView(tag: nil, namespaces: .just(Set([Namespaces.Message.Local])), entries: entries, holeEarlier: false, holeLater: false, isLoading: false)
            return (view, .Initial)
        }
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

/// Profile ▸ More ▸ Deleted Messages: what RealGram kept of the messages deleted in `peerId`.
public func realGramDeletedMessagesController(context: AccountContext, peerId: EnginePeer.Id) -> ViewController {
    let strings = RealGramStrings.s(context.sharedContext.currentPresentationData.with { $0 })
    let contents = RealGramDeletedMessagesChatContents(context: context, peerId: peerId, title: strings.deletedMessages, emptyTitle: strings.deletedMessagesEmpty)
    return context.sharedContext.makeChatController(context: context, chatLocation: .customChatContents, subject: .customChatContents(contents: contents), botStart: nil, mode: .standard(.default), params: nil)
}
