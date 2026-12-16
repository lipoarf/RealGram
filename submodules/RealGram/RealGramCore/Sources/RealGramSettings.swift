import Foundation

public struct RealGramSettingsValues: Equatable {
    public var saveDeletedMessages: Bool
    public var saveDeletedMedia: Bool
    public var saveEditHistory: Bool
    public var sendDeletionNotice: Bool
    public var sendDeletionNoticeInGroups: Bool
    public var ghostNoReadReceipts: Bool
    public var ghostNoOnline: Bool
    public var ghostNoTyping: Bool

    public static let defaults = RealGramSettingsValues(
        saveDeletedMessages: true,
        saveDeletedMedia: true,
        saveEditHistory: true,
        sendDeletionNotice: true,
        sendDeletionNoticeInGroups: false,
        ghostNoReadReceipts: false,
        ghostNoOnline: false,
        ghostNoTyping: false
    )

    public var isGhostActive: Bool {
        return self.ghostNoReadReceipts || self.ghostNoOnline || self.ghostNoTyping
    }
}

public final class RealGramDisposable {
    private let action: () -> Void
    private let lock = NSLock()
    private var disposed = false

    init(_ action: @escaping () -> Void) {
        self.action = action
    }

    public func dispose() {
        self.lock.lock()
        let wasDisposed = self.disposed
        self.disposed = true
        self.lock.unlock()
        if !wasDisposed {
            self.action()
        }
    }
}

/// RealGram's switches, stored in the app group's defaults (or the process's own when the build has no app group).
/// Read from any thread, including TelegramCore's state sync queue.
public final class RealGramSettings: @unchecked Sendable {
    private enum Key {
        static let saveDeletedMessages = "realgram.saveDeletedMessages"
        static let saveDeletedMedia = "realgram.saveDeletedMedia"
        static let saveEditHistory = "realgram.saveEditHistory"
        static let sendDeletionNotice = "realgram.sendDeletionNotice"
        static let sendDeletionNoticeInGroups = "realgram.sendDeletionNoticeInGroups"
        static let ghostNoReadReceipts = "realgram.ghostNoReadReceipts"
        static let ghostNoOnline = "realgram.ghostNoOnline"
        static let ghostNoTyping = "realgram.ghostNoTyping"
    }

    public static let shared = RealGramSettings(defaults: RealGramSettings.sharedDefaults())

    /// The app group's defaults: `group.<main app bundle id>`, from the app and from its extensions alike.
    public static func sharedDefaults() -> UserDefaults {
        guard var bundleId = Bundle.main.bundleIdentifier else {
            return .standard
        }
        if Bundle.main.bundleURL.pathExtension == "appex", let lastDot = bundleId.lastIndex(of: ".") {
            bundleId = String(bundleId[..<lastDot])
        }
        return UserDefaults(suiteName: "group.\(bundleId)") ?? .standard
    }

    private let defaults: UserDefaults
    private let lock = NSLock()
    private var current: RealGramSettingsValues
    private var observers: [Int: (RealGramSettingsValues) -> Void] = [:]
    private var nextObserverId = 0

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        self.current = RealGramSettings.load(defaults)
    }

    public var values: RealGramSettingsValues {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.current
    }

    public func update(_ f: (inout RealGramSettingsValues) -> Void) {
        self.lock.lock()
        var updated = self.current
        f(&updated)
        self.current = updated
        RealGramSettings.store(updated, self.defaults)
        let observers = Array(self.observers.values)
        self.lock.unlock()
        for observer in observers {
            observer(updated)
        }
    }

    /// Calls `f` with the current values at once and with every update after, until disposed.
    public func observe(_ f: @escaping (RealGramSettingsValues) -> Void) -> RealGramDisposable {
        self.lock.lock()
        let id = self.nextObserverId
        self.nextObserverId += 1
        self.observers[id] = f
        let current = self.current
        self.lock.unlock()
        f(current)
        return RealGramDisposable { [weak self] in
            guard let self else {
                return
            }
            self.lock.lock()
            self.observers.removeValue(forKey: id)
            self.lock.unlock()
        }
    }

    private static func load(_ defaults: UserDefaults) -> RealGramSettingsValues {
        let d = RealGramSettingsValues.defaults
        func value(_ key: String, _ fallback: Bool) -> Bool {
            return defaults.object(forKey: key) == nil ? fallback : defaults.bool(forKey: key)
        }
        return RealGramSettingsValues(
            saveDeletedMessages: value(Key.saveDeletedMessages, d.saveDeletedMessages),
            saveDeletedMedia: value(Key.saveDeletedMedia, d.saveDeletedMedia),
            saveEditHistory: value(Key.saveEditHistory, d.saveEditHistory),
            sendDeletionNotice: value(Key.sendDeletionNotice, d.sendDeletionNotice),
            sendDeletionNoticeInGroups: value(Key.sendDeletionNoticeInGroups, d.sendDeletionNoticeInGroups),
            ghostNoReadReceipts: value(Key.ghostNoReadReceipts, d.ghostNoReadReceipts),
            ghostNoOnline: value(Key.ghostNoOnline, d.ghostNoOnline),
            ghostNoTyping: value(Key.ghostNoTyping, d.ghostNoTyping)
        )
    }

    private static func store(_ values: RealGramSettingsValues, _ defaults: UserDefaults) {
        defaults.set(values.saveDeletedMessages, forKey: Key.saveDeletedMessages)
        defaults.set(values.saveDeletedMedia, forKey: Key.saveDeletedMedia)
        defaults.set(values.saveEditHistory, forKey: Key.saveEditHistory)
        defaults.set(values.sendDeletionNotice, forKey: Key.sendDeletionNotice)
        defaults.set(values.sendDeletionNoticeInGroups, forKey: Key.sendDeletionNoticeInGroups)
        defaults.set(values.ghostNoReadReceipts, forKey: Key.ghostNoReadReceipts)
        defaults.set(values.ghostNoOnline, forKey: Key.ghostNoOnline)
        defaults.set(values.ghostNoTyping, forKey: Key.ghostNoTyping)
    }
}
