import Foundation

/// The one source of RealGram's fixed texts (TelegramCore sends the notice, the UI shows the credit).
public enum RealGramTexts {
    public static let deletionNotice = "Удалённое сообщение сохранено через систему RealGram · разработал Masezev"
    public static let credit = "RealGram · разработал Masezev"

    /// The mark in a kept deleted message's time line (a word, no emoji): Russian for a Russian interface, English otherwise.
    public static func deletedLabel(languageCode: String) -> String {
        return languageCode == "ru" || languageCode.hasPrefix("ru-") ? "удалено" : "deleted"
    }
}
