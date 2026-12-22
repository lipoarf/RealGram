import Foundation

public struct RealGramSettingsValues: Equatable {
    public var saveDeletedMessages: Bool
    public var saveDeletedMedia: Bool
    public var saveEditHistory: Bool
    public var sendDeletionNotice: Bool
    public var sendDeletionNoticeInGroups: Bool

    /// Ghost mode's one switch: off, nothing below hides anything.
    public var ghostEnabled: Bool
    /// What ghost mode hides while it is on.
    public var ghostHidesReadReceipts: Bool
    public var ghostHidesOnline: Bool
    public var ghostHidesTyping: Bool
    public var ghostHidesStoryViews: Bool

    /// Copy-protected chats: save, copy and forward anyway (a forward goes out as a copy).
    public var bypassCopyProtection: Bool

    /// Notifications without push: RealGram stays alive in the background (silent audio), keeps its connection and
    /// posts a notification for each new message itself. A re-signed build gets no push from Telegram's servers.
    public var backgroundNotifications: Bool
    /// In Low Power Mode RealGram sleeps in the background like any other app, without `backgroundNotifications`.
    public var backgroundSleepsInLowPower: Bool

    /// Days the kept copies of deleted messages and earlier texts stay, 0 for ever.
    public var keepDeletedDays: Int

    /// Self-destructing and view-once media stay: they open like any other media, as many times as wanted, and the
    /// sender is not told they were opened.
    public var keepSelfDestructingMedia: Bool
    /// No sponsored messages in channels.
    public var hideSponsoredMessages: Bool
    /// Chats pinned past the server's limit stay pinned on this device.
    public var unlimitedPins: Bool
    /// Profiles open on the new profile screen (Profile v2).
    public var profileV2Style: Bool
    /// The Settings tab in the new profile style (Settings v2), from the next launch.
    public var settingsV2Style: Bool
    /// Chat v2: messages fly in on springs when sent, and RealGram's chat touches.
    public var chatV2Style: Bool
    /// Chat list v2 whatever the server says (it can switch v2 off for everybody), from the next launch.
    public var chatListV2Style: Bool

    public static let defaults = RealGramSettingsValues(
        saveDeletedMessages: true,
        saveDeletedMedia: true,
        saveEditHistory: true,
        sendDeletionNotice: true,
        sendDeletionNoticeInGroups: false,
        ghostEnabled: false,
        ghostHidesReadReceipts: true,
        ghostHidesOnline: true,
        ghostHidesTyping: true,
        ghostHidesStoryViews: true,
        bypassCopyProtection: true,
        backgroundNotifications: true,
        backgroundSleepsInLowPower: false,
        keepDeletedDays: 0,
        keepSelfDestructingMedia: true,
        hideSponsoredMessages: true,
        unlimitedPins: true,
        profileV2Style: true,
        settingsV2Style: true,
        chatV2Style: true,
        chatListV2Style: true
    )

    /// No "read" receipts, no "listened" marks for voice and video messages.
    public var ghostNoReadReceipts: Bool {
        return self.ghostEnabled && self.ghostHidesReadReceipts
    }

    public var ghostNoOnline: Bool {
        return self.ghostEnabled && self.ghostHidesOnline
    }

    public var ghostNoTyping: Bool {
        return self.ghostEnabled && self.ghostHidesTyping
    }

    /// Stories are not reported as viewed.
    public var ghostNoStoryViews: Bool {
        return self.ghostEnabled && self.ghostHidesStoryViews
    }

    public var isGhostActive: Bool {
        return self.ghostNoReadReceipts || self.ghostNoOnline || self.ghostNoTyping || self.ghostNoStoryViews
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
        static let ghostEnabled = "realgram.ghost.enabled"
        static let ghostHidesReadReceipts = "realgram.ghost.readReceipts"
        static let ghostHidesOnline = "realgram.ghost.online"
        static let ghostHidesTyping = "realgram.ghost.typing"
        static let ghostHidesStoryViews = "realgram.ghost.storyViews"
        static let bypassCopyProtection = "realgram.bypassCopyProtection"
        static let backgroundNotifications = "realgram.backgroundNotifications"
        static let backgroundSleepsInLowPower = "realgram.backgroundSleepsInLowPower"
        static let backgroundSkippedAccounts = "realgram.backgroundSkippedAccounts"
        static let keepDeletedDays = "realgram.keepDeletedDays"
        static let keepSelfDestructingMedia = "realgram.keepSelfDestructingMedia"
        static let hideSponsoredMessages = "realgram.hideSponsoredMessages"
        static let unlimitedPins = "realgram.unlimitedPins"
        static let profileV2Style = "realgram.style.profileV2"
        static let settingsV2Style = "realgram.style.settingsV2"
        static let chatV2Style = "realgram.style.chatV2"
        static let chatListV2Style = "realgram.style.chatListV2"

        /// Before the one switch each part was a switch of its own; read once, to carry them over.
        static let legacyGhostNoReadReceipts = "realgram.ghostNoReadReceipts"
        static let legacyGhostNoOnline = "realgram.ghostNoOnline"
        static let legacyGhostNoTyping = "realgram.ghostNoTyping"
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

    /// Reads the stored values again, after a backup has replaced them.
    func reload() {
        let values = RealGramSettings.load(self.defaults)
        self.update { $0 = values }
    }

    /// Accounts (their peer ids) that sleep in the background: no connection and no notifications while RealGram is
    /// closed, which saves battery with several accounts. None by default.
    public var backgroundSkippedAccounts: Set<Int64> {
        return Set((self.defaults.stringArray(forKey: Key.backgroundSkippedAccounts) ?? []).compactMap { Int64($0) })
    }

    public func setSkippedInBackground(accountPeerId: Int64, _ value: Bool) {
        var accounts = self.backgroundSkippedAccounts
        if value {
            accounts.insert(accountPeerId)
        } else {
            accounts.remove(accountPeerId)
        }
        self.defaults.set(accounts.sorted().map { String($0) }, forKey: Key.backgroundSkippedAccounts)
        self.update { _ in }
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

        var ghostEnabled = d.ghostEnabled
        var ghostHidesReadReceipts = d.ghostHidesReadReceipts
        var ghostHidesOnline = d.ghostHidesOnline
        var ghostHidesTyping = d.ghostHidesTyping
        if defaults.object(forKey: Key.ghostEnabled) == nil {
            // Settings from before the one switch: a part that was on keeps ghost mode on with the same parts.
            let legacyReadReceipts = value(Key.legacyGhostNoReadReceipts, false)
            let legacyOnline = value(Key.legacyGhostNoOnline, false)
            let legacyTyping = value(Key.legacyGhostNoTyping, false)
            if legacyReadReceipts || legacyOnline || legacyTyping {
                ghostEnabled = true
                ghostHidesReadReceipts = legacyReadReceipts
                ghostHidesOnline = legacyOnline
                ghostHidesTyping = legacyTyping
            }
        } else {
            ghostEnabled = value(Key.ghostEnabled, d.ghostEnabled)
            ghostHidesReadReceipts = value(Key.ghostHidesReadReceipts, d.ghostHidesReadReceipts)
            ghostHidesOnline = value(Key.ghostHidesOnline, d.ghostHidesOnline)
            ghostHidesTyping = value(Key.ghostHidesTyping, d.ghostHidesTyping)
        }

        return RealGramSettingsValues(
            saveDeletedMessages: value(Key.saveDeletedMessages, d.saveDeletedMessages),
            saveDeletedMedia: value(Key.saveDeletedMedia, d.saveDeletedMedia),
            saveEditHistory: value(Key.saveEditHistory, d.saveEditHistory),
            sendDeletionNotice: value(Key.sendDeletionNotice, d.sendDeletionNotice),
            sendDeletionNoticeInGroups: value(Key.sendDeletionNoticeInGroups, d.sendDeletionNoticeInGroups),
            ghostEnabled: ghostEnabled,
            ghostHidesReadReceipts: ghostHidesReadReceipts,
            ghostHidesOnline: ghostHidesOnline,
            ghostHidesTyping: ghostHidesTyping,
            ghostHidesStoryViews: value(Key.ghostHidesStoryViews, d.ghostHidesStoryViews),
            bypassCopyProtection: value(Key.bypassCopyProtection, d.bypassCopyProtection),
            backgroundNotifications: value(Key.backgroundNotifications, d.backgroundNotifications),
            backgroundSleepsInLowPower: value(Key.backgroundSleepsInLowPower, d.backgroundSleepsInLowPower),
            keepDeletedDays: max(0, defaults.integer(forKey: Key.keepDeletedDays)),
            keepSelfDestructingMedia: value(Key.keepSelfDestructingMedia, d.keepSelfDestructingMedia),
            hideSponsoredMessages: value(Key.hideSponsoredMessages, d.hideSponsoredMessages),
            unlimitedPins: value(Key.unlimitedPins, d.unlimitedPins),
            profileV2Style: value(Key.profileV2Style, d.profileV2Style),
            settingsV2Style: value(Key.settingsV2Style, d.settingsV2Style),
            chatV2Style: value(Key.chatV2Style, d.chatV2Style),
            chatListV2Style: value(Key.chatListV2Style, d.chatListV2Style)
        )
    }

    private static func store(_ values: RealGramSettingsValues, _ defaults: UserDefaults) {
        defaults.set(values.saveDeletedMessages, forKey: Key.saveDeletedMessages)
        defaults.set(values.saveDeletedMedia, forKey: Key.saveDeletedMedia)
        defaults.set(values.saveEditHistory, forKey: Key.saveEditHistory)
        defaults.set(values.sendDeletionNotice, forKey: Key.sendDeletionNotice)
        defaults.set(values.sendDeletionNoticeInGroups, forKey: Key.sendDeletionNoticeInGroups)
        defaults.set(values.ghostEnabled, forKey: Key.ghostEnabled)
        defaults.set(values.ghostHidesReadReceipts, forKey: Key.ghostHidesReadReceipts)
        defaults.set(values.ghostHidesOnline, forKey: Key.ghostHidesOnline)
        defaults.set(values.ghostHidesTyping, forKey: Key.ghostHidesTyping)
        defaults.set(values.ghostHidesStoryViews, forKey: Key.ghostHidesStoryViews)
        defaults.set(values.bypassCopyProtection, forKey: Key.bypassCopyProtection)
        defaults.set(values.backgroundNotifications, forKey: Key.backgroundNotifications)
        defaults.set(values.backgroundSleepsInLowPower, forKey: Key.backgroundSleepsInLowPower)
        defaults.set(values.keepDeletedDays, forKey: Key.keepDeletedDays)
        defaults.set(values.keepSelfDestructingMedia, forKey: Key.keepSelfDestructingMedia)
        defaults.set(values.hideSponsoredMessages, forKey: Key.hideSponsoredMessages)
        defaults.set(values.unlimitedPins, forKey: Key.unlimitedPins)
        defaults.set(values.profileV2Style, forKey: Key.profileV2Style)
        defaults.set(values.settingsV2Style, forKey: Key.settingsV2Style)
        defaults.set(values.chatV2Style, forKey: Key.chatV2Style)
        defaults.set(values.chatListV2Style, forKey: Key.chatListV2Style)
    }
}
