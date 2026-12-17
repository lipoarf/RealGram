import Foundation

/// The texts the AI's auto-reply sent, per chat (the newest 300), so RealGram can tell them from what the user wrote
/// by hand: the user's style is measured on their own messages only, and the auto-reply keeps out of a chat the user
/// is writing in themselves.
public final class RealGramAIAutoReplyLog: @unchecked Sendable {
    public static let shared = RealGramAIAutoReplyLog(defaults: RealGramSettings.sharedDefaults())

    private static let limit = 300

    private let defaults: UserDefaults
    private let lock = NSLock()
    private var cache: [String: [String]] = [:]

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    private func key(accountPeerId: Int64, peerId: Int64) -> String {
        return "realgram.ai.autoReplyLog.\(accountPeerId).\(peerId)"
    }

    private static func normalized(_ text: String) -> String {
        return text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    private func load(_ key: String) -> [String] {
        if let cached = self.cache[key] {
            return cached
        }
        let stored = self.defaults.stringArray(forKey: key) ?? []
        self.cache[key] = stored
        return stored
    }

    public func record(accountPeerId: Int64, peerId: Int64, text: String) {
        self.lock.lock()
        defer { self.lock.unlock() }
        let key = self.key(accountPeerId: accountPeerId, peerId: peerId)
        var texts = self.load(key)
        texts.append(RealGramAIAutoReplyLog.normalized(text))
        if texts.count > RealGramAIAutoReplyLog.limit {
            texts.removeFirst(texts.count - RealGramAIAutoReplyLog.limit)
        }
        self.cache[key] = texts
        self.defaults.set(texts, forKey: key)
    }

    /// Whether the auto-reply sent this text in this chat.
    public func contains(accountPeerId: Int64, peerId: Int64, text: String) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        let normalized = RealGramAIAutoReplyLog.normalized(text)
        return self.load(self.key(accountPeerId: accountPeerId, peerId: peerId)).contains(normalized)
    }
}
