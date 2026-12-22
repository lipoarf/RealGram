import Foundation

/// The watchdog's rules ("tell me when tickets appear") and what it found. Per account, in the app group's defaults.
public final class RealGramWatchdogStore: @unchecked Sendable {
    public struct Rule: Codable, Equatable {
        public var id: Int64
        /// The user's words.
        public var text: String
        /// Beginnings of words, any of which makes a message worth showing to the AI.
        public var stems: [String]
        /// One chat only; nil: all of them.
        public var peerId: Int64?
        public var isOn: Bool

        public init(id: Int64, text: String, stems: [String], peerId: Int64?, isOn: Bool) {
            self.id = id
            self.text = text
            self.stems = stems
            self.peerId = peerId
            self.isOn = isOn
        }
    }

    public struct Hit: Codable, Equatable {
        public var id: Int64
        public var ruleText: String
        public var peerId: Int64
        public var timestamp: Int32
        public var text: String
        public var reason: String
    }

    public static let shared = RealGramWatchdogStore(defaults: RealGramSettings.sharedDefaults())
    /// Posted on the main queue after every change.
    public static let didChangeNotification = Notification.Name("realgram.watchdogChanged")
    private static let maxHits = 100

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    private func load<T: Decodable>(_ key: String) -> [T] {
        guard let data = self.defaults.data(forKey: key) else {
            return []
        }
        return (try? JSONDecoder().decode([T].self, from: data)) ?? []
    }

    private func store<T: Encodable>(_ values: [T], _ key: String) {
        if let data = try? JSONEncoder().encode(values) {
            self.defaults.set(data, forKey: key)
        }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: RealGramWatchdogStore.didChangeNotification, object: nil)
        }
    }

    public func rules(accountPeerId: Int64) -> [Rule] {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.load("realgram.watchdog.rules.\(accountPeerId)")
    }

    /// Adds the rule, or replaces the one with its id.
    public func save(accountPeerId: Int64, rule: Rule) {
        self.lock.lock()
        defer { self.lock.unlock() }
        let key = "realgram.watchdog.rules.\(accountPeerId)"
        var rules: [Rule] = self.load(key)
        if let index = rules.firstIndex(where: { $0.id == rule.id }) {
            rules[index] = rule
        } else {
            rules.append(rule)
        }
        self.store(rules, key)
    }

    public func remove(accountPeerId: Int64, ruleId: Int64) {
        self.lock.lock()
        defer { self.lock.unlock() }
        let key = "realgram.watchdog.rules.\(accountPeerId)"
        var rules: [Rule] = self.load(key)
        rules.removeAll(where: { $0.id == ruleId })
        self.store(rules, key)
    }

    /// Oldest first.
    public func hits(accountPeerId: Int64) -> [Hit] {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.load("realgram.watchdog.hits.\(accountPeerId)")
    }

    public func addHit(accountPeerId: Int64, ruleText: String, peerId: Int64, text: String, reason: String) {
        self.lock.lock()
        defer { self.lock.unlock() }
        let key = "realgram.watchdog.hits.\(accountPeerId)"
        var hits: [Hit] = self.load(key)
        hits.append(Hit(id: (hits.last?.id ?? 0) + 1, ruleText: ruleText, peerId: peerId, timestamp: Int32(Date().timeIntervalSince1970), text: String(text.prefix(400)), reason: String(reason.prefix(300))))
        if hits.count > RealGramWatchdogStore.maxHits {
            hits.removeFirst(hits.count - RealGramWatchdogStore.maxHits)
        }
        self.store(hits, key)
    }

    public func clearHits(accountPeerId: Int64) {
        self.lock.lock()
        defer { self.lock.unlock() }
        let none: [Hit] = []
        self.store(none, "realgram.watchdog.hits.\(accountPeerId)")
    }

    /// Lowercased words with single spaces between and around them.
    private static func normalized(_ text: String) -> String {
        let words = text.lowercased().replacingOccurrences(of: "ё", with: "е").split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        return " " + words.joined(separator: " ") + " "
    }

    /// Whether a word of `text` begins with one of `stems`.
    public static func matches(_ text: String, stems: [String]) -> Bool {
        let text = RealGramWatchdogStore.normalized(text)
        return stems.contains(where: { stem in
            let stem = RealGramWatchdogStore.normalized(stem).dropLast()
            return stem.count > 2 && text.contains(stem)
        })
    }

    /// The words to look for as the user or the AI gave them: each once, at most 40.
    public static func cleanStems(_ values: [String]) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for value in values {
            let stem = RealGramWatchdogStore.normalized(value).trimmingCharacters(in: .whitespaces)
            if stem.count >= 2 && stem.count <= 40 && seen.insert(stem).inserted {
                result.append(stem)
            }
        }
        return Array(result.prefix(40))
    }

    /// The rule's own longer words without their endings, for when the AI can't be asked.
    public static func fallbackStems(_ text: String) -> [String] {
        let common: Set<String> = ["сообщи", "сообщить", "скажи", "напиши", "если", "когда", "появятся", "появится", "появились", "будет", "будут", "канале", "каналах", "чате", "чатах", "группе", "группах", "меня", "кто-то", "нибудь", "tell", "when", "someone", "anyone", "about", "appears", "appear", "channel", "channels", "chat", "chats", "group", "groups", "there", "notify"]
        let words = RealGramWatchdogStore.normalized(text).split(separator: " ").map { String($0) }.filter { $0.count >= 4 && !common.contains($0) }
        return RealGramWatchdogStore.cleanStems(words.map { $0.count >= 7 ? String($0.dropLast(2)) : ($0.count >= 5 ? String($0.dropLast()) : $0) })
    }
}
