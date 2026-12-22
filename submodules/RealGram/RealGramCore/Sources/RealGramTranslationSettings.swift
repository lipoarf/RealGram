import Foundation

/// The chats translated live by the AI, with the other side's language in each. Per account, in the app group's
/// defaults.
public final class RealGramTranslationSettings: @unchecked Sendable {
    public struct Chat: Codable, Equatable {
        public var isOn: Bool
        /// A language code: "en", "tr".
        public var language: String
        public var translatesIncoming: Bool
        public var translatesOutgoing: Bool

        public init(isOn: Bool, language: String, translatesIncoming: Bool = true, translatesOutgoing: Bool = true) {
            self.isOn = isOn
            self.language = language
            self.translatesIncoming = translatesIncoming
            self.translatesOutgoing = translatesOutgoing
        }
    }

    public static let shared = RealGramTranslationSettings(defaults: RealGramSettings.sharedDefaults())
    /// Posted on the main queue after every change.
    public static let didChangeNotification = Notification.Name("realgram.translationChanged")

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    private func load(_ accountPeerId: Int64) -> [String: Chat] {
        guard let data = self.defaults.data(forKey: "realgram.translation.\(accountPeerId)") else {
            return [:]
        }
        return (try? JSONDecoder().decode([String: Chat].self, from: data)) ?? [:]
    }

    public func chat(accountPeerId: Int64, peerId: Int64) -> Chat? {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.load(accountPeerId)["\(peerId)"]
    }

    public func chats(accountPeerId: Int64) -> [Int64: Chat] {
        self.lock.lock()
        defer { self.lock.unlock() }
        var result: [Int64: Chat] = [:]
        for (key, chat) in self.load(accountPeerId) {
            if let peerId = Int64(key) {
                result[peerId] = chat
            }
        }
        return result
    }

    public func set(accountPeerId: Int64, peerId: Int64, chat: Chat?) {
        self.lock.lock()
        var chats = self.load(accountPeerId)
        chats["\(peerId)"] = chat
        if let data = try? JSONEncoder().encode(chats) {
            self.defaults.set(data, forKey: "realgram.translation.\(accountPeerId)")
        }
        self.lock.unlock()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: RealGramTranslationSettings.didChangeNotification, object: nil)
        }
    }
}
