import Foundation

/// A year of the user's private chats in numbers, as counted on the phone.
public struct RealGramRecap: Codable, Equatable {
    public struct Chat: Codable, Equatable {
        public var title: String
        /// As the server counts it.
        public var count: Int

        public init(title: String, count: Int) {
            self.title = title
            self.count = count
        }
    }

    public struct Conversation: Codable, Equatable {
        public var title: String
        public var count: Int
        public var start: Int32
        public var end: Int32
    }

    public struct Counted: Codable, Equatable {
        public var text: String
        public var count: Int
    }

    /// One message as the statistics see it.
    public struct Message {
        public var timestamp: Int32
        public var isOwn: Bool
        public var text: String
        /// Nothing to count in it: the AI wrote it.
        public var isAutomatic: Bool

        public init(timestamp: Int32, isOwn: Bool, text: String, isAutomatic: Bool) {
            self.timestamp = timestamp
            self.isOwn = isOwn
            self.text = text
            self.isAutomatic = isAutomatic
        }
    }

    public var year: Int
    /// By the number of messages, most first.
    public var chats: [Chat] = []
    /// Who wrote first after a pause of six hours or more.
    public var startedByUser: Int = 0
    public var startedByOthers: Int = 0
    /// The user's messages by the hour of the day, 24 numbers.
    public var hours: [Int] = Array(repeating: 0, count: 24)
    public var words: [Counted] = []
    public var emoji: [Counted] = []
    public var longest: Conversation?
    /// How many messages were read for everything but the totals, and how many of them the user sent.
    public var sampleCount: Int = 0
    public var sampleSent: Int = 0
    public var createdAt: Int32 = 0

    public init(year: Int) {
        self.year = year
    }

    public var total: Int {
        return self.chats.reduce(0) { $0 + $1.count }
    }

    /// How many of all the messages the user sent, going by the ones that were read.
    public var estimatedSent: Int {
        return self.sampleCount == 0 ? 0 : Int((Double(self.total) * Double(self.sampleSent) / Double(self.sampleCount)).rounded())
    }

    /// The three hours in a row the user wrote most in: the first of them.
    public var busiestHour: Int? {
        if self.hours.count != 24 || self.hours.allSatisfy({ $0 == 0 }) {
            return nil
        }
        func sum(_ hour: Int) -> Int {
            return self.hours[hour] + self.hours[(hour + 1) % 24] + self.hours[(hour + 2) % 24]
        }
        return (0 ..< 24).max(by: { sum($0) < sum($1) })
    }

    private static let gap: Int32 = 6 * 60 * 60
    private static let pause: Int32 = 20 * 60

    /// Adds what `samples` (chats with their messages, oldest first) say.
    public mutating func add(samples: [(title: String, messages: [Message])], calendar: Calendar = Calendar.current) {
        var words: [String: Int] = [:]
        var emoji: [String: Int] = [:]
        for (title, messages) in samples {
            self.sampleCount += messages.count
            self.sampleSent += messages.filter { $0.isOwn }.count
            var previous: Int32?
            var start = 0
            for (index, message) in messages.enumerated() {
                if let previous, message.timestamp - previous >= RealGramRecap.gap {
                    if message.isOwn {
                        self.startedByUser += 1
                    } else {
                        self.startedByOthers += 1
                    }
                }
                if let previous, message.timestamp - previous > RealGramRecap.pause {
                    start = index
                }
                previous = message.timestamp
                // A conversation has both of them in it.
                let count = index - start + 1
                if count >= 10 && count > (self.longest?.count ?? 0) {
                    let part = messages[start ... index]
                    if part.contains(where: { $0.isOwn }) && part.contains(where: { !$0.isOwn }) {
                        self.longest = Conversation(title: title, count: count, start: messages[start].timestamp, end: message.timestamp)
                    }
                }
                if message.isOwn && !message.isAutomatic {
                    self.hours[calendar.component(.hour, from: Date(timeIntervalSince1970: TimeInterval(message.timestamp)))] += 1
                    RealGramRecap.count(message.text, words: &words, emoji: &emoji)
                }
            }
        }
        self.words = RealGramRecap.top(words, limit: 8)
        self.emoji = RealGramRecap.top(emoji, limit: 6)
    }

    private static func top(_ counts: [String: Int], limit: Int) -> [Counted] {
        let sorted = counts.filter { $0.value > 1 }.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key })
        return sorted.prefix(limit).map { Counted(text: $0.key, count: $0.value) }
    }

    private static func count(_ text: String, words: inout [String: Int], emoji: inout [String: Int]) {
        for part in text.split(whereSeparator: { $0.isWhitespace }) where !part.contains("://") && !part.hasPrefix("@") && !part.hasPrefix("/") {
            for word in part.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "-" }) {
                let word = String(word)
                if word.count >= 4 && !RealGramRecap.commonWords.contains(word) {
                    words[word, default: 0] += 1
                }
            }
        }
        for character in text {
            guard let scalar = character.unicodeScalars.first else {
                continue
            }
            if scalar.properties.isEmojiPresentation || (scalar.properties.isEmoji && character.unicodeScalars.count > 1 && scalar.value > 0xff) {
                emoji[String(character), default: 0] += 1
            }
        }
    }

    /// Words everyone uses all the time say nothing about the user.
    private static let commonWords: Set<String> = Set("""
    если когда тебя меня тебе мне было были была будет буду быть есть чтобы чтоб этого этот этом эта это эти этой того тоже также просто может можно могу надо нужно потом сейчас сегодня завтра вчера очень только ещё еще уже даже вообще либо или как так там тут здесь где куда откуда почему зачем потому поэтому какой какая какие какое каких него неё нее них ними ними нами вами вас нас она они оно твой твоя твои моей моего моих мой моя мои свой свои себя себе один одна одно всего всех всем весь всё все вроде типа короче хотя через после перед между более менее больше меньше лучше ничего никто нету нет нигде всегда никогда иногда опять снова знаю знаешь хочу хочешь хочет думаю думаешь сделать делать делаю говорю говорит сказал сказала давай ладно хорошо понял поняла такое такой такая такие тогда теперь пока сколько который которая которые которое чего чему кого кому точно блин конечно наверное кстати
    that this with have what your just like from they will would there their about when were been them then than some only also here where which could should because really want know think going gonna yeah okay good well much more very dont don't it's i'm you're
    """.split(whereSeparator: { $0.isWhitespace }).map { String($0) })
}
