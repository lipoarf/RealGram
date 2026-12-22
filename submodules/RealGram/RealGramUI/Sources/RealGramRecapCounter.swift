import Foundation
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import LocalizedPeerData
import AccountContext
import RealGramCore

/// Counts a year of the user's private chats: every message of it is read from the server, chat by chat, and nothing
/// but the numbers is kept. It goes on while RealGram runs, whether its screen is open or not, and goes on where it
/// stopped after a restart. Everything is worked out on the phone; the AI has no part in it. Main queue only.
final class RealGramRecapCounter {
    enum State: Equatable {
        case idle
        /// Finding out who the user talked to: from 0 to 1.
        case looking(Double)
        case reading(read: Int, total: Int)
        case done(RealGramRecap)
        case failed
    }

    private struct Chat {
        let peerId: EnginePeer.Id
        let title: String
        let expected: Int
    }

    /// "Telegram", whose messages are sign-in codes.
    private static let serviceId: Int64 = 777000
    private static let maxRetries = 3

    private static var counters: [Int64: RealGramRecapCounter] = [:]

    static func shared(context: AccountContext) -> RealGramRecapCounter {
        let accountId = context.account.peerId.toInt64()
        if let current = RealGramRecapCounter.counters[accountId], current.context === context {
            return current
        }
        let counter = RealGramRecapCounter(context: context)
        RealGramRecapCounter.counters[accountId] = counter
        return counter
    }

    /// The year it is about: this one, and in January the last.
    private static var currentYear: Int {
        let calendar = Calendar(identifier: .gregorian)
        let now = Date()
        let year = calendar.component(.year, from: now)
        return calendar.component(.month, from: now) == 1 ? year - 1 : year
    }

    private weak var context: AccountContext?
    private let accountId: Int64
    private let year: Int
    private let minDate: Int32
    private let maxDate: Int32
    private let work = MetaDisposable()
    private let statePromise = ValuePromise<State>(.idle, ignoreRepeated: true)
    private(set) var state: State = .idle {
        didSet {
            self.statePromise.set(self.state)
        }
    }

    private var tally: RealGramRecapTally
    private var pending: [Chat] = []
    private var messages: [RealGramRecap.Message] = []
    private var readBefore = 0
    private var total = 0
    private var retries = 0

    var stateSignal: Signal<State, NoError> {
        return self.statePromise.get()
    }

    private init(context: AccountContext) {
        self.context = context
        self.accountId = context.account.peerId.toInt64()
        self.year = RealGramRecapCounter.currentYear
        let calendar = Calendar(identifier: .gregorian)
        self.minDate = Int32((calendar.date(from: DateComponents(year: self.year, month: 1, day: 1)) ?? Date()).timeIntervalSince1970)
        self.maxDate = Int32((calendar.date(from: DateComponents(year: self.year + 1, month: 1, day: 1)) ?? Date()).timeIntervalSince1970)
        self.tally = RealGramRecapTally(year: self.year)
        if let data = RealGramSettings.sharedDefaults().data(forKey: self.key), let recap = try? JSONDecoder().decode(RealGramRecap.self, from: data) {
            self.state = .done(recap)
            // A property's observer does not run in an initializer.
            self.statePromise.set(self.state)
        }
    }

    deinit {
        self.work.dispose()
    }

    /// The recap counted before RealGram read whole years was kept without the "full".
    private var key: String {
        return "realgram.recap.full.\(self.accountId).\(self.year)"
    }

    private var tallyURL: URL? {
        guard let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        return folder.appendingPathComponent("realgram-recap-\(self.accountId)-\(self.year).json")
    }

    /// Counts unless it is counted or being counted; `again` counts anew.
    func start(again: Bool = false) {
        switch self.state {
        case .looking, .reading:
            return
        case let .done(recap):
            // Nothing found may only mean there was no connection.
            if !again && recap.total > 0 {
                return
            }
        case .idle, .failed:
            break
        }
        guard let context = self.context else {
            return
        }
        self.tally = RealGramRecapTally(year: self.year)
        if again {
            self.removeTally()
        } else if let url = self.tallyURL, let data = try? Data(contentsOf: url), let saved = try? JSONDecoder().decode(RealGramRecapTally.self, from: data) {
            self.tally = saved
        }
        self.pending = []
        self.messages = []
        self.readBefore = self.tally.recap.total
        self.total = self.readBefore
        self.retries = 0
        self.state = .looking(0.0)

        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let accountPeerId = context.account.peerId
        self.work.set((context.engine.messages.realGramPrivateChats()
        |> deliverOnMainQueue).startStrict(next: { [weak self] chats in
            guard let self else {
                return
            }
            var seen = Set<EnginePeer.Id>()
            var peers: [(id: EnginePeer.Id, title: String)] = []
            for chat in chats {
                guard case let .user(user) = chat.peer, user.botInfo == nil, user.id != accountPeerId, user.id.id._internalGetInt64Value() != RealGramRecapCounter.serviceId else {
                    continue
                }
                if chat.timestamp >= self.minDate && !self.tally.counted.contains(user.id.toInt64()) && seen.insert(user.id).inserted {
                    peers.append((user.id, chat.peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)))
                }
            }
            self.look(peers: peers, index: 0, found: [])
        }))
    }

    /// Asks how many messages each chat has, one request at a time: the server slows down whoever asks for many at once.
    private func look(peers: [(id: EnginePeer.Id, title: String)], index: Int, found: [Chat]) {
        guard let context = self.context else {
            return
        }
        if index >= peers.count {
            self.pending = found.sorted(by: { $0.expected > $1.expected })
            self.total += found.reduce(0) { $0 + $1.expected }
            self.readChat()
            return
        }
        self.state = .looking(Double(index) / Double(peers.count))
        let peer = peers[index]
        self.work.set((context.engine.messages.realGramMessageCount(peerId: peer.id, minDate: self.minDate, maxDate: self.maxDate - 1)
        |> take(1)
        |> deliverOnMainQueue).startStrict(next: { [weak self] count in
            // A chat the server did not count is still read.
            let chat = Chat(peerId: peer.id, title: peer.title, expected: count ?? 0)
            self?.look(peers: peers, index: index + 1, found: count == 0 ? found : found + [chat])
        }))
    }

    private func readChat() {
        guard let chat = self.pending.first else {
            self.finish()
            return
        }
        self.messages = []
        self.retries = 0
        self.readPage(chat: chat, offsetId: 0)
    }

    private func readPage(chat: Chat, offsetId: Int32) {
        guard let context = self.context else {
            return
        }
        self.state = .reading(read: self.readBefore + self.messages.count, total: max(self.total, self.readBefore + self.messages.count))
        let askedAt = CFAbsoluteTimeGetCurrent()
        self.work.set((context.engine.messages.realGramHistoryPage(peerId: chat.peerId, offsetId: offsetId, offsetDate: offsetId == 0 ? self.maxDate : 0)
        |> take(1)
        |> deliverOnMainQueue).startStrict(next: { [weak self] page in
            guard let self else {
                return
            }
            guard let page else {
                self.retries += 1
                if self.retries > RealGramRecapCounter.maxRetries {
                    if CFAbsoluteTimeGetCurrent() - askedAt > 30.0 {
                        // No connection: what is counted is kept, and the count goes on from here later.
                        self.pending = []
                        self.messages = []
                        self.state = .failed
                    } else {
                        // The server refuses this chat: it is left as read.
                        self.chatRead(chat, isComplete: false)
                    }
                } else {
                    self.work.set((Signal<Void, NoError>.single(Void())
                    |> delay(Double(self.retries) * 2.0, queue: Queue.mainQueue())).startStrict(next: { [weak self] _ in
                        self?.readPage(chat: chat, offsetId: offsetId)
                    }))
                }
                return
            }
            self.retries = 0
            var reachedStart = page.nextOffsetId == nil
            for entry in page.entries {
                if entry.timestamp < self.minDate {
                    reachedStart = true
                } else if entry.timestamp < self.maxDate {
                    // Only the user's own words are needed.
                    let isOwnText = entry.isOwn && !entry.isForwarded
                    let isAutomatic = isOwnText && !entry.text.isEmpty && RealGramAIAutoReplyLog.shared.contains(accountPeerId: self.accountId, peerId: chat.peerId.toInt64(), text: entry.text)
                    self.messages.append(RealGramRecap.Message(timestamp: entry.timestamp, isOwn: entry.isOwn, kind: entry.kind, duration: entry.duration, text: isOwnText ? entry.text : "", isAutomatic: isAutomatic))
                }
            }
            if let next = page.nextOffsetId, !reachedStart, offsetId == 0 || next < offsetId {
                self.readPage(chat: chat, offsetId: next)
            } else {
                self.chatRead(chat, isComplete: true)
            }
        }))
    }

    private func chatRead(_ chat: Chat, isComplete: Bool) {
        self.pending.removeFirst()
        let messages = Array(self.messages.reversed())
        self.messages = []
        self.readBefore += messages.count
        let tally = self.tally
        let url = self.tallyURL
        let counted: Signal<RealGramRecapTally, NoError> = Signal { subscriber in
            var tally = tally
            tally.add(peerId: chat.peerId.toInt64(), title: chat.title, messages: messages, isComplete: isComplete)
            if let url, let data = try? JSONEncoder().encode(tally) {
                try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: url, options: .atomic)
            }
            subscriber.putNext(tally)
            subscriber.putCompletion()
            return EmptyDisposable
        }
        |> runOn(Queue.concurrentDefaultQueue())
        self.work.set((counted
        |> deliverOnMainQueue).startStrict(next: { [weak self] tally in
            self?.tally = tally
            self?.readChat()
        }))
    }

    private func finish() {
        let recap = self.tally.finished(at: Int32(Date().timeIntervalSince1970))
        if recap.total > 0, let data = try? JSONEncoder().encode(recap) {
            RealGramSettings.sharedDefaults().set(data, forKey: self.key)
        }
        self.removeTally()
        self.tally = RealGramRecapTally(year: self.year)
        self.state = .done(recap)
    }

    private func removeTally() {
        if let url = self.tallyURL {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
