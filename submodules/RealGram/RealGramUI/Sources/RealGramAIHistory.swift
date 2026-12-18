import Foundation
import SwiftSignalKit
import TelegramCore
import AccountContext
import RealGramCore

extension EngineMessage {
    /// Set on RealGram's kept copy of a message someone deleted. The copy has a local id of its own, which may be the
    /// same number as some other message's: the AI is only ever told the id the message had.
    var realGramDeleted: RealGramDeletedMessageAttribute? {
        return self._asMessage().realGramDeletedAttribute
    }
}

/// How the AI reads chats past what is on screen: any number of a chat's messages, messages before one it has seen,
/// and searches by words, sender and date, in one chat or in all of them. Every signal gives messages oldest first and
/// completes; the server is asked page by page (100 messages a page), each page given up after 20 s.
enum RealGramAIHistory {
    /// The most a view of stored and fetched messages gives in one go; past it the server's search pages.
    private static let viewLimit = 200
    private static let pageSize: Int32 = 100

    /// `messages` with the kept copies of the ones deleted among them, each at its place in time and in place of its
    /// original; with `toNewest` also of those after the last one.
    static func withDeleted(context: AccountContext, peerId: EnginePeer.Id, messages: [EngineMessage], toNewest: Bool) -> Signal<[EngineMessage], NoError> {
        return context.engine.messages.realGramDeletedMessages(peerId: peerId, limit: 500)
        |> map { copies -> [EngineMessage] in
            let first = messages.first?.timestamp ?? 0
            let last = toNewest ? Int32.max : (messages.last?.timestamp ?? 0)
            let deleted = copies.map { EngineMessage($0) }.filter { $0.timestamp >= first && $0.timestamp <= last }
            let originalIds = Set(deleted.compactMap { $0.realGramDeleted?.originalId })
            return RealGramAIHistory.merged(messages.filter { $0.realGramDeleted == nil && !originalIds.contains($0.id) } + deleted)
        }
    }

    /// A chat's last `limit` messages, the kept copies of deleted ones among them.
    static func recent(context: AccountContext, peerId: EnginePeer.Id, limit: Int) -> Signal<[EngineMessage], NoError> {
        return RealGramAIHistory.recentStored(context: context, peerId: peerId, limit: limit)
        |> mapToSignal { messages -> Signal<[EngineMessage], NoError> in
            return RealGramAIHistory.withDeleted(context: context, peerId: peerId, messages: messages, toNewest: true)
        }
    }

    private static func recentStored(context: AccountContext, peerId: EnginePeer.Id, limit: Int) -> Signal<[EngineMessage], NoError> {
        let first = context.engine.messages.realGramRecentMessages(peerId: peerId, limit: min(limit, RealGramAIHistory.viewLimit))
        |> take(1)
        if limit <= RealGramAIHistory.viewLimit {
            return first
        }
        return first
        |> mapToSignal { messages -> Signal<[EngineMessage], NoError> in
            guard let oldest = messages.first, messages.count >= RealGramAIHistory.viewLimit else {
                return .single(messages)
            }
            return RealGramAIHistory.before(context: context, peerId: peerId, message: oldest, limit: limit - messages.count)
            |> map { older -> [EngineMessage] in
                return RealGramAIHistory.merged(older + messages)
            }
        }
    }

    /// Up to `limit` messages of a chat older than its message `beforeId`, the kept copies of deleted ones among them.
    static func before(context: AccountContext, peerId: EnginePeer.Id, beforeId: Int32, limit: Int) -> Signal<[EngineMessage], NoError> {
        return RealGramAIHistory.beforeStored(context: context, peerId: peerId, beforeId: beforeId, limit: limit)
        |> mapToSignal { messages -> Signal<[EngineMessage], NoError> in
            if messages.isEmpty {
                return .single([])
            }
            return RealGramAIHistory.withDeleted(context: context, peerId: peerId, messages: messages, toNewest: false)
        }
    }

    private static func beforeStored(context: AccountContext, peerId: EnginePeer.Id, beforeId: Int32, limit: Int) -> Signal<[EngineMessage], NoError> {
        let messageId = EngineMessage.Id(peerId: peerId, namespace: Namespaces.Message.Cloud, id: beforeId)
        return context.engine.data.get(TelegramEngine.EngineData.Item.Messages.Message(id: messageId))
        |> take(1)
        |> mapToSignal { message -> Signal<[EngineMessage], NoError> in
            if let message {
                return RealGramAIHistory.before(context: context, peerId: peerId, message: message, limit: limit)
            }
            return RealGramAIHistory.search(context: context, location: RealGramAIHistory.peerLocation(peerId, fromId: nil, minDate: nil, maxDate: nil), query: "", limit: limit, keep: { $0.id.id < beforeId })
        }
    }

    private static func before(context: AccountContext, peerId: EnginePeer.Id, message: EngineMessage, limit: Int) -> Signal<[EngineMessage], NoError> {
        // The server's max_date is inclusive: messages of the same second come too, and the id drops them.
        let beforeId = message.id.id
        return RealGramAIHistory.search(context: context, location: RealGramAIHistory.peerLocation(peerId, fromId: nil, minDate: nil, maxDate: message.timestamp + 1), query: "", limit: limit, keep: { $0.id.id < beforeId })
    }

    /// Messages of one chat with `query` in them (any message when empty), from one sender and between two dates when
    /// given: the newest `limit`.
    static func searchChat(context: AccountContext, peerId: EnginePeer.Id, query: String, fromId: EnginePeer.Id?, minDate: Int32?, maxDate: Int32?, limit: Int) -> Signal<[EngineMessage], NoError> {
        return RealGramAIHistory.search(context: context, location: RealGramAIHistory.peerLocation(peerId, fromId: fromId, minDate: minDate, maxDate: maxDate), query: query, limit: limit, keep: { _ in true })
    }

    /// Messages in all of the account's chats with `query` in them: the newest `limit`.
    static func searchAll(context: AccountContext, query: String, minDate: Int32?, maxDate: Int32?, limit: Int) -> Signal<[EngineMessage], NoError> {
        return RealGramAIHistory.search(context: context, location: .general(scope: .everywhere, groupId: nil, tags: nil, minDate: minDate, maxDate: maxDate, folderId: nil, communityId: nil), query: query, limit: limit, keep: { _ in true })
    }

    private static func peerLocation(_ peerId: EnginePeer.Id, fromId: EnginePeer.Id?, minDate: Int32?, maxDate: Int32?) -> SearchMessagesLocation {
        return .peer(peerId: peerId, fromId: fromId, tags: nil, reactions: nil, threadId: nil, minDate: minDate, maxDate: maxDate)
    }

    private static func search(context: AccountContext, location: SearchMessagesLocation, query: String, limit: Int, keep: @escaping (EngineMessage) -> Bool) -> Signal<[EngineMessage], NoError> {
        let limit = max(1, limit)
        // A page of 100 asks the server once; this caps a whole read at 60 of them.
        let maxPages = min(60, limit / Int(RealGramAIHistory.pageSize) + 2)
        return RealGramAIHistory.pages(context: context, location: location, query: query, limit: limit, keep: keep, state: nil, previousCount: -1, pagesLeft: maxPages)
        |> map { messages -> [EngineMessage] in
            let sorted = RealGramAIHistory.merged(messages)
            return Array(sorted.suffix(limit))
        }
    }

    private static func pages(context: AccountContext, location: SearchMessagesLocation, query: String, limit: Int, keep: @escaping (EngineMessage) -> Bool, state: SearchMessagesState?, previousCount: Int, pagesLeft: Int) -> Signal<[EngineMessage], NoError> {
        let page: Signal<(SearchMessagesResult, SearchMessagesState)?, NoError> = context.engine.messages.searchMessages(location: location, query: query, state: state, limit: RealGramAIHistory.pageSize)
        |> take(1)
        |> map { value -> (SearchMessagesResult, SearchMessagesState)? in
            return value
        }
        |> timeout(20.0, queue: Queue.concurrentDefaultQueue(), alternate: .single(nil))
        return page
        |> mapToSignal { value -> Signal<[EngineMessage], NoError> in
            guard let value else {
                return .single([])
            }
            let result = value.0
            let updatedState = value.1
            // The result holds every page so far.
            let all = result.messages.map { EngineMessage($0) }
            let kept = all.filter(keep)
            if result.completed || kept.count >= limit || pagesLeft <= 1 || all.count <= previousCount {
                return .single(kept)
            }
            return RealGramAIHistory.pages(context: context, location: location, query: query, limit: limit, keep: keep, state: updatedState, previousCount: all.count, pagesLeft: pagesLeft - 1)
            |> map { more -> [EngineMessage] in
                return more.isEmpty ? kept : more
            }
        }
    }

    /// Oldest first, each message once.
    static func merged(_ messages: [EngineMessage]) -> [EngineMessage] {
        var seen = Set<EngineMessage.Id>()
        var result: [EngineMessage] = []
        for message in messages.sorted(by: { $0.index < $1.index }) {
            if seen.insert(message.id).inserted {
                result.append(message)
            }
        }
        return result
    }

    /// "2026-12-18" or "18.12.2026" (a day's start, or with `endOfDay` its end), as a timestamp in the phone's time zone.
    static func date(_ value: Any?, endOfDay: Bool) -> Int32? {
        guard let string = (value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !string.isEmpty else {
            return nil
        }
        for format in ["yyyy-MM-dd HH:mm", "yyyy-MM-dd", "dd.MM.yyyy HH:mm", "dd.MM.yyyy"] {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = format
            if let date = formatter.date(from: string) {
                var timestamp = date.timeIntervalSince1970
                if endOfDay && !format.contains("HH") {
                    timestamp += 24 * 60 * 60 - 1
                }
                return Int32(timestamp)
            }
        }
        return nil
    }
}
