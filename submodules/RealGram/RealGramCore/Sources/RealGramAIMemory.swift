import Foundation

/// What the AI remembers between conversations: short notes, about one chat or about the user in general (`peerId`
/// nil), per account, in the app group's defaults. The assistant saves them when asked ("remember that…") and every
/// prompt about that chat carries them, the auto-reply's included.
public final class RealGramAIMemory: @unchecked Sendable {
    public struct Note: Codable, Equatable {
        public var text: String
        public var timestamp: Int32

        public init(text: String, timestamp: Int32) {
            self.text = text
            self.timestamp = timestamp
        }
    }

    /// The AI's description of a chat: who is who and what is going on, kept by the AI itself from the chat's
    /// messages up to `lastMessageId`.
    public struct About: Codable, Equatable {
        public var text: String
        public var timestamp: Int32
        public var lastMessageId: Int32

        public init(text: String, timestamp: Int32, lastMessageId: Int32) {
            self.text = text
            self.timestamp = timestamp
            self.lastMessageId = lastMessageId
        }
    }

    /// The most notes one chat (or the general list) keeps; past it the oldest go.
    public static let maxNotes = 50

    public static let shared = RealGramAIMemory(defaults: RealGramSettings.sharedDefaults())

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    private func key(accountPeerId: Int64, peerId: Int64?) -> String {
        if let peerId {
            return "realgram.ai.memory.\(accountPeerId).\(peerId)"
        } else {
            return "realgram.ai.memory.\(accountPeerId).general"
        }
    }

    private func load(_ key: String) -> [Note] {
        guard let data = self.defaults.data(forKey: key), let notes = try? JSONDecoder().decode([Note].self, from: data) else {
            return []
        }
        return notes
    }

    private func store(_ notes: [Note], _ key: String) {
        if notes.isEmpty {
            self.defaults.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(notes) {
            self.defaults.set(data, forKey: key)
        }
        self.updateIndex(key: key, present: !notes.isEmpty)
    }

    /// The keys that hold notes, so they can be counted and cleared without scanning the defaults.
    private func updateIndex(key: String, present: Bool) {
        var index = Set(self.defaults.stringArray(forKey: "realgram.ai.memory.index") ?? [])
        if present {
            index.insert(key)
        } else {
            index.remove(key)
        }
        self.defaults.set(Array(index).sorted(), forKey: "realgram.ai.memory.index")
    }

    public func notes(accountPeerId: Int64, peerId: Int64?) -> [Note] {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.load(self.key(accountPeerId: accountPeerId, peerId: peerId))
    }

    /// Adds a note; one with the same text replaces the older one.
    public func add(accountPeerId: Int64, peerId: Int64?, text: String) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            return
        }
        self.lock.lock()
        defer { self.lock.unlock() }
        let key = self.key(accountPeerId: accountPeerId, peerId: peerId)
        var notes = self.load(key).filter { $0.text.lowercased() != text.lowercased() }
        notes.append(Note(text: text, timestamp: Int32(Date().timeIntervalSince1970)))
        if notes.count > RealGramAIMemory.maxNotes {
            notes.removeFirst(notes.count - RealGramAIMemory.maxNotes)
        }
        self.store(notes, key)
    }

    /// Removes the note numbered `number` (from 1, as the notes are listed); false when there is none.
    @discardableResult
    public func remove(accountPeerId: Int64, peerId: Int64?, number: Int) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        let key = self.key(accountPeerId: accountPeerId, peerId: peerId)
        var notes = self.load(key)
        guard number >= 1 && number <= notes.count else {
            return false
        }
        notes.remove(at: number - 1)
        self.store(notes, key)
        return true
    }

    public func clear(accountPeerId: Int64, peerId: Int64?) {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.store([], self.key(accountPeerId: accountPeerId, peerId: peerId))
    }

    private func aboutKey(accountPeerId: Int64, peerId: Int64) -> String {
        return "realgram.ai.memory.\(accountPeerId).\(peerId).about"
    }

    public func about(accountPeerId: Int64, peerId: Int64) -> About? {
        self.lock.lock()
        defer { self.lock.unlock() }
        guard let data = self.defaults.data(forKey: self.aboutKey(accountPeerId: accountPeerId, peerId: peerId)) else {
            return nil
        }
        return try? JSONDecoder().decode(About.self, from: data)
    }

    /// Replaces a chat's description; an empty text removes it. `lastMessageId` nil keeps the one it had.
    public func setAbout(accountPeerId: Int64, peerId: Int64, text: String, lastMessageId: Int32?) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let previous = self.about(accountPeerId: accountPeerId, peerId: peerId)
        self.lock.lock()
        defer { self.lock.unlock() }
        let key = self.aboutKey(accountPeerId: accountPeerId, peerId: peerId)
        let about = About(text: text, timestamp: Int32(Date().timeIntervalSince1970), lastMessageId: lastMessageId ?? previous?.lastMessageId ?? 0)
        if text.isEmpty {
            self.defaults.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(about) {
            self.defaults.set(data, forKey: key)
        }
        self.updateIndex(key: key, present: !text.isEmpty)
    }

    /// Every note of an account, in all chats and the general list; a chat's description counts as one.
    public func count(accountPeerId: Int64) -> Int {
        self.lock.lock()
        defer { self.lock.unlock() }
        let prefix = "realgram.ai.memory.\(accountPeerId)."
        return (self.defaults.stringArray(forKey: "realgram.ai.memory.index") ?? []).filter { $0.hasPrefix(prefix) }.reduce(0) { $0 + ($1.hasSuffix(".about") ? 1 : self.load($1).count) }
    }

    public func clearAll(accountPeerId: Int64) {
        self.lock.lock()
        defer { self.lock.unlock() }
        let prefix = "realgram.ai.memory.\(accountPeerId)."
        for key in (self.defaults.stringArray(forKey: "realgram.ai.memory.index") ?? []) where key.hasPrefix(prefix) {
            self.store([], key)
        }
    }
}
