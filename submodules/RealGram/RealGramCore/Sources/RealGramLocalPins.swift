import Foundation

/// Chats pinned on this device only, past the server's limit of pinned chats. Per account (its peer id) and per chat
/// list (the group's raw value: 0 for the main list, 1 for the archive). The server never hears of them: TelegramCore
/// keeps them in the pinned list whatever the server's list says (`realGramPinnedItemIds`).
public final class RealGramLocalPins: @unchecked Sendable {
    public static let shared = RealGramLocalPins(defaults: RealGramSettings.sharedDefaults())

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    private func key(accountPeerId: Int64, groupId: Int32) -> String {
        return "realgram.localPins.\(accountPeerId).\(groupId)"
    }

    private func load(_ key: String) -> [Int64] {
        guard let list = self.defaults.array(forKey: key) as? [String] else {
            return []
        }
        return list.compactMap { Int64($0) }
    }

    /// In the order they were pinned.
    public func peerIds(accountPeerId: Int64, groupId: Int32) -> [Int64] {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.load(self.key(accountPeerId: accountPeerId, groupId: groupId))
    }

    public func contains(accountPeerId: Int64, groupId: Int32, peerId: Int64) -> Bool {
        return self.peerIds(accountPeerId: accountPeerId, groupId: groupId).contains(peerId)
    }

    public func add(accountPeerId: Int64, groupId: Int32, peerId: Int64) {
        self.lock.lock()
        defer { self.lock.unlock() }
        let key = self.key(accountPeerId: accountPeerId, groupId: groupId)
        var list = self.load(key)
        if !list.contains(peerId) {
            list.append(peerId)
            self.defaults.set(list.map { String($0) }, forKey: key)
        }
    }

    public func remove(accountPeerId: Int64, groupId: Int32, peerId: Int64) {
        self.lock.lock()
        defer { self.lock.unlock() }
        let key = self.key(accountPeerId: accountPeerId, groupId: groupId)
        var list = self.load(key)
        if let index = list.firstIndex(of: peerId) {
            list.remove(at: index)
            self.defaults.set(list.map { String($0) }, forKey: key)
        }
    }
}
