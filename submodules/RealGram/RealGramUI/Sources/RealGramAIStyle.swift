import Foundation
import TelegramCore

/// How the user really writes in a chat, measured from their own messages rather than left to the model's fancy:
/// how long their messages are, how many they send in a row, how fast they answer, capitals, punctuation, emoji,
/// swearing, and a set of real examples. The auto-reply writes to these numbers and keeps its bursts within them.
struct RealGramAIStyle {
    /// Messages of theirs it was measured on.
    let sampleCount: Int
    let medianLength: Int
    let longLength: Int
    /// Messages sent in a row (one burst: no more than 90 s apart, nobody else in between).
    let medianBurst: Int
    let longBurst: Int
    /// Seconds from the other person's message to the user's answer, when they answered within 20 minutes.
    let medianReplyDelay: Double?
    let lowercaseShare: Double
    let endPunctuationShare: Double
    let emojiShare: Double
    let bracketSmileShare: Double
    let swearShare: Double
    let replyQuoteShare: Double
    let examples: [String]

    /// The most messages one answer may have.
    var maxParts: Int {
        return max(1, min(4, self.longBurst))
    }

    private static let swearStems = ["хуй", "хуе", "хуё", "хуя", "пизд", "еба", "бля", "ебан", "ебат", "ебу", "ёб", "сука", "нахер", "нахуй", "заеб", "fuck", "shit"]

    private static func median(_ values: [Int]) -> Int {
        let sorted = values.sorted()
        return sorted.isEmpty ? 0 : sorted[sorted.count / 2]
    }

    private static func percentile80(_ values: [Int]) -> Int {
        let sorted = values.sorted()
        return sorted.isEmpty ? 0 : sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.8))]
    }

    /// `messages`: the chat, oldest first (for bursts and reply times). `ownMessages`: more of the user's own messages,
    /// any order (for the rest); `messages`' outgoing ones are used when it is empty.
    init(messages: [EngineMessage], ownMessages: [EngineMessage]) {
        var own = ownMessages.isEmpty ? messages.filter { !$0.flags.contains(.Incoming) } : ownMessages
        own = own.filter { $0.forwardInfo == nil && !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        own.sort(by: { $0.timestamp < $1.timestamp })
        let texts = own.map { $0.text.trimmingCharacters(in: .whitespacesAndNewlines) }
        self.sampleCount = texts.count

        let lengths = texts.map { $0.count }
        self.medianLength = RealGramAIStyle.median(lengths)
        self.longLength = RealGramAIStyle.percentile80(lengths)

        var bursts: [Int] = []
        var delays: [Int] = []
        var current = 0
        var lastOutgoing: Int32?
        var lastIncoming: Int32?
        for message in messages.sorted(by: { $0.timestamp < $1.timestamp }) {
            if message.flags.contains(.Incoming) {
                if current > 0 {
                    bursts.append(current)
                    current = 0
                }
                lastIncoming = message.timestamp
                lastOutgoing = nil
            } else {
                if let lastOutgoing, message.timestamp - lastOutgoing <= 90 {
                    current += 1
                } else {
                    if current > 0 {
                        bursts.append(current)
                    }
                    current = 1
                    if let lastIncoming {
                        let delay = Int(message.timestamp - lastIncoming)
                        if delay >= 0 && delay <= 20 * 60 {
                            delays.append(delay)
                        }
                    }
                }
                lastOutgoing = message.timestamp
                lastIncoming = nil
            }
        }
        if current > 0 {
            bursts.append(current)
        }
        self.medianBurst = max(1, RealGramAIStyle.median(bursts))
        self.longBurst = max(1, RealGramAIStyle.percentile80(bursts))
        self.medianReplyDelay = delays.count >= 3 ? Double(RealGramAIStyle.median(delays)) : nil

        func share(_ predicate: (String) -> Bool) -> Double {
            return texts.isEmpty ? 0.0 : Double(texts.filter(predicate).count) / Double(texts.count)
        }
        self.lowercaseShare = share { text in
            guard let first = text.first(where: { $0.isLetter }) else {
                return false
            }
            return first.isLowercase
        }
        self.endPunctuationShare = share { text in
            guard let last = text.last else {
                return false
            }
            return ".!?…".contains(last)
        }
        self.emojiShare = share { text in
            return text.unicodeScalars.contains(where: { $0.properties.isEmojiPresentation })
        }
        self.bracketSmileShare = share { text in
            return text.hasSuffix(")") && !text.contains("(")
        }
        self.swearShare = share { text in
            let lowered = text.lowercased()
            return RealGramAIStyle.swearStems.contains(where: { lowered.contains($0) })
        }
        self.replyQuoteShare = own.isEmpty ? 0.0 : Double(own.filter { message in
            return message.attributes.contains(where: { $0 is ReplyMessageAttribute })
        }.count) / Double(own.count)

        // The newest ones, at most 40, none longer than 300 characters, each once.
        var examples: [String] = []
        var seen = Set<String>()
        for text in texts.reversed() where text.count <= 300 {
            if seen.insert(text.lowercased()).inserted {
                examples.append(text.replacingOccurrences(of: "\n", with: " / "))
            }
            if examples.count >= 40 {
                break
            }
        }
        self.examples = examples.reversed()
    }

    private static func describe(_ share: Double, often: String, sometimes: String, rarely: String, never: String) -> String {
        if share >= 0.6 {
            return often
        } else if share >= 0.25 {
            return sometimes
        } else if share > 0.03 {
            return rarely
        } else {
            return never
        }
    }

    /// The profile for a prompt: numbers and examples, and what follows from them.
    func prompt(name: String) -> String {
        if self.sampleCount < 5 {
            return "There are too few of \(name)'s own messages to measure their style: write short, plain, neutral messages, one at a time."
        }
        var lines: [String] = ["How \(name) really writes (measured on \(self.sampleCount) of their messages; follow it exactly):"]
        lines.append("- Length: usually about \(self.medianLength) characters, rarely more than \(max(self.longLength, self.medianLength)). Never write longer messages than they do.")
        lines.append("- Messages in a row: usually \(self.medianBurst), at most \(self.maxParts). Never send more in one go.")
        lines.append("- " + RealGramAIStyle.describe(self.lowercaseShare, often: "Starts messages with a small letter.", sometimes: "Starts messages with a small or a capital letter.", rarely: "Usually starts messages with a capital letter.", never: "Starts messages with a capital letter."))
        lines.append("- " + RealGramAIStyle.describe(self.endPunctuationShare, often: "Ends messages with a full stop, ! or ?.", sometimes: "Ends messages with punctuation only sometimes.", rarely: "Hardly ever ends a message with a full stop.", never: "Never ends a message with a full stop."))
        lines.append("- Emoji: " + RealGramAIStyle.describe(self.emojiShare, often: "often.", sometimes: "sometimes.", rarely: "rarely.", never: "never; do not use any."))
        if self.bracketSmileShare > 0.03 {
            lines.append("- Uses ')' as a smile " + RealGramAIStyle.describe(self.bracketSmileShare, often: "often.", sometimes: "sometimes.", rarely: "now and then.", never: "never."))
        }
        lines.append("- Swearing: " + RealGramAIStyle.describe(self.swearShare, often: "often.", sometimes: "sometimes.", rarely: "rarely.", never: "never; do not swear."))
        lines.append("- Replies with a quote (reply_to): " + RealGramAIStyle.describe(self.replyQuoteShare, often: "often.", sometimes: "sometimes.", rarely: "rarely: use reply_to only when it would be unclear otherwise.", never: "never: leave reply_to null."))
        lines.append("Their own messages, newest last (copy their words, slang and manner, never their content):")
        for example in self.examples {
            lines.append("  | \(example)")
        }
        return lines.joined(separator: "\n")
    }
}
