import Foundation
import UIKit
import Display
import TelegramCore
import TelegramPresentationData
import AccountContext
import UndoUI
import ProfileModel
import RealGramCore
import RealGramUI

/// RealGram's items at the end of a profile's More menu: the AI assistant about this chat, the AI's auto-reply (private
/// chats and groups), the person's card, the AI they may call, the peace mode, live translation, the chat's kept deleted messages and its ID.
func profileRealGramMenuEntries(context: AccountContext, peerId: EnginePeer.Id, peer: EnginePeer?) -> [ProfileMenuEntry] {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let strings = RealGramStrings.s(presentationData)
    var entries: [ProfileMenuEntry] = [.separator]
    entries.append(.item(ProfileMenuItem(kind: .realGram(title: RealGramStrings.t(presentationData, "ИИ-ассистент", "AI Assistant"), icon: "Bots"), action: .realGram("assistant"))))
    let isPerson = peerId.namespace == Namespaces.Peer.CloudUser && peerId != context.account.peerId
    let isGroup = peer.map { RealGramAIGroupReply.isGroup($0) } ?? false
    if isPerson || isGroup {
        let isOn = RealGramAISettings.shared.isAutoReplyEnabled(accountPeerId: context.account.peerId.toInt64(), peerId: peerId.toInt64())
        let title = isOn ? RealGramStrings.t(presentationData, "ИИ-автоответ включён", "AI Auto-Reply Is On") : RealGramStrings.t(presentationData, "ИИ-автоответ", "AI Auto-Reply")
        entries.append(.item(ProfileMenuItem(kind: .realGram(title: title, icon: "Reply"), action: .realGram("autoReply"))))
    }
    if isPerson {
        let guestIsOn = RealGramGuestAI.shared.isEnabled(accountPeerId: context.account.peerId.toInt64(), peerId: peerId.toInt64())
        let guestTitle = guestIsOn ? RealGramStrings.t(presentationData, "Остановить ИИ для собеседника", "Stop AI for Them") : RealGramStrings.t(presentationData, "ИИ для собеседника", "AI for Them")
        entries.append(.item(ProfileMenuItem(kind: .realGram(title: guestTitle, icon: "Bots"), action: .realGram("guestAI"))))
        entries.append(.item(ProfileMenuItem(kind: .realGram(title: RealGramStrings.t(presentationData, "Карточка человека", "Person Card"), icon: "User"), action: .realGram("card"))))
        entries.append(.item(ProfileMenuItem(kind: .realGram(title: RealGramStrings.t(presentationData, "Мирный режим", "Peace Mode"), icon: "Reactions"), action: .realGram("peace"))))
    }
    if peerId.namespace != Namespaces.Peer.SecretChat {
        if peerId != context.account.peerId {
            entries.append(.item(ProfileMenuItem(kind: .realGram(title: RealGramStrings.t(presentationData, "Живой перевод", "Live Translation"), icon: "Translate"), action: .realGram("translation"))))
        }
        entries.append(.item(ProfileMenuItem(kind: .realGram(title: strings.deletedMessages, icon: "Delete"), action: .realGram("deleted"))))
    }
    entries.append(.item(ProfileMenuItem(kind: .realGram(title: strings.copyPeerId, icon: "Copy"), action: .realGram("copyId"))))
    return entries
}

final class ProfileRealGramHandler: ProfileActionHandler {
    private let environment: ProfileActionEnvironment

    init(environment: ProfileActionEnvironment) {
        self.environment = environment
    }

    func perform(_ action: ProfileAction, source: ProfileActionSource) -> Bool {
        guard case let .realGram(name) = action else {
            return false
        }
        let environment = self.environment
        let context = environment.context
        let peerId = environment.chatPeerId
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        switch name {
        case "assistant":
            environment.push(realGramAssistantController(context: context, focusPeerId: peerId))
        case "autoReply":
            environment.push(realGramAutoReplyChatController(context: context, peerId: peerId))
        case "guestAI":
            let text = realGramToggleGuestAI(context: context, peerId: peerId)
            environment.present(UndoOverlayController(presentationData: presentationData, content: .info(title: nil, text: text, timeout: nil, customUndoText: nil), elevatedLayout: false, animateInAsReplacement: false, action: { _ in return false }), in: .current)
        case "card":
            environment.push(realGramPersonCardController(context: context, peerId: peerId))
        case "peace":
            environment.push(realGramPeaceController(context: context, peerId: peerId))
        case "translation":
            environment.push(realGramTranslationController(context: context, peerId: peerId))
        case "deleted":
            environment.push(realGramDeletedMessagesController(context: context, peerId: peerId))
        case "copyId":
            UIPasteboard.general.string = realGramPeerIdText(peerId)
            environment.present(UndoOverlayController(presentationData: presentationData, content: .copy(text: RealGramStrings.s(presentationData).peerIdCopied), elevatedLayout: false, animateInAsReplacement: false, action: { _ in return false }), in: .current)
        default:
            break
        }
        return true
    }
}
