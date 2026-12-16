import Foundation

/// One deletion notice per batch, at most one per chat per `minInterval`: deletions of a chat within `batchWindow`
/// of the first share its notice; deletions within `minInterval` of the last notice are kept silently.
public final class RealGramNoticeThrottle: @unchecked Sendable {
    private let batchWindow: Double
    private let minInterval: Double
    private let lock = NSLock()
    private var scheduled: [Int64: Double] = [:]
    private var lastSent: [Int64: Double] = [:]

    public init(batchWindow: Double = 3.0, minInterval: Double = 30.0) {
        self.batchWindow = batchWindow
        self.minInterval = minInterval
    }

    /// When to send this chat's notice, or nil when no new notice is due (one is already scheduled, or one was sent
    /// less than `minInterval` ago).
    public func register(peerKey: Int64, now: Double) -> Double? {
        self.lock.lock()
        defer { self.lock.unlock() }
        if self.scheduled[peerKey] != nil {
            return nil
        }
        if let lastSent = self.lastSent[peerKey], now < lastSent + self.minInterval {
            return nil
        }
        let fireAt = now + self.batchWindow
        self.scheduled[peerKey] = fireAt
        return fireAt
    }

    public func markSent(peerKey: Int64, at time: Double) {
        self.lock.lock()
        defer { self.lock.unlock() }
        self.scheduled.removeValue(forKey: peerKey)
        self.lastSent[peerKey] = time
    }
}
