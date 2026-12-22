import Foundation

/// The mood the auto-reply writes in. A chat has its own, or its group's, or the usual one.
public enum RealGramMood: String, Codable, CaseIterable {
    case usual
    case warm
    case playful
    case calm
    case busy
    case quarrel
    case custom

    /// What it asks of the auto-reply; nil for the usual one, which adds nothing. `custom` is the user's own words.
    public func prompt(customText: String) -> String? {
        switch self {
        case .usual:
            return nil
        case .warm:
            return "Warmer and more caring than usual: ask how they are, support, thank. No declarations of love."
        case .playful:
            return "In high spirits: light, joking, teasing kindly. No flirting beyond ME's own level; drop the jokes when they are upset."
        case .calm:
            return "Calm and matter-of-fact: to the point, few emotions, no jokes."
        case .busy:
            return "ME has little time: very short answers, one message, no questions back unless needed. Here you may say that ME will write properly later."
        case .quarrel:
            return """
            ME and they have quarrelled and ME is still hurt: short, dry, reserved answers. No pet names, jokes, smiles or questions to keep the talk going, whatever the rule on warmth says. Never insult, accuse, threaten or make the quarrel worse, never punish with silence, and never apologise, forgive or make up for ME. The quarrel by itself is no reason for handoff; an apology, a wish to talk it over, or their being really unwell is.
            """
        case .custom:
            let text = customText.trimmingCharacters(in: .whitespacesAndNewlines)
            return text.isEmpty ? nil : text
        }
    }
}

/// Who gets which manner from the auto-reply: a mood for a chat, and groups of people ("Family", "Work") written to in
/// their own way. Per account, in the app group's defaults, never cached: a backup may replace them.
public final class RealGramManners: @unchecked Sendable {
    public struct ChatMood: Codable, Equatable {
        public var mood: RealGramMood
        public var customText: String

        public init(mood: RealGramMood, customText: String = "") {
            self.mood = mood
            self.customText = customText
        }
    }

    public struct Group: Codable, Equatable {
        public var id: Int64
        public var name: String
        /// How to write to these people, in the user's words.
        public var manner: String
        public var mood: RealGramMood
        /// A chat is in one group at most.
        public var peerIds: [Int64]

        public init(id: Int64, name: String, manner: String, mood: RealGramMood = .usual, peerIds: [Int64] = []) {
            self.id = id
            self.name = name
            self.manner = manner
            self.mood = mood
            self.peerIds = peerIds
        }
    }

    private struct Stored: Codable {
        var moods: [String: ChatMood] = [:]
        var groups: [Group] = []
    }

    public static let shared = RealGramManners(defaults: RealGramSettings.sharedDefaults())
    /// Posted on the main queue after every change.
    public static let didChangeNotification = Notification.Name("realgram.mannersChanged")

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    private func load(_ accountPeerId: Int64) -> Stored {
        guard let data = self.defaults.data(forKey: "realgram.manners.\(accountPeerId)") else {
            return Stored()
        }
        return (try? JSONDecoder().decode(Stored.self, from: data)) ?? Stored()
    }

    private func update(_ accountPeerId: Int64, _ f: (inout Stored) -> Void) {
        self.lock.lock()
        var stored = self.load(accountPeerId)
        f(&stored)
        if let data = try? JSONEncoder().encode(stored) {
            self.defaults.set(data, forKey: "realgram.manners.\(accountPeerId)")
        }
        self.lock.unlock()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: RealGramManners.didChangeNotification, object: nil)
        }
    }

    /// The chat's own mood; nil: its group's, or the usual one.
    public func mood(accountPeerId: Int64, peerId: Int64) -> ChatMood? {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.load(accountPeerId).moods["\(peerId)"]
    }

    public func setMood(accountPeerId: Int64, peerId: Int64, mood: ChatMood?) {
        self.update(accountPeerId) { $0.moods["\(peerId)"] = mood }
    }

    public func groups(accountPeerId: Int64) -> [Group] {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.load(accountPeerId).groups
    }

    public func group(accountPeerId: Int64, peerId: Int64) -> Group? {
        return self.groups(accountPeerId: accountPeerId).first(where: { $0.peerIds.contains(peerId) })
    }

    /// Adds the group, or changes the one with its id; its members stay as they are.
    public func save(accountPeerId: Int64, group: Group) {
        self.update(accountPeerId) { stored in
            if let index = stored.groups.firstIndex(where: { $0.id == group.id }) {
                let peerIds = stored.groups[index].peerIds
                stored.groups[index] = group
                stored.groups[index].peerIds = peerIds
            } else {
                stored.groups.append(group)
            }
        }
    }

    public func remove(accountPeerId: Int64, groupId: Int64) {
        self.update(accountPeerId) { $0.groups.removeAll(where: { $0.id == groupId }) }
    }

    /// Moves the chat to a group, out of the one it was in; nil: to none.
    public func setGroup(accountPeerId: Int64, peerId: Int64, groupId: Int64?) {
        self.update(accountPeerId) { stored in
            for index in stored.groups.indices {
                stored.groups[index].peerIds.removeAll(where: { $0 == peerId })
                if stored.groups[index].id == groupId {
                    stored.groups[index].peerIds.append(peerId)
                }
            }
        }
    }

    /// The mood in force: the chat's own, else its group's.
    public func effectiveMood(accountPeerId: Int64, peerId: Int64) -> RealGramMood {
        return self.mood(accountPeerId: accountPeerId, peerId: peerId)?.mood ?? self.group(accountPeerId: accountPeerId, peerId: peerId)?.mood ?? .usual
    }

    /// What the auto-reply is told about the manner in this chat; empty when nothing is set.
    public func prompt(accountPeerId: Int64, peerId: Int64) -> String {
        let own = self.mood(accountPeerId: accountPeerId, peerId: peerId)
        let group = self.group(accountPeerId: accountPeerId, peerId: peerId)
        var lines: [String] = []
        if let group {
            let manner = group.manner.trimmingCharacters(in: .whitespacesAndNewlines)
            if !manner.isEmpty {
                lines.append("- They are one of ME's «\(group.name)». How ME writes to them: \(manner)")
            }
        }
        if let text = (own?.mood ?? group?.mood ?? .usual).prompt(customText: own?.customText ?? "") {
            lines.append("- The mood now: \(text)")
        }
        if lines.isEmpty {
            return ""
        }
        return "The manner ME chose for this chat (it goes before the measured style and the rule on warmth, never before the rules on inventing, deciding for ME, flirting and handoff):\n" + lines.joined(separator: "\n")
    }
}
