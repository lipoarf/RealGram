import Foundation
import UIKit
import UserNotifications
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramStringFormatting
import LocalizedPeerData
import AccountContext
import RealGramCore

/// Notifications without push. A re-signed build gets no push from Telegram's servers, so while RealGram runs in the
/// background (`RealGramBackgroundKeepAlive`, or a background refresh) it posts a local notification for each new
/// message the connection delivers. Tapping it opens the chat: its user info has the `accountId`, `peerId` and
/// `threadId` keys the app delegate reads from Telegram's own notifications.
public enum RealGramLocalNotifications {
    /// `messageGroups`: the state manager's notification messages (one album or one message each) with whether the
    /// chat notifies. Muted chats, RealGram's kept copies of deleted messages and anything but cloud messages are left
    /// out.
    public static func post(context: AccountContext, messageGroups: [(messages: [EngineMessage], notify: Bool)]) {
        guard RealGramSettings.shared.values.backgroundNotifications else {
            return
        }
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let contentSettings = context.currentContentSettings.with { $0 }
        let center = UNUserNotificationCenter.current()

        for (messages, notify) in messageGroups {
            guard notify, let message = messages.first, message.id.namespace == Namespaces.Message.Cloud else {
                continue
            }
            guard let chatPeer = message.enginePeers[message.id.peerId] else {
                continue
            }

            let chatTitle = chatPeer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
            var body = descriptionStringForMessage(contentSettings: contentSettings, message: message, strings: presentationData.strings, nameDisplayOrder: presentationData.nameDisplayOrder, dateTimeFormat: presentationData.dateTimeFormat, accountPeerId: context.account.peerId).0.string
            if messages.count > 1, message.text.isEmpty {
                body = "\(body) (\(messages.count))"
            }

            let content = UNMutableNotificationContent()
            switch chatPeer {
            case .user, .secretChat:
                content.title = chatTitle
                content.body = body
            case let .channel(channel):
                content.title = chatTitle
                if case .group = channel.info, let author = message.author {
                    content.body = "\(author.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)): \(body)"
                } else {
                    content.body = body
                }
            default:
                content.title = chatTitle
                if let author = message.author {
                    content.body = "\(author.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)): \(body)"
                } else {
                    content.body = body
                }
            }
            content.sound = .default
            content.threadIdentifier = "\(message.id.peerId.toInt64())"
            var userInfo: [AnyHashable: Any] = [
                "accountId": context.account.id.int64,
                "peerId": message.id.peerId.toInt64()
            ]
            if let threadId = message.threadId, case let .channel(channel) = chatPeer, channel.isForumOrMonoForum {
                userInfo["threadId"] = threadId
            }
            content.userInfo = userInfo

            let identifier = "realgram-\(context.account.id.int64)-\(message.id.peerId.toInt64())-\(message.id.id)"
            center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil), withCompletionHandler: nil)
        }
    }

    /// RealGram's own notice about a chat (the AI handing a conversation back): tapping it opens the chat.
    public static func postNotice(context: AccountContext, peerId: EnginePeer.Id, title: String, body: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        content.threadIdentifier = "\(peerId.toInt64())"
        content.userInfo = [
            "accountId": context.account.id.int64,
            "peerId": peerId.toInt64()
        ]
        let identifier = "realgram-notice-\(context.account.id.int64)-\(peerId.toInt64())-\(Int(Date().timeIntervalSince1970))"
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil), withCompletionHandler: nil)
    }
}
