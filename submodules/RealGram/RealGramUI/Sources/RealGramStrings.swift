import Foundation
import TelegramPresentationData

/// RealGram's interface texts: Russian when the app's language is Russian, English otherwise. The deletion notice
/// and the credit line are the same in both (`RealGramTexts`).
public struct RealGramStringsTable {
    public let title: String
    public let messagesHeader: String
    public let saveDeletedMessages: String
    public let saveDeletedMedia: String
    public let saveEditHistory: String
    public let noticeHeader: String
    public let sendNoticePrivate: String
    public let sendNoticeGroups: String
    public let noticeFooterPrefix: String
    public let ghostHeader: String
    public let ghostNoReadReceipts: String
    public let ghostNoOnline: String
    public let ghostNoTyping: String
    public let ghostFooter: String
    public let deletedLabel: String
    public let editHistory: String
    public let editHistoryCurrent: String
}

public enum RealGramStrings {
    public static func s(_ presentationData: PresentationData) -> RealGramStringsTable {
        let code = presentationData.strings.baseLanguageCode
        return code == "ru" || code.hasPrefix("ru-") ? russian : english
    }

    private static let russian = RealGramStringsTable(
        title: "RealGram",
        messagesHeader: "СООБЩЕНИЯ",
        saveDeletedMessages: "Сохранять удалённые сообщения",
        saveDeletedMedia: "Сохранять медиа удалённых",
        saveEditHistory: "Сохранять историю правок",
        noticeHeader: "УВЕДОМЛЕНИЕ В ЧАТ",
        sendNoticePrivate: "Писать об удалении в личных чатах",
        sendNoticeGroups: "Писать об удалении в группах",
        noticeFooterPrefix: "Когда собеседник удаляет сообщение, в чат отправляется:",
        ghostHeader: "РЕЖИМ ПРИЗРАКА",
        ghostNoReadReceipts: "Не отправлять «прочитано»",
        ghostNoOnline: "Не показывать «в сети»",
        ghostNoTyping: "Не показывать «печатает»",
        ghostFooter: "Отправка своего сообщения в чат сервер всё равно считает прочтением.",
        deletedLabel: "🗑 удалено",
        editHistory: "История правок",
        editHistoryCurrent: "сейчас"
    )

    private static let english = RealGramStringsTable(
        title: "RealGram",
        messagesHeader: "MESSAGES",
        saveDeletedMessages: "Keep Deleted Messages",
        saveDeletedMedia: "Keep Media of Deleted Messages",
        saveEditHistory: "Keep Edit History",
        noticeHeader: "NOTICE IN CHAT",
        sendNoticePrivate: "Post Notice in Private Chats",
        sendNoticeGroups: "Post Notice in Groups",
        noticeFooterPrefix: "When someone deletes a message, this is sent to the chat:",
        ghostHeader: "GHOST MODE",
        ghostNoReadReceipts: "Don't Send Read Receipts",
        ghostNoOnline: "Don't Show Online",
        ghostNoTyping: "Don't Show Typing",
        ghostFooter: "Sending a message to a chat still marks it as read on the server.",
        deletedLabel: "🗑 deleted",
        editHistory: "Edit History",
        editHistoryCurrent: "now"
    )
}
