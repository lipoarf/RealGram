import Foundation

/// A year of the user's private chats in numbers: every message of the year, counted on the phone.
public struct RealGramRecap: Codable, Equatable {
    public struct Chat: Codable, Equatable {
        public var peerId: Int64
        public var title: String
        public var count: Int
        /// How many of them the user sent.
        public var sent: Int
    }

    public struct Conversation: Codable, Equatable {
        public var peerId: Int64
        public var title: String
        public var count: Int
        public var start: Int32
        public var end: Int32
    }

    /// Days in a row with a message in a chat.
    public struct Streak: Codable, Equatable {
        public var peerId: Int64
        public var title: String
        public var days: Int
    }

    public struct Day: Codable, Equatable {
        /// Its noon.
        public var timestamp: Int32
        public var count: Int
    }

    public struct Counted: Codable, Equatable {
        public var text: String
        public var count: Int
    }

    public enum Kind: Int {
        case text
        case photo
        case video
        case round
        case voice
        case sticker
        case gif
        case file
        case call
        case other
    }

    /// One message as the statistics see it.
    public struct Message {
        public var timestamp: Int32
        public var isOwn: Bool
        public var kind: Kind
        /// Seconds of a voice message, a video message or a call.
        public var duration: Int
        /// Needed only for the user's own words.
        public var text: String
        /// The AI wrote it: it says nothing of the user.
        public var isAutomatic: Bool

        public init(timestamp: Int32, isOwn: Bool, kind: Kind = .text, duration: Int = 0, text: String, isAutomatic: Bool = false) {
            self.timestamp = timestamp
            self.isOwn = isOwn
            self.kind = kind
            self.duration = duration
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
    /// Everyone's messages by the day of the week, Monday first, and by the month.
    public var weekdays: [Int] = Array(repeating: 0, count: 7)
    public var months: [Int] = Array(repeating: 0, count: 12)
    public var activeDays: Int = 0
    public var busiestDay: Day?
    public var words: [Counted] = []
    public var emoji: [Counted] = []
    public var longest: Conversation?
    public var streak: Streak?
    /// What the user sent.
    public var characters: Int = 0
    public var photos: Int = 0
    public var videos: Int = 0
    public var rounds: Int = 0
    public var voices: Int = 0
    public var voiceSeconds: Int = 0
    public var stickers: Int = 0
    public var gifs: Int = 0
    /// Calls that were answered, whoever called.
    public var calls: Int = 0
    public var callSeconds: Int = 0
    /// Answers the AI sent for the user.
    public var automatic: Int = 0
    /// Chats the server did not give to the end.
    public var unreadChats: Int = 0
    public var createdAt: Int32 = 0

    public init(year: Int) {
        self.year = year
    }

    public var total: Int {
        return self.chats.reduce(0) { $0 + $1.count }
    }

    public var sent: Int {
        return self.chats.reduce(0) { $0 + $1.sent }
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

    /// The month (0 to 11) with the most messages.
    public var busiestMonth: Int? {
        guard let most = self.months.max(), most > 0 else {
            return nil
        }
        return self.months.firstIndex(of: most)
    }
}

/// The count under way, chat by chat. It is kept on disk between them, so a count cut short goes on where it stopped.
public struct RealGramRecapTally: Codable {
    private static let gap: Int32 = 6 * 60 * 60
    private static let pause: Int32 = 20 * 60
    private static let secondsInDay = 24 * 60 * 60

    public private(set) var recap: RealGramRecap
    /// The chats already counted.
    public private(set) var counted: Set<Int64> = Set()
    private var words: [String: Int] = [:]
    private var emoji: [String: Int] = [:]
    /// Messages by the day, counted from 1970 in the phone's time zone.
    private var days: [Int: Int] = [:]

    public init(year: Int) {
        self.recap = RealGramRecap(year: year)
    }

    /// Adds a chat's messages of the year, oldest first. `isComplete`: these are all of them.
    public mutating func add(peerId: Int64, title: String, messages: [RealGramRecap.Message], isComplete: Bool = true, calendar: Calendar = Calendar.current) {
        self.counted.insert(peerId)
        if !isComplete {
            self.recap.unreadChats += 1
        }
        if messages.isEmpty {
            return
        }
        self.recap.chats.append(RealGramRecap.Chat(peerId: peerId, title: title, count: messages.count, sent: messages.filter { $0.isOwn }.count))

        var monthOfDay: [Int: Int] = [:]
        var previous: Int32?
        var start = 0
        var hasOwn = false
        var hasOthers = false
        var previousDay: Int?
        var streak = 0
        for (index, message) in messages.enumerated() {
            if let previous, message.timestamp - previous >= RealGramRecapTally.gap {
                if message.isOwn {
                    self.recap.startedByUser += 1
                } else {
                    self.recap.startedByOthers += 1
                }
            }
            if let previous, message.timestamp - previous > RealGramRecapTally.pause {
                start = index
                hasOwn = false
                hasOthers = false
            }
            previous = message.timestamp
            if message.isOwn {
                hasOwn = true
            } else {
                hasOthers = true
            }
            // A conversation has both of them in it.
            let count = index - start + 1
            if hasOwn && hasOthers && count >= 10 && count > (self.recap.longest?.count ?? 0) {
                self.recap.longest = RealGramRecap.Conversation(peerId: peerId, title: title, count: count, start: messages[start].timestamp, end: message.timestamp)
            }

            let date = Date(timeIntervalSince1970: TimeInterval(message.timestamp))
            let local = Int(message.timestamp) + calendar.timeZone.secondsFromGMT(for: date)
            let day = local / RealGramRecapTally.secondsInDay
            let hour = local % RealGramRecapTally.secondsInDay / 3600
            self.days[day, default: 0] += 1
            // 1 January 1970 was a Thursday.
            self.recap.weekdays[(day + 3) % 7] += 1
            let month: Int
            if let known = monthOfDay[day] {
                month = known
            } else {
                month = calendar.component(.month, from: date)
                monthOfDay[day] = month
            }
            if month >= 1 && month <= 12 {
                self.recap.months[month - 1] += 1
            }
            if day != previousDay {
                streak = previousDay == day - 1 ? streak + 1 : 1
                previousDay = day
                if streak >= 3 && streak > (self.recap.streak?.days ?? 0) {
                    self.recap.streak = RealGramRecap.Streak(peerId: peerId, title: title, days: streak)
                }
            }

            if message.kind == .call {
                if message.duration > 0 {
                    self.recap.calls += 1
                    self.recap.callSeconds += message.duration
                }
            } else if message.isAutomatic {
                self.recap.automatic += 1
            } else if message.isOwn {
                self.addOwn(message, hour: hour)
            }
        }
    }

    private mutating func addOwn(_ message: RealGramRecap.Message, hour: Int) {
        self.recap.hours[hour] += 1
        self.recap.characters += message.text.count
        RealGramRecapTally.count(message.text, words: &self.words, emoji: &self.emoji)
        switch message.kind {
        case .photo:
            self.recap.photos += 1
        case .video:
            self.recap.videos += 1
        case .round:
            self.recap.rounds += 1
        case .voice:
            self.recap.voices += 1
            self.recap.voiceSeconds += message.duration
        case .sticker:
            self.recap.stickers += 1
        case .gif:
            self.recap.gifs += 1
        case .text, .file, .call, .other:
            break
        }
    }

    /// The recap of everything added.
    public func finished(at timestamp: Int32, calendar: Calendar = Calendar.current) -> RealGramRecap {
        var recap = self.recap
        recap.chats.sort(by: { $0.count != $1.count ? $0.count > $1.count : $0.peerId < $1.peerId })
        recap.words = RealGramRecapTally.top(self.words, limit: 8)
        recap.emoji = RealGramRecapTally.top(self.emoji, limit: 6)
        recap.activeDays = self.days.count
        if let day = self.days.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key < $1.key }) {
            let noon = day.key * RealGramRecapTally.secondsInDay + RealGramRecapTally.secondsInDay / 2
            let offset = calendar.timeZone.secondsFromGMT(for: Date(timeIntervalSince1970: TimeInterval(noon)))
            recap.busiestDay = RealGramRecap.Day(timestamp: Int32(noon - offset), count: day.value)
        }
        recap.createdAt = timestamp
        return recap
    }

    private static func top(_ counts: [String: Int], limit: Int) -> [RealGramRecap.Counted] {
        let sorted = counts.filter { $0.value > 1 }.sorted(by: { $0.value != $1.value ? $0.value > $1.value : $0.key < $1.key })
        return sorted.prefix(limit).map { RealGramRecap.Counted(text: $0.key, count: $0.value) }
    }

    private static func count(_ text: String, words: inout [String: Int], emoji: inout [String: Int]) {
        for part in text.split(whereSeparator: { $0.isWhitespace }) where !part.contains("://") && !part.hasPrefix("@") && !part.hasPrefix("/") {
            for word in part.lowercased().split(whereSeparator: { !$0.isLetter && $0 != "-" }) {
                let word = String(word)
                if word.count >= 4 && !RealGramRecapTally.commonWords.contains(word) {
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
