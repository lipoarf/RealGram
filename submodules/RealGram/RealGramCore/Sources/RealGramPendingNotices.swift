import Foundation

/// Chats owed a deletion notice, kept in the shared defaults: a deletion the notification extension replays while
/// the app is closed is noticed by the app at its next start.
public final class RealGramPendingNotices: @unchecked Sendable {
    /// The queue of one account's chats (peer ids are per account: a chat with the same user is another chat in
    /// another account).
    public static func forAccount(accountPeerKey: Int64, defaults: UserDefaults = RealGramSettings.sharedDefaults()) -> RealGramPendingNotices {
        return RealGramPendingNotices(defaults: defaults, key: "realgram.pendingNotices.\(accountPeerKey)")
    }

    /// Posted in this process after `add`.
    public static let didChangeNotification = Notification.Name("realgram.pendingNoticesChanged")

    private let key: String
    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults, key: String = "realgram.pendingNotices") {
        self.defaults = defaults
        self.key = key
    }

    public func add(peerKey: Int64) {
        self.lock.lock()
        var keys = self.stored()
        if !keys.contains(peerKey) {
            keys.append(peerKey)
            self.defaults.set(keys.map { NSNumber(value: $0) }, forKey: self.key)
        }
        self.lock.unlock()
        NotificationCenter.default.post(name: RealGramPendingNotices.didChangeNotification, object: self)
    }

    /// The owed chats, each once; clears them.
    public func drain() -> [Int64] {
        self.lock.lock()
        defer { self.lock.unlock() }
        let keys = self.stored()
        self.defaults.removeObject(forKey: self.key)
        return keys
    }

    private func stored() -> [Int64] {
        guard let numbers = self.defaults.array(forKey: self.key) as? [NSNumber] else {
            return []
        }
        return numbers.map { $0.int64Value }
    }
}
