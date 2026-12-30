import Foundation

/// How many people use RealGram. Each install tells a free counter service — abacus.jasoncameron.dev, which needs no
/// account, no key and no server of ours — that it is running: once, when RealGram is first opened, and then once a day.
/// The whole message is a plain GET with a counter's name: no account, no phone, no chats, nothing that points at a
/// person, and nothing comes back except a number. See `realgram/README.md`, «Счётчик установок».
public final class RealGramUsage: @unchecked Sendable {
    /// The numbers on Settings ▸ RealGram.
    public struct Stats: Codable, Equatable {
        /// Installs that told the counter they were installed, ever.
        public var installs: Int
        /// Installs that opened RealGram today.
        public var today: Int
        /// Installs that opened RealGram yesterday.
        public var yesterday: Int
        /// Times RealGram was opened over the last seven days: one install adds one a day.
        public var week: Int
        /// When these numbers were read.
        public var updatedAt: Date

        public init(installs: Int, today: Int, yesterday: Int, week: Int, updatedAt: Date) {
            self.installs = installs
            self.today = today
            self.yesterday = yesterday
            self.week = week
            self.updatedAt = updatedAt
        }
    }

    /// The counters' namespace in the service; every key lives inside it.
    public static let namespace = "realgram.lipoarf"
    /// The Telegram account that sees the numbers. Nobody else does, and the numbers themselves are open to anyone who
    /// knows the counters' addresses — they are a fun figure, not analytics.
    public static let ownerPeerId: Int64 = 8_422_320_915
    /// Reading again sooner than this shows what was read last time, unless asked to read anyway.
    private static let freshInterval: Double = 60.0
    /// The days the week is made of.
    private static let weekLength = 7

    private enum Key {
        static let installDay = "realgram.usage.installDay"
        static let activeDay = "realgram.usage.activeDay"
        static let stats = "realgram.usage.stats"
    }

    public static let shared = RealGramUsage(defaults: RealGramSettings.sharedDefaults())

    private let defaults: UserDefaults
    private let timeZone: TimeZone
    private let now: () -> Date
    /// `get` reads a counter, `hit` adds one and reads it. The number comes back on the main queue, nil when there was
    /// no answer.
    private let request: (String, @escaping (Int?) -> Void) -> Void
    private let lock = NSLock()
    private var stored: Stats?

    init(defaults: UserDefaults, timeZone: TimeZone = .current, now: @escaping () -> Date = Date.init, request: @escaping (String, @escaping (Int?) -> Void) -> Void = RealGramUsage.fetch) {
        self.defaults = defaults
        self.timeZone = timeZone
        self.now = now
        self.request = request
        self.stored = defaults.data(forKey: Key.stats).flatMap { try? JSONDecoder().decode(Stats.self, from: $0) }
    }

    /// The numbers as last read, before the first look of this launch.
    public var cachedStats: Stats? {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        return self.stored
    }

    /// Tells the counter that this install is here: once ever for the install, and once a day for «opened today». The day
    /// is written down before the counters are asked, so two launches in a row do not count twice; a request the counter
    /// did not answer takes the day back, and the next launch asks again.
    public func report() {
        let day = RealGramUsage.day(for: self.now(), timeZone: self.timeZone)
        self.lock.lock()
        let isNewInstall = self.defaults.string(forKey: Key.installDay) == nil
        if isNewInstall {
            self.defaults.set(day, forKey: Key.installDay)
        }
        let isNewDay = self.defaults.string(forKey: Key.activeDay) != day
        if isNewDay {
            self.defaults.set(day, forKey: Key.activeDay)
        }
        self.lock.unlock()

        if isNewInstall {
            self.request("hit/\(RealGramUsage.namespace)/installs", { [weak self] value in
                guard let self, value == nil else {
                    return
                }
                self.lock.lock()
                self.defaults.removeObject(forKey: Key.installDay)
                self.lock.unlock()
            })
        }
        if isNewDay {
            self.request("hit/\(RealGramUsage.namespace)/active-\(day)", { [weak self] value in
                guard let self, value == nil else {
                    return
                }
                self.lock.lock()
                if self.defaults.string(forKey: Key.activeDay) == day {
                    self.defaults.removeObject(forKey: Key.activeDay)
                }
                self.lock.unlock()
            })
        }
    }

    /// Reads the counters: installs ever, opened today, opened yesterday and opens over the last seven days. `force`
    /// reads even if the last reading is a minute old. `completion` comes on the main queue with the numbers read last
    /// time when the counters do not answer.
    public func stats(force: Bool = false, completion: @escaping (Stats?) -> Void) {
        let now = self.now()
        let cached = self.cachedStats
        if !force, let cached, abs(now.timeIntervalSince(cached.updatedAt)) < RealGramUsage.freshInterval {
            DispatchQueue.main.async {
                completion(cached)
            }
            return
        }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = self.timeZone
        let days: [String] = (0 ..< RealGramUsage.weekLength).compactMap { offset in
            return calendar.date(byAdding: .day, value: -offset, to: now).map { RealGramUsage.day(for: $0, timeZone: self.timeZone) }
        }
        let lock = NSLock()
        var installs: Int?
        var opened: [String: Int] = [:]
        let group = DispatchGroup()
        group.enter()
        self.request("get/\(RealGramUsage.namespace)/installs", { value in
            lock.lock()
            installs = value
            lock.unlock()
            group.leave()
        })
        for day in days {
            group.enter()
            self.request("get/\(RealGramUsage.namespace)/active-\(day)", { value in
                lock.lock()
                opened[day] = value
                lock.unlock()
                group.leave()
            })
        }
        group.notify(queue: .main) {
            lock.lock()
            let installs = installs
            let opened = opened
            lock.unlock()
            guard let installs else {
                completion(cached)
                return
            }
            let stats = Stats(
                installs: installs,
                today: opened[days.first ?? ""] ?? 0,
                yesterday: opened[days.dropFirst().first ?? ""] ?? 0,
                week: days.reduce(0, { $0 + (opened[$1] ?? 0) }),
                updatedAt: now
            )
            self.lock.lock()
            self.stored = stats
            self.lock.unlock()
            self.defaults.set(try? JSONEncoder().encode(stats), forKey: Key.stats)
            completion(stats)
        }
    }

    /// The day as the counters name it: `2026-12-30`, in the phone's time zone.
    static func day(for date: Date, timeZone: TimeZone) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    /// The counters' address for a path such as `hit/realgram.lipoarf/installs`, and how to read its answer.
    static func fetch(_ path: String, completion: @escaping (Int?) -> Void) {
        guard let url = URL(string: "https://abacus.jasoncameron.dev/\(path)") else {
            DispatchQueue.main.async {
                completion(nil)
            }
            return
        }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10.0)
        URLSession.shared.dataTask(with: request) { data, response, error in
            var value: Int?
            if error == nil, let data, let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any], let number = root["value"] as? NSNumber {
                value = number.intValue
            } else if error == nil, (response as? HTTPURLResponse)?.statusCode == 404 {
                // A counter that was never hit has no number yet; that is a zero, not a failure.
                value = 0
            }
            DispatchQueue.main.async {
                completion(value)
            }
        }.resume()
    }
}
