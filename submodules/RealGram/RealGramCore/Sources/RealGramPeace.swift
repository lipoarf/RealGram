import Foundation

/// The peace mode of a private chat: words both people wrote down in good times, which the AI, openly, reminds them of
/// when a quarrel begins. It works only after the other person has agreed to it in the chat. Per account, in the app
/// group's defaults, never cached: a backup may replace them.
public final class RealGramPeace: @unchecked Sendable {
    public enum Phase: String, Codable {
        case off
        /// Offered; the other person has not answered yet.
        case invited
        case on
    }

    public struct Word: Codable, Equatable {
        public var id: Int64
        public var isMine: Bool
        public var text: String
        /// When the AI last reminded of it; 0: never.
        public var usedAt: Int32
    }

    public struct Chat: Codable, Equatable {
        public var phase: Phase = .off
        /// When the phase began, by the server's clock.
        public var since: Int32 = 0
        /// When the other person said no or turned it off.
        public var refusedAt: Int32 = 0
        /// Oldest first.
        public var words: [Word] = []
        /// When the AI reminded, the newest last.
        public var shownAt: [Int32] = []
        /// The newest commands carried out, so none is after a relaunch.
        public var handled: [Int32] = []

        public init() {
        }
    }

    public enum Command: Equatable {
        case call
        case save(String)
        case words
        case remove(Int)
        case help
        case stop
    }

    public static let shared = RealGramPeace(defaults: RealGramSettings.sharedDefaults())
    /// Posted on the main queue after every change.
    public static let didChangeNotification = Notification.Name("realgram.peaceChanged")

    /// The second part of its messages' signature, after `RealGramGuestAI.labels`.
    public static let titles = ["Мирный режим", "Peace mode"]
    public static let maxWords = 20
    public static let maxWordLength = 400
    /// After a reminder it keeps silent for so long: one message a quarrel.
    public static let silence: Int32 = 3 * 60 * 60
    /// After a refusal it can't be offered again for so long.
    public static let refusalPause: Int32 = 24 * 60 * 60

    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    private func key(_ accountPeerId: Int64) -> String {
        return "realgram.peace.\(accountPeerId)"
    }

    private func load(_ accountPeerId: Int64) -> [String: Chat] {
        guard let data = self.defaults.data(forKey: self.key(accountPeerId)) else {
            return [:]
        }
        return (try? JSONDecoder().decode([String: Chat].self, from: data)) ?? [:]
    }

    /// The chats it was ever offered in or has words for.
    public func chats(accountPeerId: Int64) -> [Int64: Chat] {
        self.lock.lock()
        defer { self.lock.unlock() }
        var result: [Int64: Chat] = [:]
        for (key, chat) in self.load(accountPeerId) {
            if let peerId = Int64(key) {
                result[peerId] = chat
            }
        }
        return result
    }

    public func chat(accountPeerId: Int64, peerId: Int64) -> Chat {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.load(accountPeerId)["\(peerId)"] ?? Chat()
    }

    public func update(accountPeerId: Int64, peerId: Int64, _ change: (inout Chat) -> Void) {
        self.lock.lock()
        var chats = self.load(accountPeerId)
        var chat = chats["\(peerId)"] ?? Chat()
        let previous = chat
        change(&chat)
        if chat == previous {
            self.lock.unlock()
            return
        }
        chats["\(peerId)"] = chat == Chat() ? nil : chat
        if let data = try? JSONEncoder().encode(chats) {
            self.defaults.set(data, forKey: self.key(accountPeerId))
        }
        self.lock.unlock()
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: RealGramPeace.didChangeNotification, object: nil)
        }
    }

    // MARK: Words

    private static func clean(_ text: String) -> String {
        // The marks the AI's messages are formatted with.
        let text = text.replacingOccurrences(of: "**", with: "").replacingOccurrences(of: "`", with: "'")
        return String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(RealGramPeace.maxWordLength))
    }

    /// Writes the words down; false when they are empty, there already, or there are too many.
    public func addWord(accountPeerId: Int64, peerId: Int64, isMine: Bool, text: String) -> Bool {
        let text = RealGramPeace.clean(text)
        var added = false
        self.update(accountPeerId: accountPeerId, peerId: peerId) { chat in
            let own = chat.words.filter { $0.isMine == isMine }
            if text.isEmpty || own.count >= RealGramPeace.maxWords || own.contains(where: { $0.text == text }) {
                return
            }
            chat.words.append(Word(id: (chat.words.map { $0.id }.max() ?? 0) + 1, isMine: isMine, text: text, usedAt: 0))
            added = true
        }
        return added
    }

    /// An empty text deletes the words.
    public func setWord(accountPeerId: Int64, peerId: Int64, id: Int64, text: String) {
        let text = RealGramPeace.clean(text)
        self.update(accountPeerId: accountPeerId, peerId: peerId) { chat in
            guard let index = chat.words.firstIndex(where: { $0.id == id }) else {
                return
            }
            if text.isEmpty {
                chat.words.remove(at: index)
            } else {
                chat.words[index].text = text
            }
        }
    }

    /// The words to remind of when the AI has not chosen: of each of the two, the ones not heard the longest.
    public static func rotated(_ words: [Word]) -> [Word] {
        return [true, false].compactMap { isMine -> Word? in
            return words.filter { $0.isMine == isMine }.min(by: { ($0.usedAt, $0.id) < ($1.usedAt, $1.id) })
        }
    }

    // MARK: What is written in the chat

    /// Whether the text is a message of the peace mode itself.
    public static func isNotice(_ text: String) -> Bool {
        guard RealGramGuestAI.isAnswer(text), let first = text.split(separator: "\n").first else {
            return false
        }
        return RealGramPeace.titles.contains(where: { first.hasSuffix($0) })
    }

    /// "/мир", "/мир запиши …", "/мир слова", "/мир удали 2", "/стоп". "/peace …" in English.
    public static func command(_ text: String) -> Command? {
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if RealGramGuestAI.isAnswer(text) {
            return nil
        }
        if RealGramGuestAI.command(text) == .stop {
            return .stop
        }
        guard let name = ["/мир", "/peace"].compactMap({ text.range(of: $0, options: [.caseInsensitive, .anchored]) }).first else {
            return nil
        }
        let after = text[name.upperBound...]
        if let next = after.first, next.isLetter || next.isNumber || next == "@" || next == "_" || next == "/" {
            return nil
        }
        let rest = after.drop(while: { ",:;.!-– \n\t".contains($0) })
        if rest.isEmpty {
            return .call
        }
        let verb = String(rest.prefix(while: { $0.isLetter }))
        // The words to save keep their own punctuation.
        let phrase = rest.dropFirst(verb.count).drop(while: { ",:;-– \n\t".contains($0) }).trimmingCharacters(in: .whitespacesAndNewlines)
        let argument = phrase.trimmingCharacters(in: CharacterSet(charactersIn: ".! "))
        switch verb.lowercased() {
        case "запиши", "запомни", "сохрани", "save", "remember":
            return argument.isEmpty ? .help : .save(phrase)
        case "слова", "words":
            return argument.isEmpty ? .words : .help
        case "удали", "забудь", "сотри", "delete", "forget":
            return Int(argument).map { .remove($0) } ?? .help
        case "стоп", "выключи", "stop", "off":
            return argument.isEmpty ? .stop : .help
        default:
            return .help
        }
    }

    /// What a message says to the invitation: only a message that is nothing but the answer counts, and a bare "yes" only
    /// as a reply to the invitation itself.
    public static func consent(_ text: String, isReplyToInvitation: Bool) -> Bool? {
        let said = RealGramPeace.normalized(text).trimmingCharacters(in: .whitespaces)
        if ["согласен", "согласна", "я согласен", "я согласна", "да согласен", "да согласна", "да я согласен", "да я согласна", "agree", "i agree", "yes i agree"].contains(said) {
            return true
        }
        if ["не согласен", "не согласна", "я не согласен", "я не согласна", "нет не согласен", "нет не согласна", "я против", "disagree", "i disagree", "i don t agree", "i do not agree"].contains(said) {
            return false
        }
        if isReplyToInvitation {
            if ["да", "давай", "ок", "окей", "хорошо", "yes", "ok", "okay"].contains(said) {
                return true
            }
            if ["нет", "не", "не надо", "не хочу", "no"].contains(said) {
                return false
            }
        }
        return nil
    }

    // MARK: Signs of a quarrel

    /// Lowercased words with single spaces between and around them.
    private static func normalized(_ text: String) -> String {
        let words = text.lowercased().replacingOccurrences(of: "ё", with: "е").split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        return " " + words.joined(separator: " ") + " "
    }

    /// Beginnings of what is said when things are bad already.
    private static let strongSigns: [String] = [
        "ненавиж", "заткни", "отвали", "отстань", "отвяжись", "пошел ты", "пошла ты", "пошел нах", "пошла нах", "пошел на хуй", "пошла на хуй", "иди нах", "иди на хуй", "иди в жоп", "иди к черт",
        "расстаемся", "расстанемся", "давай расстан", "надо расстат", "между нами все", "мы больше не", "не пиши мне", "больше не пиши", "видеть тебя не", "ты меня достал", "ты достал", "достал уже", "достала уже",
        "задолбал", "заебал", "ты меня бес", "бесишь", "ты меня не любишь", "тебе плевать", "тебе насрать", "тебе похуй", "ты тупой", "ты тупая", "мразь", "ты пожалеешь", "ты больной", "ты больная",
        "i hate you", "shut up", "leave me alone", "fuck you", "fuck off", "go to hell", "we re done", "we are done", "it s over", "you don t love me", "you don t care", "sick of you", "break up", "don t text me"
    ]
    private static let weakSigns: [String] = [
        "ты всегда", "ты никогда", "ты вечно", "вечно ты", "опять ты", "тебе все равно", "мне все равно", "как хочешь", "делай что хочешь", "не ори", "не кричи", "обидел", "обидно", "виноват", "надоел", "врешь", "вранье", "хватит", "сколько можно", "не трогай меня", "разочаров", "игнор", "идиот", "дебил", "дура ", "дурак", "сука", "истерик", "ревну", "ты вообще", "не хочу с тобой", "не хочу разговаривать", "отстань", "при чем тут", "причем тут", "сам такой", "сама такая",
        "you always", "you never", "whatever", "your fault", "you lied", "liar", "stop yelling", "stop shouting", "idiot", "stupid", "ignoring me", "i m done", "enough"
    ]
    private static let threats: [String] = [
        "убью ", "зарежу", "придушу", "изобью", "ударю ", "врежу тебе", "покончу с собой", "убить себя", "не хочу жить", "kill you", "hurt you", "hit you", "kill myself"
    ]
    private static let laughs: [String] = ["ахах", "аха", "хах", "ахха", "лол", "ржу", "шучу", "шутка", "haha", "ahah", "lol", "lmao", "just kidding"]

    private static func has(_ normalized: String, _ signs: [String]) -> Bool {
        return signs.contains(where: { normalized.contains(" " + $0) })
    }

    /// How tense a message is, 0 to 3.
    static func tension(_ text: String) -> Int {
        let words = RealGramPeace.normalized(text)
        var result = 0
        if RealGramPeace.has(words, RealGramPeace.strongSigns) || RealGramPeace.has(words, RealGramPeace.threats) {
            result += 2
        }
        if RealGramPeace.has(words, RealGramPeace.weakSigns) {
            result += 1
        }
        let letters = text.filter { $0.isLetter }
        if letters.count >= 8 && letters.filter({ $0.isUppercase }).count * 10 >= letters.count * 7 {
            result += 1
        }
        if ["!!!", "???", "?!?"].contains(where: { text.contains($0) }) {
            result += 1
        }
        if RealGramPeace.has(words, RealGramPeace.laughs) || text.contains("))") {
            result -= 2
        }
        return max(0, min(3, result))
    }

    public static func hasThreat(_ text: String) -> Bool {
        return RealGramPeace.has(RealGramPeace.normalized(text), RealGramPeace.threats)
    }

    /// Whether the last quarter of an hour looks like a quarrel enough to ask the AI. Not a verdict: it only keeps calm
    /// talk from costing anything. `messages`: oldest first, without the AI's own.
    public static func looksLikeQuarrel(_ messages: [(text: String, timestamp: Int32)]) -> Bool {
        guard let last = messages.last else {
            return false
        }
        let tensions = messages.suffix(12).filter { last.timestamp - $0.timestamp <= 15 * 60 }.map { RealGramPeace.tension($0.text) }.filter { $0 > 0 }
        return tensions.count >= 2 && tensions.reduce(0, +) >= 3
    }

    public enum Verdict: Equatable {
        case calm
        /// The numbers, from 1, of the words that fit.
        case quarrel([Int])
        case danger
    }

    /// The AI's answer: {"state": "quarrel", "words": [1, 3]}. nil when it is not that.
    public static func verdict(_ text: String) -> Verdict? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end, let data = String(text[start ... end]).data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data), let json = object as? [String: Any], let state = json["state"] as? String else {
            return nil
        }
        switch state.lowercased() {
        case "calm":
            return .calm
        case "quarrel":
            return .quarrel((json["words"] as? [Any] ?? []).compactMap { ($0 as? NSNumber)?.intValue })
        case "danger":
            return .danger
        default:
            return nil
        }
    }
}
