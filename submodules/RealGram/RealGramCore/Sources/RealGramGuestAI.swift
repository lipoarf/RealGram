import Foundation

/// The AI the other person of a private chat may call ("/ии …"): the chats it is on in, and how it is called and
/// stopped. Per account, in the app group's defaults, never cached: a backup may replace them.
public final class RealGramGuestAI: @unchecked Sendable {
    public enum Command: Equatable {
        case ask(String)
        case stop
    }

    public static let shared = RealGramGuestAI(defaults: RealGramSettings.sharedDefaults())
    /// Posted on the main queue after every change.
    public static let didChangeNotification = Notification.Name("realgram.guestAIChanged")

    /// How the AI's answers begin, in either language: they are never taken for a request.
    public static let labels = ["ИИ-помощник", "AI helper"]

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    private func key(_ accountPeerId: Int64) -> String {
        return "realgram.guestAI.\(accountPeerId)"
    }

    /// The chats it is on in, each with when it was turned on: what was written before is not a request.
    public func chats(accountPeerId: Int64) -> [Int64: Int32] {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.load(accountPeerId)
    }

    private func load(_ accountPeerId: Int64) -> [Int64: Int32] {
        var result: [Int64: Int32] = [:]
        for (key, value) in self.defaults.dictionary(forKey: self.key(accountPeerId)) ?? [:] {
            if let peerId = Int64(key), let timestamp = value as? NSNumber {
                result[peerId] = timestamp.int32Value
            }
        }
        return result
    }

    public func isEnabled(accountPeerId: Int64, peerId: Int64) -> Bool {
        return self.chats(accountPeerId: accountPeerId)[peerId] != nil
    }

    public func setEnabled(accountPeerId: Int64, peerId: Int64, enabled: Bool) {
        self.lock.lock()
        var chats = self.load(accountPeerId)
        if enabled {
            if chats[peerId] == nil {
                chats[peerId] = Int32(Date().timeIntervalSince1970)
            }
        } else {
            chats.removeValue(forKey: peerId)
        }
        var stored: [String: Int] = [:]
        for (id, timestamp) in chats {
            stored["\(id)"] = Int(timestamp)
        }
        self.defaults.set(stored, forKey: self.key(accountPeerId))
        self.lock.unlock()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: RealGramGuestAI.didChangeNotification, object: nil)
        }
    }

    public static func isAnswer(_ text: String) -> Bool {
        return RealGramGuestAI.labels.contains(where: { text.hasPrefix($0) })
    }

    /// What a message asks of the AI: "/ии question", "/ai question", "ии, question" ("ИИ: …"), or "/стоп", "ии стоп".
    /// A sentence that merely begins with the word is not a request.
    public static func command(_ text: String) -> Command? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if RealGramGuestAI.isAnswer(text) {
            return nil
        }
        let words = text.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "/" }).map { String($0) }
        if text.count <= 20, ["/стоп", "/stop", "ии стоп", "/ии стоп", "стоп ии", "ai stop", "/ai stop", "stop ai"].contains(words.joined(separator: " ")) {
            return .stop
        }
        for name in ["/ии", "/ai", "ии", "ai"] {
            guard let range = text.range(of: name, options: [.caseInsensitive, .anchored]) else {
                continue
            }
            let rest = text[range.upperBound...]
            if name.hasPrefix("/") {
                if let next = rest.first, next.isLetter || next.isNumber || next == "@" || next == "_" || next == "/" {
                    continue
                }
            } else {
                guard let next = rest.first, next == "," || next == ":" else {
                    continue
                }
            }
            return .ask(rest.trimmingCharacters(in: CharacterSet(charactersIn: ",:;.-– \n\t")))
        }
        return nil
    }
}
