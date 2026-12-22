import Foundation

/// What the auto-reply did and why, newest last: the messages it sent, the ones it left to the user, its errors. Per
/// account, the newest 200, in the app group's defaults. It is what the auto-reply's screen shows.
public final class RealGramAIAutoReplyJournal: @unchecked Sendable {
    public enum Kind: String, Codable {
        case sent
        /// Nothing needed an answer, or the user answered.
        case skipped
        /// Left to the user.
        case handoff
        case error
        /// Answered the other person, who had called the AI themselves (`RealGramGuestAI`).
        case guest
    }

    public struct Entry: Codable, Equatable {
        public var id: Int64
        public var peerId: Int64
        public var timestamp: Int32
        public var kind: Kind
        public var text: String
    }

    public static let shared = RealGramAIAutoReplyJournal(defaults: RealGramSettings.sharedDefaults())
    /// Posted on the main queue after every change.
    public static let didChangeNotification = Notification.Name("realgram.ai.autoReplyJournalChanged")
    private static let limit = 200

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    private func key(_ accountPeerId: Int64) -> String {
        return "realgram.ai.autoReplyJournal.\(accountPeerId)"
    }

    private func load(_ key: String) -> [Entry] {
        guard let data = self.defaults.data(forKey: key) else {
            return []
        }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    /// Oldest first.
    public func entries(accountPeerId: Int64) -> [Entry] {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.load(self.key(accountPeerId))
    }

    public func add(accountPeerId: Int64, peerId: Int64, kind: Kind, text: String) {
        self.lock.lock()
        let key = self.key(accountPeerId)
        var entries = self.load(key)
        entries.append(Entry(id: (entries.last?.id ?? 0) + 1, peerId: peerId, timestamp: Int32(Date().timeIntervalSince1970), kind: kind, text: String(text.prefix(500))))
        if entries.count > RealGramAIAutoReplyJournal.limit {
            entries.removeFirst(entries.count - RealGramAIAutoReplyJournal.limit)
        }
        if let data = try? JSONEncoder().encode(entries) {
            self.defaults.set(data, forKey: key)
        }
        self.lock.unlock()
        self.changed()
    }

    public func clear(accountPeerId: Int64) {
        self.lock.lock()
        self.defaults.removeObject(forKey: self.key(accountPeerId))
        self.lock.unlock()
        self.changed()
    }

    private func changed() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: RealGramAIAutoReplyJournal.didChangeNotification, object: nil)
        }
    }
}
