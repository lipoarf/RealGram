import Foundation

/// What the AI remembers between conversations: short notes, about one chat or about the user in general (`peerId`
/// nil), per account, in the app group's defaults. The assistant saves them when asked ("remember that…") and every
/// prompt about that chat carries them, the auto-reply's included.
public final class RealGramAIMemory: @unchecked Sendable {
    public struct Note: Codable, Equatable {
        public var text: String
        public var timestamp: Int32
        /// The AI wrote it down by itself, from the chat; nil and false: the user asked for it.
        public var isAutomatic: Bool?
        /// Always in the prompts, and the last to go when there are too many.
        public var isPinned: Bool?

        public init(text: String, timestamp: Int32, isAutomatic: Bool? = nil, isPinned: Bool? = nil) {
            self.text = text
            self.timestamp = timestamp
            self.isAutomatic = isAutomatic
            self.isPinned = isPinned
        }
    }

    /// The AI's description of a chat: who is who and what is going on, kept by the AI itself from the chat's
    /// messages up to `lastMessageId`.
    public struct About: Codable, Equatable {
        public var text: String
        public var timestamp: Int32
        public var lastMessageId: Int32
        /// The user wrote or corrected this text: the AI's updates keep what it says.
        public var isEditedByUser: Bool?

        public init(text: String, timestamp: Int32, lastMessageId: Int32, isEditedByUser: Bool? = nil) {
            self.text = text
            self.timestamp = timestamp
            self.lastMessageId = lastMessageId
            self.isEditedByUser = isEditedByUser
        }
    }

    /// The most notes one chat (or the general list) keeps; past it the oldest the AI wrote by itself go, then the
    /// oldest of the user's, and pinned ones last.
    public static let maxNotes = 200
    /// How much of a chat's notes goes into a prompt (`promptNotes`): a longer one slows every answer down.
    public static let promptCharacters = 5000

    /// Posted on the main queue after every change.
    public static let didChangeNotification = Notification.Name("realgram.ai.memoryChanged")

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
        self.changed()
    }

    /// Later and never under the lock: whoever listens reads the memory at once.
    private func changed() {
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: RealGramAIMemory.didChangeNotification, object: nil)
        }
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

    /// The notes for a prompt, each with its number in the whole list: the pinned ones, then the user's, then the AI's
    /// own, newest first while they fit into `promptCharacters`; given in the list's order, with how many are left out.
    public func promptNotes(accountPeerId: Int64, peerId: Int64?) -> (notes: [(number: Int, note: Note)], omitted: Int) {
        let all = self.notes(accountPeerId: accountPeerId, peerId: peerId).enumerated().map { (number: $0.offset + 1, note: $0.element) }
        func rank(_ note: Note) -> Int {
            return note.isPinned == true ? 0 : (note.isAutomatic == true ? 2 : 1)
        }
        let byImportance = all.sorted(by: { lhs, rhs in
            let left = rank(lhs.note)
            let right = rank(rhs.note)
            return left != right ? left < right : lhs.number > rhs.number
        })
        var kept: [(number: Int, note: Note)] = []
        var total = 0
        for item in byImportance {
            total += item.note.text.count
            if total > RealGramAIMemory.promptCharacters && !kept.isEmpty {
                break
            }
            kept.append(item)
        }
        return (kept.sorted(by: { $0.number < $1.number }), all.count - kept.count)
    }

    /// Letters and digits only, for telling whether two notes say the same.
    private static func normalized(_ text: String) -> String {
        return String(text.lowercased().replacingOccurrences(of: "ё", with: "е").unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) })
    }

    /// The note to drop when there are too many: the oldest of the least important kind.
    private static func leastImportant(_ notes: [Note]) -> Int {
        return notes.firstIndex(where: { $0.isAutomatic == true && $0.isPinned != true }) ?? notes.firstIndex(where: { $0.isPinned != true }) ?? 0
    }

    /// Adds a note. One with the same text replaces the older one; one the AI wrote by itself never replaces the user's.
    public func add(accountPeerId: Int64, peerId: Int64?, text: String, isAutomatic: Bool = false) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = RealGramAIMemory.normalized(text)
        if normalized.isEmpty {
            return
        }
        self.lock.lock()
        defer { self.lock.unlock() }
        let key = self.key(accountPeerId: accountPeerId, peerId: peerId)
        var notes = self.load(key)
        let same = notes.filter { RealGramAIMemory.normalized($0.text) == normalized }
        if isAutomatic && !same.isEmpty {
            return
        }
        notes.removeAll(where: { RealGramAIMemory.normalized($0.text) == normalized })
        notes.append(Note(text: text, timestamp: Int32(Date().timeIntervalSince1970), isAutomatic: isAutomatic ? true : nil, isPinned: same.contains(where: { $0.isPinned == true }) ? true : nil))
        while notes.count > RealGramAIMemory.maxNotes {
            notes.remove(at: RealGramAIMemory.leastImportant(notes))
        }
        self.store(notes, key)
    }

    /// Puts `updated` in place of `note` (nil removes it). Found by what it is, not by its number: the AI may have
    /// changed the list since it was shown.
    public func replace(accountPeerId: Int64, peerId: Int64?, note: Note, with updated: Note?) {
        self.lock.lock()
        defer { self.lock.unlock() }
        let key = self.key(accountPeerId: accountPeerId, peerId: peerId)
        var notes = self.load(key)
        guard let index = notes.firstIndex(of: note) else {
            return
        }
        if let updated, !updated.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            notes[index] = updated
        } else {
            notes.remove(at: index)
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

    /// Replaces a chat's description; an empty text removes it. `lastMessageId` nil keeps the one it had. Once the user
    /// has put a hand to it, it stays marked so.
    public func setAbout(accountPeerId: Int64, peerId: Int64, text: String, lastMessageId: Int32?, isEditedByUser: Bool = false) {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let previous = self.about(accountPeerId: accountPeerId, peerId: peerId)
        self.lock.lock()
        defer { self.lock.unlock() }
        let key = self.aboutKey(accountPeerId: accountPeerId, peerId: peerId)
        let about = About(text: text, timestamp: Int32(Date().timeIntervalSince1970), lastMessageId: lastMessageId ?? previous?.lastMessageId ?? 0, isEditedByUser: isEditedByUser || previous?.isEditedByUser == true ? true : nil)
        if text.isEmpty {
            self.defaults.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(about) {
            self.defaults.set(data, forKey: key)
        }
        self.updateIndex(key: key, present: !text.isEmpty)
        self.changed()
    }

    /// The chats the account's memory has anything about.
    public func peerIds(accountPeerId: Int64) -> [Int64] {
        self.lock.lock()
        defer { self.lock.unlock() }
        let prefix = "realgram.ai.memory.\(accountPeerId)."
        var result = Set<Int64>()
        for key in self.defaults.stringArray(forKey: "realgram.ai.memory.index") ?? [] where key.hasPrefix(prefix) {
            // "<peer>", "<peer>.about" or "general".
            if let first = key.dropFirst(prefix.count).split(separator: ".").first, let peerId = Int64(first) {
                result.insert(peerId)
            }
        }
        return result.sorted()
    }

    /// Removes a chat's notes and its description.
    public func clearChat(accountPeerId: Int64, peerId: Int64) {
        self.clear(accountPeerId: accountPeerId, peerId: peerId)
        self.setAbout(accountPeerId: accountPeerId, peerId: peerId, text: "", lastMessageId: nil)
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
