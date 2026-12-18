import Foundation

/// A post the channel autopilot wrote.
public struct RealGramAutopilotPost: Codable, Equatable {
    public enum State: Int, Codable {
        /// Waits for the user's word.
        case draft = 0
        /// Handed to Telegram: in the channel's scheduled messages, or published.
        case sent = 1
    }

    public var id: String
    /// The card's headline, and what the post is about.
    public var title: String
    /// The text, with **bold**; a poll's question.
    public var text: String
    /// A poll's answers; empty for a text post.
    public var options: [String]
    /// When it goes out.
    public var date: Int32
    public var state: State
    /// The RealGram version it announces.
    public var release: Int?

    public init(id: String = UUID().uuidString, title: String, text: String, options: [String], date: Int32, state: State, release: Int?) {
        self.id = id
        self.title = title
        self.text = text
        self.options = options
        self.date = date
        self.state = state
        self.release = release
    }

    public var isPoll: Bool {
        return !self.options.isEmpty
    }
}

/// How the AI runs a channel, and what it has written for it.
public struct RealGramAutopilotConfig: Codable, Equatable {
    public var isEnabled: Bool = false
    /// What the channel is about: the facts posts are made of.
    public var topic: String = ""
    public var style: String = ""
    public var postsPerWeek: Int = 3
    /// The hour of the day posts go out, on this phone's clock.
    public var hour: Int = 18
    /// Publish without asking.
    public var publishesItself: Bool = false
    /// The channel is about RealGram: the AI knows its versions and writes about each new one.
    public var isAboutRealGram: Bool = false
    public var makesCards: Bool = true
    public var makesPolls: Bool = true
    /// The newest RealGram version there is a post about.
    public var lastRelease: Int = 0
    /// Oldest first.
    public var posts: [RealGramAutopilotPost] = []
    /// What it last did, or what went wrong.
    public var status: String = ""

    public init() {
    }

    /// Fields a later version adds are missing in what an earlier one stored: they keep their defaults.
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.isEnabled = try container.decodeIfPresent(Bool.self, forKey: .isEnabled) ?? self.isEnabled
        self.topic = try container.decodeIfPresent(String.self, forKey: .topic) ?? self.topic
        self.style = try container.decodeIfPresent(String.self, forKey: .style) ?? self.style
        self.postsPerWeek = try container.decodeIfPresent(Int.self, forKey: .postsPerWeek) ?? self.postsPerWeek
        self.hour = try container.decodeIfPresent(Int.self, forKey: .hour) ?? self.hour
        self.publishesItself = try container.decodeIfPresent(Bool.self, forKey: .publishesItself) ?? self.publishesItself
        self.isAboutRealGram = try container.decodeIfPresent(Bool.self, forKey: .isAboutRealGram) ?? self.isAboutRealGram
        self.makesCards = try container.decodeIfPresent(Bool.self, forKey: .makesCards) ?? self.makesCards
        self.makesPolls = try container.decodeIfPresent(Bool.self, forKey: .makesPolls) ?? self.makesPolls
        self.lastRelease = try container.decodeIfPresent(Int.self, forKey: .lastRelease) ?? self.lastRelease
        self.posts = try container.decodeIfPresent([RealGramAutopilotPost].self, forKey: .posts) ?? self.posts
        self.status = try container.decodeIfPresent(String.self, forKey: .status) ?? self.status
    }

    public static let frequencies: [Int] = [2, 3, 5, 7, 14]
    public static let hours: [Int] = [9, 12, 15, 18, 20, 21]
    private static let maxPosts = 60

    /// Posts still to come, the announcements of versions aside.
    public func upcoming(now: Int32) -> Int {
        return self.posts.filter { $0.date > now && $0.release == nil }.count
    }

    /// Keeps every draft and the newest of the rest, in order.
    public mutating func add(_ posts: [RealGramAutopilotPost]) {
        self.posts = (self.posts + posts).sorted(by: { $0.date < $1.date })
        while self.posts.count > RealGramAutopilotConfig.maxPosts, let index = self.posts.firstIndex(where: { $0.state == .sent }) {
            self.posts.remove(at: index)
        }
    }

    /// The next `count` times to post: the week's posts spread evenly over days, at `hour` (and, twice a day, eight
    /// hours earlier or later), after the last one planned and at least an hour from now.
    public func slots(count: Int, now: Date, calendar: Calendar = .current) -> [Date] {
        let gap = 7.0 * 86400.0 / Double(max(1, self.postsPerWeek))
        var earliest = now.addingTimeInterval(3600.0)
        if let last = self.posts.last(where: { $0.release == nil && Double($0.date) > now.timeIntervalSince1970 }) {
            earliest = max(earliest, Date(timeIntervalSince1970: Double(last.date)).addingTimeInterval(gap / 2.0))
        }
        var hours = [self.hour]
        if self.postsPerWeek > 7 {
            hours.append(self.hour >= 16 ? self.hour - 8 : self.hour + 8)
            hours.sort()
        }
        var candidates: [Date] = []
        let firstDay = calendar.startOfDay(for: earliest)
        let days = Int(gap * Double(count) / 86400.0) + 3
        for day in 0 ..< days {
            guard let start = calendar.date(byAdding: .day, value: day, to: firstDay) else {
                continue
            }
            for hour in hours {
                if let date = calendar.date(bySettingHour: hour, minute: 0, second: 0, of: start), date >= earliest {
                    candidates.append(date)
                }
            }
        }
        guard count > 0, let first = candidates.first else {
            return []
        }
        var result: [Date] = []
        for index in 0 ..< count {
            let target = first.addingTimeInterval(gap * Double(index) - gap / 2.0)
            if let date = candidates.first(where: { $0 >= target && $0 > (result.last ?? .distantPast) }) {
                result.append(date)
            }
        }
        return result
    }

    /// The model's answer, `{"posts": [{"title", "text", "options"}]}`; posts Telegram would refuse are left out.
    public static func parse(_ answer: String) -> [(title: String, text: String, options: [String])] {
        let text = RealGramAIClient.cleanText(answer)
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end, let object = try? JSONSerialization.jsonObject(with: Data(text[start ... end].utf8)) as? [String: Any], let items = object["posts"] as? [[String: Any]] else {
            return []
        }
        func trimmed(_ value: Any?) -> String {
            return ((value as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return items.compactMap { item -> (title: String, text: String, options: [String])? in
            let text = trimmed(item["text"])
            let options = ((item["options"] as? [Any]) ?? []).map { trimmed($0) }.filter { !$0.isEmpty }
            if text.isEmpty || text.count > 3500 {
                return nil
            }
            if !options.isEmpty && (options.count < 2 || options.count > 10 || text.count > 250 || options.contains(where: { $0.count > 100 })) {
                return nil
            }
            return (String(trimmed(item["title"]).prefix(80)), text, options)
        }
    }
}

/// The autopilot's channels, per account, in the app group's defaults.
public final class RealGramAutopilotStore: @unchecked Sendable {
    public static let shared = RealGramAutopilotStore(defaults: RealGramSettings.sharedDefaults())

    private let defaults: UserDefaults
    private let lock = NSLock()
    private var observers: [Int: () -> Void] = [:]
    private var nextObserverId = 0

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    private func key(_ accountPeerId: Int64) -> String {
        return "realgram.autopilot.\(accountPeerId)"
    }

    private func load(_ accountPeerId: Int64) -> [String: RealGramAutopilotConfig] {
        guard let data = self.defaults.data(forKey: self.key(accountPeerId)) else {
            return [:]
        }
        return (try? JSONDecoder().decode([String: RealGramAutopilotConfig].self, from: data)) ?? [:]
    }

    public func channels(accountPeerId: Int64) -> [Int64: RealGramAutopilotConfig] {
        self.lock.lock()
        defer { self.lock.unlock() }
        var result: [Int64: RealGramAutopilotConfig] = [:]
        for (key, config) in self.load(accountPeerId) {
            if let peerId = Int64(key) {
                result[peerId] = config
            }
        }
        return result
    }

    public func config(accountPeerId: Int64, peerId: Int64) -> RealGramAutopilotConfig? {
        return self.channels(accountPeerId: accountPeerId)[peerId]
    }

    /// Changes a channel's configuration, adding the channel when it is new.
    public func update(accountPeerId: Int64, peerId: Int64, _ f: (inout RealGramAutopilotConfig) -> Void) {
        self.change(accountPeerId) { channels in
            var config = channels["\(peerId)"] ?? RealGramAutopilotConfig()
            f(&config)
            channels["\(peerId)"] = config
        }
    }

    public func remove(accountPeerId: Int64, peerId: Int64) {
        self.change(accountPeerId) { channels in
            channels["\(peerId)"] = nil
        }
    }

    private func change(_ accountPeerId: Int64, _ f: (inout [String: RealGramAutopilotConfig]) -> Void) {
        self.lock.lock()
        var channels = self.load(accountPeerId)
        f(&channels)
        if let data = try? JSONEncoder().encode(channels) {
            self.defaults.set(data, forKey: self.key(accountPeerId))
        }
        let observers = Array(self.observers.values)
        self.lock.unlock()
        for observer in observers {
            observer()
        }
    }

    /// Calls `f` now and after every change.
    public func observe(_ f: @escaping () -> Void) -> RealGramDisposable {
        self.lock.lock()
        let id = self.nextObserverId
        self.nextObserverId += 1
        self.observers[id] = f
        self.lock.unlock()
        f()
        return RealGramDisposable { [weak self] in
            guard let self else {
                return
            }
            self.lock.lock()
            self.observers.removeValue(forKey: id)
            self.lock.unlock()
        }
    }
}
