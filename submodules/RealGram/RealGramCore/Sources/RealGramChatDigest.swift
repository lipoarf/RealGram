import Foundation

/// Picks out of thousands of messages the few worth showing to the AI, on the phone and without asking it: so the AI can
/// know a whole chat for about the price of its last messages. What tells something about a person (facts, plans,
/// dates, tastes, words rare in this chat) goes before small talk, and every period of the chat gets its share.
public enum RealGramChatDigest {
    public struct Line: Equatable {
        public let timestamp: Int32
        public let isOwn: Bool
        public let text: String

        public init(timestamp: Int32, isOwn: Bool, text: String) {
            self.timestamp = timestamp
            self.isOwn = isOwn
            self.text = text
        }
    }

    private struct Candidate {
        let index: Int
        let line: Line
        let score: Double
        let cost: Int
    }

    /// The longest a message is shown.
    private static let maxLength = 300
    /// What a line costs besides its text: the date and who wrote it.
    private static let lineOverhead = 22
    private static let periods = 12

    /// Beginnings of words that go with something worth remembering, by their first two letters: a chat may have a hundred
    /// thousand messages.
    private static let markers = Dictionary(grouping: [
        "днюх", "родил", "исполни", "работ", "учус", "учеб", "учёб", "универ", "школ", "экзам", "диплом", "мам", "пап", "сестр", "брат", "сын", "доч", "муж", "жена", "жене", "бабуш", "дедуш", "парень", "девушк", "друзь", "подруг", "кошк", "собак", "живу", "живём", "переех", "город", "люблю", "обожаю", "ненавиж", "нрав", "бесит", "аллерг", "боле", "болит", "врач", "мечта", "хочу", "планир", "отпуск", "поед", "договор", "обеща", "встреч", "помни", "забудь", "важно", "зовут", "боюсь", "любим", "увлека", "занима", "свадь", "расста",
        "birthday", "born", "work", "job", "study", "school", "exam", "mom", "dad", "sister", "brother", "husband", "wife", "friend", "moved", "love", "hate", "favourite", "favorite", "allerg", "doctor", "dream", "plan", "trip", "promise", "meet", "remember", "afraid"
    ], by: { String($0.prefix(2)) })
    private static let firstPerson: Set<String> = ["я", "мне", "меня", "мой", "моя", "моё", "мои", "моего", "моей", "i", "my", "me", "i'm"]
    /// Messages with these are never picked.
    private static let secrets: [String] = ["парол", "password", "passcode", "cvv", "cvc", "пин-код", "пинкод", "код подтвержд", "seed phrase"]

    /// The most telling of `lines` (any order) within `maxCharacters`, oldest first.
    public static func select(_ lines: [Line], maxCharacters: Int) -> [Line] {
        var seen = Set<String>()
        var kept: [(line: Line, lowered: String, words: [String])] = []
        for line in lines.sorted(by: { $0.timestamp < $1.timestamp }) {
            var text = line.text.components(separatedBy: .whitespacesAndNewlines).filter { !$0.isEmpty && !$0.hasPrefix("http://") && !$0.hasPrefix("https://") }.joined(separator: " ")
            let lowered = text.lowercased()
            if self.isSecret(lowered) || !seen.insert(lowered).inserted {
                continue
            }
            let words = lowered.split(whereSeparator: { !$0.isLetter && $0 != "'" }).map(String.init)
            let letters = words.reduce(0) { $0 + $1.count }
            // "Ага", "ок", "спокойной ночи" and the like tell nothing.
            if words.count < 3 && letters < 14 && !lowered.contains(where: { $0.isNumber }) {
                continue
            }
            if letters < 4 {
                continue
            }
            if text.count > self.maxLength {
                text = String(text.prefix(self.maxLength)) + "…"
            }
            kept.append((Line(timestamp: line.timestamp, isOwn: line.isOwn, text: text), lowered, words))
        }
        let total = kept.reduce(0) { $0 + $1.line.text.count + self.lineOverhead }
        if total <= maxCharacters {
            return kept.map { $0.line }
        }

        // In how many messages each word stands, by its beginning: endings change from case to case.
        var frequency: [String: Int] = [:]
        for item in kept {
            for stem in self.stems(item.words) {
                frequency[stem, default: 0] += 1
            }
        }
        let scale = log(Double(kept.count) + 1.0)
        let candidates = kept.enumerated().map { index, item -> Candidate in
            let rare = self.stems(item.words).map { log((Double(kept.count) + 1.0) / Double(frequency[$0] ?? 1)) / scale }.sorted(by: >).prefix(5)
            var score = rare.reduce(0.0, +) / 5.0
            let telling = item.words.filter { word in
                return (self.markers[String(word.prefix(2))] ?? []).contains(where: { word.hasPrefix($0) })
            }
            score += 0.45 * Double(min(3, Set(telling).count))
            if item.lowered.contains(where: { $0.isNumber }) {
                score += 0.2
            }
            if item.words.contains(where: { self.firstPerson.contains($0) }) {
                score += 0.2
            }
            score += 0.3 * min(1.0, Double(item.line.text.count) / 90.0)
            // The card is about the other person.
            if item.line.isOwn {
                score *= 0.7
            }
            return Candidate(index: index, line: item.line, score: score, cost: item.line.text.count + self.lineOverhead)
        }

        var chosen = Set<Int>()
        var left = maxCharacters
        func take(_ from: [Candidate], limit: Int) {
            var limit = min(limit, left)
            for candidate in from.sorted(by: { $0.score > $1.score }) where !chosen.contains(candidate.index) && candidate.cost <= limit {
                chosen.insert(candidate.index)
                limit -= candidate.cost
                left -= candidate.cost
                if limit < self.lineOverhead {
                    break
                }
            }
        }
        // Over half of the room is shared out evenly, so old times are not crowded out; the best of the rest fill it up.
        let share = maxCharacters * 6 / 10 / self.periods
        let size = max(1, (candidates.count + self.periods - 1) / self.periods)
        for start in stride(from: 0, to: candidates.count, by: size) {
            take(Array(candidates[start ..< min(candidates.count, start + size)]), limit: share)
        }
        take(candidates, limit: left)
        return candidates.filter { chosen.contains($0.index) }.map { $0.line }
    }

    private static func stems(_ words: [String]) -> Set<String> {
        return Set(words.filter { $0.count >= 4 }.map { String($0.prefix(5)) })
    }

    /// Passwords, and numbers as long as a card's.
    private static func isSecret(_ lowered: String) -> Bool {
        if self.secrets.contains(where: { lowered.contains($0) }) {
            return true
        }
        var run = 0
        for character in lowered {
            if character.isNumber {
                run += 1
                if run >= 13 {
                    return true
                }
            } else if character != " " && character != "-" {
                run = 0
            }
        }
        return false
    }
}
