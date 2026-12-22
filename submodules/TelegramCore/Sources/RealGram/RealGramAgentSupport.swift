import Foundation
import Postbox
import SwiftSignalKit
internal import TelegramApi
import RealGramCore

/// RealGram: the chats pinned on this device only (`RealGramLocalPins`), while unlimited pins are on.
func realGramLocalPinnedItemIds(accountPeerId: PeerId, groupId: PeerGroupId) -> Set<PinnedItemId> {
    guard RealGramSettings.shared.values.unlimitedPins else {
        return Set()
    }
    return Set(RealGramLocalPins.shared.peerIds(accountPeerId: accountPeerId.toInt64(), groupId: groupId.rawValue).map { PinnedItemId.peer(PeerId($0)) })
}

/// RealGram: every write of a chat list's pinned items keeps the chats pinned on this device only, after the server's.
func realGramPinnedItemIds(accountPeerId: PeerId, groupId: PeerGroupId, itemIds: [PinnedItemId]) -> [PinnedItemId] {
    guard RealGramSettings.shared.values.unlimitedPins else {
        return itemIds
    }
    let local = RealGramLocalPins.shared.peerIds(accountPeerId: accountPeerId.toInt64(), groupId: groupId.rawValue)
    if local.isEmpty {
        return itemIds
    }
    var result = itemIds
    for peerId in local {
        let item = PinnedItemId.peer(PeerId(peerId))
        if !result.contains(item) {
            result.append(item)
        }
    }
    return result
}

/// RealGram: a page of a chat's history as the year in review counts it, read from the server and stored nowhere.
public struct RealGramHistoryPage {
    public struct Entry {
        public let timestamp: Int32
        public let isOwn: Bool
        public let isForwarded: Bool
        public let kind: RealGramRecap.Kind
        /// Seconds of a voice message, a video message or a call.
        public let duration: Int
        public let text: String
    }

    /// Newest first.
    public let entries: [Entry]
    /// Where the next page starts; nil at the chat's beginning.
    public let nextOffsetId: Int32?
}

private func realGramHistoryKind(_ media: Api.MessageMedia?) -> (kind: RealGramRecap.Kind, duration: Int) {
    guard let media else {
        return (.text, 0)
    }
    switch media {
    case .messageMediaPhoto:
        return (.photo, 0)
    case let .messageMediaDocument(mediaData):
        guard case let .document(document)? = mediaData.document else {
            return (.file, 0)
        }
        var isAnimated = false
        var video: (isRound: Bool, duration: Int)?
        for attribute in document.attributes {
            switch attribute {
            case .documentAttributeSticker:
                return (.sticker, 0)
            case .documentAttributeAnimated:
                isAnimated = true
            case let .documentAttributeVideo(videoData):
                video = ((videoData.flags & (1 << 0)) != 0, Int(videoData.duration))
            case let .documentAttributeAudio(audioData):
                if (audioData.flags & (1 << 10)) != 0 {
                    return (.voice, Int(audioData.duration))
                }
            default:
                break
            }
        }
        if isAnimated {
            return (.gif, 0)
        }
        if let video {
            return (video.isRound ? .round : .video, video.duration)
        }
        return (.file, 0)
    case .messageMediaWebPage:
        return (.text, 0)
    default:
        return (.other, 0)
    }
}

/// RealGram's AI: a chat as the assistant lists it.
public struct RealGramChatSummary {
    public let peer: EnginePeer
    public let lastMessage: EngineMessage?
    public let unreadCount: Int
    public let isMuted: Bool
}

public extension TelegramEngine.Messages {
    /// RealGram: a chat's last `limit` messages, oldest first. When that many are stored they are given at once;
    /// otherwise the missing ones are fetched from the server, and after `wait` seconds whatever is stored is given.
    func realGramRecentMessages(peerId: EnginePeer.Id, limit: Int, wait: Double = 6.0) -> Signal<[EngineMessage], NoError> {
        let account = self.account
        let stored: Signal<[EngineMessage], NoError> = account.postbox.transaction { transaction -> [EngineMessage] in
            var result: [Message] = []
            transaction.scanTopMessages(peerId: peerId, namespace: Namespaces.Message.Cloud, limit: limit, { message in
                result.append(message)
                return true
            })
            result.sort(by: { $0.index < $1.index })
            return result.map { EngineMessage($0) }
        }
        guard let viewTracker = account.viewTracker else {
            return stored
        }
        let loaded: Signal<[EngineMessage], NoError> = viewTracker.aroundMessageHistoryViewForLocation(.peer(peerId: peerId, threadId: nil), index: .upperBound, anchorIndex: .upperBound, count: limit, fixedCombinedReadStates: nil)
        |> filter { view in
            return !view.0.isLoading
        }
        |> take(1)
        |> map { view -> [EngineMessage] in
            return view.0.entries.map { EngineMessage($0.message) }
        }
        return stored
        |> mapToSignal { messages -> Signal<[EngineMessage], NoError> in
            // Waiting for the server's history only pays when the stored messages are too few.
            if messages.count >= limit {
                return .single(messages)
            }
            return loaded
            |> timeout(wait, queue: Queue.concurrentDefaultQueue(), alternate: .single(messages))
        }
    }

    /// RealGram: up to `count` messages of a chat around `messageId` (it included), oldest first. Missing ones are
    /// fetched from the server; after 6 s whatever is stored is given. Empty when the message is not stored.
    func realGramMessagesAround(messageId: EngineMessage.Id, count: Int) -> Signal<[EngineMessage], NoError> {
        let account = self.account
        return account.postbox.transaction { transaction -> MessageIndex? in
            return transaction.getMessage(messageId)?.index
        }
        |> mapToSignal { index -> Signal<[EngineMessage], NoError> in
            guard let index else {
                return .single([])
            }
            let peerId = messageId.peerId
            let stored: Signal<[EngineMessage], NoError> = account.postbox.transaction { transaction -> [EngineMessage] in
                let half = max(1, count / 2)
                let older = transaction.getMessages(peerId: peerId, namespace: messageId.namespace, from: index, includeFrom: true, to: MessageIndex.lowerBound(peerId: peerId, namespace: messageId.namespace), limit: half + 1)
                let newer = transaction.getMessages(peerId: peerId, namespace: messageId.namespace, from: index, includeFrom: false, to: MessageIndex.upperBound(peerId: peerId, namespace: messageId.namespace), limit: half)
                var result = older + newer
                result.sort(by: { $0.index < $1.index })
                return result.map { EngineMessage($0) }
            }
            guard let viewTracker = account.viewTracker else {
                return stored
            }
            return viewTracker.aroundMessageHistoryViewForLocation(.peer(peerId: peerId, threadId: nil), index: .message(index), anchorIndex: .message(index), count: count, fixedCombinedReadStates: nil)
            |> filter { view in
                return !view.0.isLoading
            }
            |> take(1)
            |> map { view -> [EngineMessage] in
                return view.0.entries.map { EngineMessage($0.message) }
            }
            |> timeout(6.0, queue: Queue.concurrentDefaultQueue(), alternate: stored)
        }
    }

    /// RealGram: the main chat list's first `limit` chats, as the assistant lists them.
    func realGramRecentChats(limit: Int) -> Signal<[RealGramChatSummary], NoError> {
        return self.chatList(group: .root, count: limit)
        |> filter { list in
            return !list.isLoading || !list.items.isEmpty
        }
        |> take(1)
        |> map { list -> [RealGramChatSummary] in
            var result: [RealGramChatSummary] = []
            for item in list.items.reversed() {
                guard let peer = item.renderedPeer.peer else {
                    continue
                }
                result.append(RealGramChatSummary(peer: peer, lastMessage: item.messages.last, unreadCount: Int(item.readCounters?.count ?? 0), isMuted: item.isMuted))
            }
            return result
        }
    }

    /// RealGram: every person with a chat (archived ones too) and when its last message came. Missing parts of the
    /// chat list are fetched; after 20 s whatever is stored is given.
    func realGramPrivateChats() -> Signal<[(peer: EnginePeer, timestamp: Int32)], NoError> {
        let account = self.account
        func chats(_ groupId: PeerGroupId) -> Signal<[(peer: EnginePeer, timestamp: Int32)], NoError> {
            guard let viewTracker = account.viewTracker else {
                return .single([])
            }
            let views = viewTracker.tailChatListView(groupId: groupId, count: 1000)
            |> map { view, _ -> (chats: [(peer: EnginePeer, timestamp: Int32)], hasHoles: Bool) in
                var result: [(peer: EnginePeer, timestamp: Int32)] = []
                var hasHoles = false
                for entry in view.entries {
                    switch entry {
                    case let .MessageEntry(data):
                        if let peer = data.renderedPeer.peer, peer.id.namespace == Namespaces.Peer.CloudUser {
                            result.append((EnginePeer(peer), data.index.messageIndex.timestamp))
                        }
                    case .HoleEntry:
                        hasHoles = true
                    }
                }
                return (result, hasHoles)
            }
            let stored: Signal<[(peer: EnginePeer, timestamp: Int32)], NoError> = views
            |> take(1)
            |> map { $0.chats }
            return views
            |> filter { !$0.hasHoles }
            |> take(1)
            |> map { $0.chats }
            |> timeout(20.0, queue: Queue.concurrentDefaultQueue(), alternate: stored)
        }
        return combineLatest(chats(.root), chats(Namespaces.PeerGroup.archive))
        |> take(1)
        |> map { root, archive -> [(peer: EnginePeer, timestamp: Int32)] in
            return root + archive
        }
    }

    /// RealGram: 100 messages of a chat older than `offsetId`, or than `offsetDate` when it is 0. Nothing is stored.
    /// nil when the server does not answer in a minute; a flood wait is waited out.
    func realGramHistoryPage(peerId: EnginePeer.Id, offsetId: Int32, offsetDate: Int32) -> Signal<RealGramHistoryPage?, NoError> {
        let account = self.account
        return account.postbox.transaction { transaction -> Api.InputPeer? in
            guard let peer = transaction.getPeer(peerId) else {
                return nil
            }
            return apiInputPeer(peer)
        }
        |> mapToSignal { inputPeer -> Signal<RealGramHistoryPage?, NoError> in
            guard let inputPeer else {
                return .single(nil)
            }
            return account.network.request(Api.functions.messages.getHistory(peer: inputPeer, offsetId: offsetId, offsetDate: offsetDate, addOffset: 0, limit: 100, maxId: 0, minId: 0, hash: 0))
            |> map { result -> RealGramHistoryPage? in
                let messages: [Api.Message]
                switch result {
                case let .messages(data):
                    messages = data.messages
                case let .messagesSlice(data):
                    messages = data.messages
                case let .channelMessages(data):
                    messages = data.messages
                case .messagesNotModified:
                    messages = []
                }
                var entries: [RealGramHistoryPage.Entry] = []
                var lastId: Int32?
                for message in messages {
                    switch message {
                    case let .message(data):
                        lastId = min(lastId ?? data.id, data.id)
                        let (kind, duration) = realGramHistoryKind(data.media)
                        entries.append(RealGramHistoryPage.Entry(timestamp: data.date, isOwn: (data.flags & (1 << 1)) != 0, isForwarded: data.fwdFrom != nil, kind: kind, duration: duration, text: data.message))
                    case let .messageService(data):
                        lastId = min(lastId ?? data.id, data.id)
                        // Of the service messages only calls are something people did together.
                        if case let .messageActionPhoneCall(call) = data.action {
                            entries.append(RealGramHistoryPage.Entry(timestamp: data.date, isOwn: (data.flags & (1 << 1)) != 0, isForwarded: false, kind: .call, duration: Int(call.duration ?? 0), text: ""))
                        }
                    case let .messageEmpty(data):
                        lastId = min(lastId ?? data.id, data.id)
                    }
                }
                return RealGramHistoryPage(entries: entries, nextOffsetId: lastId)
            }
            |> `catch` { _ -> Signal<RealGramHistoryPage?, NoError> in
                return .single(nil)
            }
            |> timeout(60.0, queue: Queue.concurrentDefaultQueue(), alternate: .single(nil))
        }
    }

    /// RealGram: how many messages of a chat the server counts since `minDate` (until `maxDate`); nil when it does not
    /// answer in 20 s.
    func realGramMessageCount(peerId: EnginePeer.Id, minDate: Int32?, maxDate: Int32?) -> Signal<Int?, NoError> {
        return self.searchMessages(location: .peer(peerId: peerId, fromId: nil, tags: nil, reactions: nil, threadId: nil, minDate: minDate, maxDate: maxDate), query: "", state: nil, limit: 1)
        |> take(1)
        |> map { result, _ -> Int? in
            return Int(result.totalCount)
        }
        |> timeout(20.0, queue: Queue.concurrentDefaultQueue(), alternate: .single(nil))
    }

    /// RealGram: keeps translations made by the user's own AI on the messages, where Telegram keeps its own.
    func realGramStoreTranslations(_ translations: [EngineMessage.Id: (text: String, entities: [MessageTextEntity])], toLang: String) -> Signal<Never, NoError> {
        return self.account.postbox.transaction { transaction -> Void in
            for (messageId, translation) in translations {
                let updatedAttribute = TranslationMessageAttribute(text: translation.text, entities: translation.entities, toLang: toLang)
                transaction.updateMessage(messageId, update: { currentMessage in
                    let storeForwardInfo = currentMessage.forwardInfo.flatMap(StoreMessageForwardInfo.init)
                    var attributes = currentMessage.attributes.filter { !($0 is TranslationMessageAttribute) }
                    attributes.append(updatedAttribute)
                    return .update(StoreMessage(id: currentMessage.id, customStableId: nil, globallyUniqueId: currentMessage.globallyUniqueId, groupingKey: currentMessage.groupingKey, threadId: currentMessage.threadId, timestamp: currentMessage.timestamp, flags: StoreMessageFlags(currentMessage.flags), tags: currentMessage.tags, globalTags: currentMessage.globalTags, localTags: currentMessage.localTags, forwardInfo: storeForwardInfo, authorId: currentMessage.author?.id, text: currentMessage.text, attributes: attributes, media: currentMessage.media))
                })
            }
        }
        |> ignoreValues
    }
}
