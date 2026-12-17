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
    public let ghostMode: String
    public let ghostPartsHeader: String
    public let ghostNoReadReceipts: String
    public let ghostNoOnline: String
    public let ghostNoTyping: String
    public let ghostNoStoryViews: String
    public let ghostFooter: String
    public let backgroundHeader: String
    public let backgroundNotifications: String
    public let backgroundFooter: String
    public let protectionHeader: String
    public let bypassCopyProtection: String
    public let protectionFooter: String
    public let editHistory: String
    public let editHistoryCurrent: String
    public let deletedMessages: String
    public let deletedMessagesEmpty: String
    public let copyPeerId: String
    public let peerIdCopied: String
}

public enum RealGramStrings {
    public static func s(_ presentationData: PresentationData) -> RealGramStringsTable {
        return RealGramStrings.isRussian(presentationData) ? russian : english
    }

    public static func isRussian(_ presentationData: PresentationData) -> Bool {
        let code = presentationData.strings.baseLanguageCode
        return code == "ru" || code.hasPrefix("ru-")
    }

    /// A text of RealGram's newer screens: Russian or English, as `s(_:)` picks.
    public static func t(_ presentationData: PresentationData, _ russian: String, _ english: String) -> String {
        return RealGramStrings.isRussian(presentationData) ? russian : english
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
        ghostMode: "Режим призрака",
        ghostPartsHeader: "ЧТО СКРЫВАЕТ ПРИЗРАК",
        ghostNoReadReceipts: "Не отправлять «прочитано» и «прослушано»",
        ghostNoOnline: "Не показывать «в сети»",
        ghostNoTyping: "Не показывать «печатает»",
        ghostNoStoryViews: "Не отмечать истории просмотренными",
        ghostFooter: "Один переключатель включает и выключает призрака целиком. Отправка своего сообщения в чат сервер всё равно считает прочтением.",
        backgroundHeader: "УВЕДОМЛЕНИЯ",
        backgroundNotifications: "Уведомления без push",
        backgroundFooter: "Telegram не присылает push в переподписанное приложение, поэтому RealGram остаётся работать в фоне (тихий звук) и сам показывает уведомления о новых сообщениях. Работает, пока RealGram не смахнут из списка приложений. После перезагрузки iPhone или смахивания откройте RealGram один раз. Расходует больше батареи.",
        protectionHeader: "ЗАЩИЩЁННЫЕ ЧАТЫ",
        bypassCopyProtection: "Сохранять и пересылать из защищённых",
        protectionFooter: "В каналах и чатах с запретом копирования можно копировать текст, сохранять фото и видео и пересылать. Пересылка уходит копией: медиа сначала скачивается и загружается заново.",
        editHistory: "История правок",
        editHistoryCurrent: "сейчас",
        deletedMessages: "Удалённые сообщения",
        deletedMessagesEmpty: "В этом чате пока нет сохранённых удалённых сообщений",
        copyPeerId: "Копировать ID",
        peerIdCopied: "ID скопирован"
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
        ghostMode: "Ghost Mode",
        ghostPartsHeader: "WHAT GHOST MODE HIDES",
        ghostNoReadReceipts: "Don't Send Read and Listened Receipts",
        ghostNoOnline: "Don't Show Online",
        ghostNoTyping: "Don't Show Typing",
        ghostNoStoryViews: "Don't Mark Stories as Viewed",
        ghostFooter: "One switch turns ghost mode on and off entirely. Sending a message to a chat still marks it as read on the server.",
        backgroundHeader: "NOTIFICATIONS",
        backgroundNotifications: "Notifications Without Push",
        backgroundFooter: "Telegram sends no push to a re-signed app, so RealGram keeps running in the background (on silent audio) and shows notifications for new messages itself. It works until RealGram is swiped away in the app switcher; after a restart of the iPhone or a swipe, open RealGram once. Uses more battery.",
        protectionHeader: "PROTECTED CHATS",
        bypassCopyProtection: "Save and Forward from Protected Chats",
        protectionFooter: "In channels and chats that restrict saving content you can copy text, save photos and videos, and forward. A forward goes out as a copy: its media is downloaded and uploaded again.",
        editHistory: "Edit History",
        editHistoryCurrent: "now",
        deletedMessages: "Deleted Messages",
        deletedMessagesEmpty: "No deleted messages kept in this chat yet",
        copyPeerId: "Copy ID",
        peerIdCopied: "ID copied"
    )
}
