import Foundation
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import LocalizedPeerData
import AccountContext
import RealGramCore

/// Counts a year of the user's private chats: the server says how many messages each has, and the newest ones of the
/// most active are read for the rest. Everything is worked out on the phone; the AI has no part in it.
enum RealGramRecapCounter {
    private static let maxChats = 30
    private static let sampledChats = 6
    private static let sampledMessages = 1000
    /// "Telegram", whose messages are sign-in codes.
    private static let serviceId: Int64 = 777000

    enum Progress {
        /// From 0 to 1.
        case counting(Double)
        case done(RealGramRecap)
    }

    private struct Counted {
        let peerId: EnginePeer.Id
        let title: String
        let count: Int
    }

    private struct Period {
        let year: Int
        let minDate: Int32
        let maxDate: Int32
    }

    /// The year it is about: this one, and in January the last.
    private static var year: Int {
        let calendar = Calendar(identifier: .gregorian)
        let now = Date()
        let year = calendar.component(.year, from: now)
        return calendar.component(.month, from: now) == 1 ? year - 1 : year
    }

    private static func key(_ context: AccountContext) -> String {
        return "realgram.recap.\(context.account.peerId.toInt64()).\(RealGramRecapCounter.year)"
    }

    static func saved(context: AccountContext) -> RealGramRecap? {
        guard let data = RealGramSettings.sharedDefaults().data(forKey: RealGramRecapCounter.key(context)) else {
            return nil
        }
        return try? JSONDecoder().decode(RealGramRecap.self, from: data)
    }

    static func save(context: AccountContext, recap: RealGramRecap) {
        if let data = try? JSONEncoder().encode(recap) {
            RealGramSettings.sharedDefaults().set(data, forKey: RealGramRecapCounter.key(context))
        }
    }

    static func count(context: AccountContext) -> Signal<Progress, NoError> {
        let year = RealGramRecapCounter.year
        let calendar = Calendar(identifier: .gregorian)
        let start = calendar.date(from: DateComponents(year: year, month: 1, day: 1)) ?? Date()
        let end = calendar.date(from: DateComponents(year: year + 1, month: 1, day: 1)) ?? Date()
        let period = Period(year: year, minDate: Int32(start.timeIntervalSince1970), maxDate: Int32(end.timeIntervalSince1970) - 1)
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let accountPeerId = context.account.peerId

        return context.engine.messages.realGramRecentChats(limit: 100)
        |> take(1)
        |> mapToSignal { chats -> Signal<Progress, NoError> in
            var peers: [(id: EnginePeer.Id, title: String)] = []
            for chat in chats {
                guard case let .user(user) = chat.peer, user.botInfo == nil, chat.peer.id != accountPeerId, chat.peer.id.id._internalGetInt64Value() != RealGramRecapCounter.serviceId else {
                    continue
                }
                if (chat.lastMessage?.timestamp ?? 0) >= period.minDate && peers.count < RealGramRecapCounter.maxChats {
                    peers.append((chat.peer.id, chat.peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)))
                }
            }
            return RealGramRecapCounter.countNext(context: context, period: period, peers: peers, counted: [])
        }
    }

    /// One request at a time: the server slows down whoever asks for many at once.
    private static func countNext(context: AccountContext, period: Period, peers: [(id: EnginePeer.Id, title: String)], counted: [Counted]) -> Signal<Progress, NoError> {
        if counted.count >= peers.count {
            let sorted = counted.filter { $0.count > 0 }.sorted(by: { $0.count > $1.count })
            return RealGramRecapCounter.readNext(context: context, period: period, counted: sorted, samples: [])
        }
        let peer = peers[counted.count]
        let progress: Signal<Progress, NoError> = .single(.counting(0.5 * Double(counted.count) / Double(peers.count)))
        let next: Signal<Progress, NoError> = context.engine.messages.realGramMessageCount(peerId: peer.id, minDate: period.minDate, maxDate: period.maxDate)
        |> mapToSignal { count -> Signal<Progress, NoError> in
            return RealGramRecapCounter.countNext(context: context, period: period, peers: peers, counted: counted + [Counted(peerId: peer.id, title: peer.title, count: count ?? 0)])
        }
        return progress |> then(next)
    }

    private static func readNext(context: AccountContext, period: Period, counted: [Counted], samples: [(title: String, messages: [RealGramRecap.Message])]) -> Signal<Progress, NoError> {
        let sampleCount = min(RealGramRecapCounter.sampledChats, counted.count)
        if samples.count >= sampleCount {
            return Signal { subscriber in
                var recap = RealGramRecap(year: period.year)
                recap.chats = counted.map { RealGramRecap.Chat(title: $0.title, count: $0.count) }
                recap.add(samples: samples)
                recap.createdAt = Int32(Date().timeIntervalSince1970)
                subscriber.putNext(.done(recap))
                subscriber.putCompletion()
                return EmptyDisposable
            }
            |> runOn(Queue.concurrentDefaultQueue())
        }
        let chat = counted[samples.count]
        let accountId = context.account.peerId.toInt64()
        let progress: Signal<Progress, NoError> = .single(.counting(0.5 + 0.5 * Double(samples.count) / Double(sampleCount)))
        let next: Signal<Progress, NoError> = RealGramAIHistory.searchChat(context: context, peerId: chat.peerId, query: "", fromId: nil, minDate: period.minDate, maxDate: period.maxDate, limit: RealGramRecapCounter.sampledMessages)
        |> take(1)
        |> mapToSignal { messages -> Signal<Progress, NoError> in
            let read = messages.sorted(by: { $0.index < $1.index }).map { message -> RealGramRecap.Message in
                let isOwn = !message.flags.contains(.Incoming)
                let isAutomatic = isOwn && RealGramAIAutoReplyLog.shared.contains(accountPeerId: accountId, peerId: chat.peerId.toInt64(), text: message.text)
                return RealGramRecap.Message(timestamp: message.timestamp, isOwn: isOwn, text: message.text, isAutomatic: isAutomatic)
            }
            return RealGramRecapCounter.readNext(context: context, period: period, counted: counted, samples: samples + [(title: chat.title, messages: read)])
        }
        return progress |> then(next)
    }
}
