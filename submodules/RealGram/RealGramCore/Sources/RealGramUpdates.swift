import Foundation

/// One version of RealGram and what is new in it.
public struct RealGramRelease: Codable, Equatable {
    public struct Item: Codable, Equatable {
        /// An SF Symbol's name.
        public var icon: String
        public var title: String
        public var text: String
    }

    public var number: Int
    public var version: String
    public var date: String
    public var title: String
    public var items: [Item]

    static func decodeList(_ data: Data) -> [RealGramRelease] {
        return ((try? JSONDecoder().decode([RealGramRelease].self, from: data)) ?? []).sorted(by: { $0.number > $1.number })
    }

    /// The versions up to this build's own, newest first.
    public static let embedded: [RealGramRelease] = RealGramRelease.decodeList(Data(realGramReleasesJSON.utf8))

    /// This build's version.
    public static var current: RealGramRelease {
        return RealGramRelease.embedded.first ?? RealGramRelease(number: 0, version: "", date: "", title: "", items: [])
    }
}

/// What RealGram learns from the internet without being reinstalled: the list of its versions, where to get the newest,
/// and extra rules for the AI. It is one JSON file, written by `realgram/publish-update.py`. iOS runs only code that was
/// signed with the app, so new code still needs a new build.
public struct RealGramUpdateManifest: Codable, Equatable {
    public struct Package: Codable, Equatable {
        public var number: Int
        public var url: String
        public var size: Int64
    }

    public var releases: [RealGramRelease]
    public var package: Package?
    /// Short rules added to the AI's prompts, for fixes between builds.
    public var aiRules: String?

    /// The package's address if it is where RealGram's builds are published, nothing else.
    public var packageURL: URL? {
        guard let package = self.package, let url = URL(string: package.url), url.scheme == "https", url.host == "github.com", url.path.hasPrefix(RealGramUpdates.packagePathPrefix), !url.path.contains("..") else {
            return nil
        }
        return url
    }
}

public final class RealGramUpdates: @unchecked Sendable {
    private static let repository = "lipoarf/RealGram-updates"
    private static let manifestURL = "https://raw.githubusercontent.com/\(RealGramUpdates.repository)/main/updates.json"
    static let packagePathPrefix = "/\(RealGramUpdates.repository)/releases/download/"
    private static let maxRulesLength = 1500

    private enum Key {
        static let manifest = "realgram.updates.manifest"
        static let checkedAt = "realgram.updates.checkedAt"
        static let seenRelease = "realgram.updates.seenRelease"
        static let announcedRelease = "realgram.updates.announcedRelease"
        static let postponedRelease = "realgram.updates.postponedRelease"
        static let postponedAt = "realgram.updates.postponedAt"
        static let usesRemoteRules = "realgram.updates.usesRemoteRules"
        static let installingRelease = "realgram.updates.installingRelease"
        static let installingAt = "realgram.updates.installingAt"
        static let askedCertificate = "realgram.updates.askedCertificate"
    }

    public enum CheckError: Error {
        /// Nothing is published yet, or the file is not readable.
        case unavailable
        case network(String)
    }

    public static let shared = RealGramUpdates(defaults: RealGramSettings.sharedDefaults())

    private let defaults: UserDefaults
    private let lock = NSLock()
    private var cached: RealGramUpdateManifest?

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        self.cached = defaults.data(forKey: Key.manifest).flatMap { try? JSONDecoder().decode(RealGramUpdateManifest.self, from: $0) }
    }

    /// The manifest as last read.
    public var manifest: RealGramUpdateManifest? {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.cached
    }

    /// Every version known, this build's and newer ones from the internet, newest first.
    public var releases: [RealGramRelease] {
        let newer = (self.manifest?.releases ?? []).filter { $0.number > RealGramRelease.current.number }
        return newer.sorted(by: { $0.number > $1.number }) + RealGramRelease.embedded
    }

    /// A version newer than this build that can be downloaded.
    public var available: (release: RealGramRelease, url: URL, size: Int64)? {
        guard let manifest = self.manifest, let package = manifest.package, package.number > RealGramRelease.current.number, let url = manifest.packageURL, let release = manifest.releases.first(where: { $0.number == package.number }) else {
            return nil
        }
        return (release, url, package.size)
    }

    public var checkedAt: Date? {
        return self.defaults.object(forKey: Key.checkedAt) as? Date
    }

    /// The last version whose "What's New" was shown; 0 before the first.
    public var seenRelease: Int {
        get {
            return self.defaults.integer(forKey: Key.seenRelease)
        }
        set {
            self.defaults.set(newValue, forKey: Key.seenRelease)
        }
    }

    /// The user put the window about version `number` away.
    public func postpone(number: Int, at date: Date = Date()) {
        self.defaults.set(number, forKey: Key.postponedRelease)
        self.defaults.set(date, forKey: Key.postponedAt)
    }

    /// Whether version `number` was put off less than `interval` seconds ago. A newer version is not.
    public func isPostponed(number: Int, for interval: Double, now: Date = Date()) -> Bool {
        guard self.defaults.integer(forKey: Key.postponedRelease) == number, let date = self.defaults.object(forKey: Key.postponedAt) as? Date else {
            return false
        }
        return abs(now.timeIntervalSince(date)) < interval
    }

    /// RealGram handed version `number` to iOS and is about to close.
    public func installStarted(number: Int, at date: Date = Date()) {
        self.defaults.set(number, forKey: Key.installingRelease)
        self.defaults.set(date, forKey: Key.installingAt)
    }

    /// The version iOS was given and did not install, if there is one.
    public var failedInstall: Int? {
        return self.failedInstall(current: RealGramRelease.current.number, now: Date())
    }

    func failedInstall(current: Int, now: Date) -> Int? {
        let number = self.defaults.integer(forKey: Key.installingRelease)
        // Opened at once, the old version may still be there while the new one is on its way.
        guard number > current, let date = self.defaults.object(forKey: Key.installingAt) as? Date, abs(now.timeIntervalSince(date)) > 120.0 else {
            return nil
        }
        return number
    }

    /// The installed certificate the user was already asked for, so that the window comes up once for each.
    public var askedCertificate: String {
        get {
            return self.defaults.string(forKey: Key.askedCertificate) ?? ""
        }
        set {
            self.defaults.set(newValue, forKey: Key.askedCertificate)
        }
    }

    /// The last version a notification told of.
    public var announcedRelease: Int {
        get {
            return self.defaults.integer(forKey: Key.announcedRelease)
        }
        set {
            self.defaults.set(newValue, forKey: Key.announcedRelease)
        }
    }

    public var usesRemoteRules: Bool {
        get {
            return self.defaults.object(forKey: Key.usesRemoteRules) == nil ? true : self.defaults.bool(forKey: Key.usesRemoteRules)
        }
        set {
            self.defaults.set(newValue, forKey: Key.usesRemoteRules)
        }
    }

    /// The rules from the internet, whether used or not; empty when there are none.
    public var remoteRules: String {
        return String((self.manifest?.aiRules ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(RealGramUpdates.maxRulesLength))
    }

    /// The rules from the internet as a piece of a prompt, empty when there are none or they are off.
    public var rulesForPrompt: String {
        let rules = self.remoteRules
        return self.usesRemoteRules && !rules.isEmpty ? "\nAlso:\n\(rules)" : ""
    }

    /// Reads the manifest. The completion comes on the main queue.
    public func check(completion: @escaping (Result<RealGramUpdateManifest, CheckError>) -> Void) {
        guard let url = URL(string: RealGramUpdates.manifestURL) else {
            return
        }
        let request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20.0)
        URLSession.shared.dataTask(with: request) { [weak self] data, response, error in
            let result: Result<RealGramUpdateManifest, CheckError>
            if let error {
                result = .failure(.network(error.localizedDescription))
            } else if let data, data.count < 1024 * 1024, (response as? HTTPURLResponse)?.statusCode == 200, let manifest = try? JSONDecoder().decode(RealGramUpdateManifest.self, from: data) {
                self?.store(manifest, data: data)
                result = .success(manifest)
            } else {
                result = .failure(.unavailable)
            }
            DispatchQueue.main.async {
                completion(result)
            }
        }.resume()
    }

    func store(_ manifest: RealGramUpdateManifest, data: Data) {
        self.lock.lock()
        self.cached = manifest
        self.lock.unlock()
        self.defaults.set(data, forKey: Key.manifest)
        self.defaults.set(Date(), forKey: Key.checkedAt)
    }
}
