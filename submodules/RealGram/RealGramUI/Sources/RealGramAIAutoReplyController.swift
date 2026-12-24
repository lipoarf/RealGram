import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import LocalizedPeerData
import PresentationDataUtils
import ItemListUI
import AccountContext
import RealGramCore
import RealGramIcons

/// RealGram ▸ Auto-Replies: the chats the AI answers in, the one stop for all of them, and what it did and why.
public func realGramAIAutoReplyController(context: AccountContext) -> ViewController {
    let accountPeerId = context.account.peerId.toInt64()
    let settings = RealGramAISettings.shared
    weak var weakController: ItemListController?
    let peersById = Atomic<[Int64: EnginePeer]>(value: [:])
    let journalById = Atomic<[Int64: RealGramAIAutoReplyJournal.Entry]>(value: [:])
    let journalLimit = ValuePromise<Int>(30, ignoreRepeated: true)

    let chatActions: (Int64) -> Void = { peerId in
        guard let peer = peersById.with({ $0[peerId] }) else {
            return
        }
        let isOn = settings.isAutoReplyEnabled(accountPeerId: accountPeerId, peerId: peerId)
        let sheet = realGramActionSheet(presentationData: context.sharedContext.currentPresentationData.with { $0 }, title: nil, actions: [
            (realGramText(context, "Открыть чат", "Open the Chat"), false, {
                realGramOpenChat(context: context, from: weakController, peer: peer)
            }),
            (peer.id.namespace == Namespaces.Peer.CloudUser ? realGramText(context, "Настроение и группа", "Mood and Group") : realGramText(context, "Когда и как писать", "When and How to Write"), false, {
                weakController?.push(realGramAutoReplyChatController(context: context, peerId: peer.id))
            }),
            (realGramText(context, "Что ИИ знает об этом чате", "What the AI Knows About This Chat"), false, {
                weakController?.push(realGramAIChatMemoryController(context: context, peerId: peer.id))
            }),
            (isOn ? realGramText(context, "Выключить автоответ", "Turn Auto-Reply Off") : realGramText(context, "Включить автоответ", "Turn Auto-Reply On"), isOn, {
                settings.setAutoReply(accountPeerId: accountPeerId, peerId: peerId, enabled: !isOn)
            })
        ])
        weakController?.present(sheet, in: .window(.root))
    }

    let arguments = RealGramListArguments(context: context, tap: { id in
        if id == "add" {
            let picker = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: [.onlyWriteable, .onlyPrivateChats, .excludeSecretChats, .excludeSavedMessages, .excludeBots, .excludeDisabled], hasContactSelector: false, hasGlobalSearch: false, title: realGramText(context, "Где отвечать", "Where to Answer")))
            picker.peerSelected = { [weak picker] peer, _ in
                if case let .user(user) = peer, user.botInfo == nil, peer.id != context.account.peerId {
                    settings.setAutoReply(accountPeerId: accountPeerId, peerId: peer.id.toInt64(), enabled: true)
                }
                picker?.dismiss()
            }
            weakController?.push(picker)
        } else if id == "addGroupChat" {
            let picker = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: [.onlyWriteable, .onlyGroups, .excludeDisabled], hasContactSelector: false, hasGlobalSearch: false, title: realGramText(context, "В какой группе", "In Which Group")))
            picker.peerSelected = { [weak picker] peer, _ in
                picker?.dismiss()
                if RealGramAIGroupReply.isGroup(peer) {
                    settings.setAutoReply(accountPeerId: accountPeerId, peerId: peer.id.toInt64(), enabled: true)
                    // Which of the group's switches to turn on is the next question.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: {
                        weakController?.push(realGramAutoReplyChatController(context: context, peerId: peer.id))
                    })
                }
            }
            weakController?.push(picker)
        } else if id == "groups" {
            weakController?.push(realGramGroupsController(context: context))
        } else if id == "offAll" {
            let sheet = realGramActionSheet(presentationData: context.sharedContext.currentPresentationData.with { $0 }, title: realGramText(context, "Список чатов очистится. Чтобы остановить автоответы на время, хватит «Стоп».", "The list of chats will be cleared. To stop for a while, Stop is enough."), actions: [
                (realGramText(context, "Выключить во всех чатах", "Turn Off in All Chats"), true, {
                    for peerId in settings.autoReplyPeerIds(accountPeerId: accountPeerId) {
                        settings.setAutoReply(accountPeerId: accountPeerId, peerId: peerId, enabled: false)
                    }
                })
            ])
            weakController?.present(sheet, in: .window(.root))
        } else if id == "clearJournal" {
            RealGramAIAutoReplyJournal.shared.clear(accountPeerId: accountPeerId)
        } else if id == "more" {
            journalLimit.set(200)
        } else if id.hasPrefix("chat."), let peerId = Int64(id.dropFirst(5)) {
            chatActions(peerId)
        } else if id.hasPrefix("entry."), let entryId = Int64(id.dropFirst(6)), let entry = journalById.with({ $0[entryId] }) {
            chatActions(entry.peerId)
        }
    }, toggle: { _, value in
        settings.setAutoReplyPaused(value)
    })

    let data = combineLatest(queue: .mainQueue(), realGramAISettingsSignal(), realGramChanges(RealGramAIAutoReplyJournal.didChangeNotification), journalLimit.get(), realGramChanges(RealGramManners.didChangeNotification))
    |> mapToSignal { config, _, limit, _ -> Signal<(RealGramAIConfig, [Int64], [RealGramAIAutoReplyJournal.Entry], Bool, [Int64: EnginePeer]), NoError> in
        let chats = settings.autoReplyPeerIds(accountPeerId: accountPeerId)
        let all = RealGramAIAutoReplyJournal.shared.entries(accountPeerId: accountPeerId)
        let journal = Array(all.suffix(limit).reversed())
        let hasMore = all.count > journal.count
        return realGramPeerMap(context: context, peerIds: Array(Set(chats + journal.map { $0.peerId })))
        |> map { peers -> (RealGramAIConfig, [Int64], [RealGramAIAutoReplyJournal.Entry], Bool, [Int64: EnginePeer]) in
            return (config, chats, journal, hasMore, peers)
        }
    }
    let sections = data
    |> deliverOnMainQueue
    |> map { config, chats, journal, hasMore, peers -> [[RealGramListRow]] in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let _ = peersById.swap(peers)
        let _ = journalById.swap(Dictionary(journal.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }))
        func title(_ peerId: Int64) -> String {
            return peers[peerId]?.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) ?? "?"
        }
        let isPaused = settings.isAutoReplyPaused

        var stopText = isPaused ? realGramText(context, "Автоответы остановлены во всех аккаунтах. Чаты в списке сохранены.", "Auto-replies are stopped in all accounts. The chats stay in the list.") : realGramText(context, "Останавливает автоответы сразу во всех чатах и аккаунтах, даже ответ, который ИИ уже готовит.", "Stops auto-replies at once in all chats and accounts, even an answer the AI is preparing.")
        if !config.isReady {
            stopText += "\n\n" + realGramText(context, "ИИ не настроен: добавьте ключ в настройках ИИ, без него автоответ молчит.", "The AI is not set up: add a key in AI Settings, there are no replies without it.")
        }
        if !RealGramSettings.shared.values.backgroundNotifications {
            stopText += "\n\n" + realGramText(context, "«Уведомления без push» выключены: автоответ работает, только пока RealGram открыт.", "Notifications Without Push is off: replies go out only while RealGram is open.")
        }
        var result: [[RealGramListRow]] = [[
            RealGramListRow("paused", .toggle(realGramText(context, "Стоп", "Stop"), isPaused)),
            RealGramListRow("pausedFooter", .footer(stopText))
        ]]

        var chatRows = [RealGramListRow("chatsHeader", .header(realGramText(context, "ГДЕ ВКЛЮЧЁН", "WHERE IT IS ON")))]
        for peerId in chats.sorted(by: { title($0) < title($1) }) {
            guard let peer = peers[peerId] else {
                continue
            }
            var detail = realGramText(context, "Ещё не отвечал", "No replies yet")
            if let last = journal.first(where: { $0.peerId == peerId }) {
                detail = realGramJournalText(context, last)
            }
            if peer.id.namespace != Namespaces.Peer.CloudUser {
                let reply = settings.groupReply(accountPeerId: accountPeerId, peerId: peerId)
                let mode: String
                switch (reply.answersMentions, reply.joinsConversation) {
                case (true, true):
                    mode = realGramText(context, "Упоминания и беседа", "Mentions and talk")
                case (true, false):
                    mode = realGramText(context, "Только упоминания", "Mentions only")
                case (false, true):
                    mode = realGramText(context, "Беседа", "Talk")
                case (false, false):
                    mode = realGramText(context, "Молчит", "Silent")
                }
                detail = mode + " · " + detail
            }
            let mood = RealGramManners.shared.effectiveMood(accountPeerId: accountPeerId, peerId: peerId)
            if mood != .usual {
                detail = realGramMoodTitle(context, mood) + " · " + detail
            }
            chatRows.append(RealGramListRow("chat.\(peerId)", .peer(peer, detail: realGramOneLine(detail), label: RealGramManners.shared.group(accountPeerId: accountPeerId, peerId: peerId)?.name ?? "")))
        }
        chatRows.append(RealGramListRow("add", .action(realGramText(context, "Добавить личный чат", "Add a Private Chat"), isDestructive: false)))
        chatRows.append(RealGramListRow("addGroupChat", .action(realGramText(context, "Добавить группу", "Add a Group Chat"), isDestructive: false)))
        if !chats.isEmpty {
            chatRows.append(RealGramListRow("offAll", .action(realGramText(context, "Выключить во всех чатах", "Turn Off in All Chats"), isDestructive: true)))
        }
        chatRows.append(RealGramListRow("chatsFooter", .footer(realGramText(context, "Нажмите на чат, чтобы настроить ответы, открыть его, посмотреть память ИИ или выключить автоответ.", "Tap a chat to set up its replies, open it, see the AI's memory of it or turn auto-reply off."))))
        result.append(chatRows)
        result.append([
            RealGramListRow("groups", .disclosure(realGramText(context, "Группы людей", "Groups of People"), label: "\(RealGramManners.shared.groups(accountPeerId: accountPeerId).count)", icon: RealGramIcons.guestSettingsIcon)),
            RealGramListRow("groupsFooter", .footer(realGramText(context, "С друзьями свободно, по работе на «вы»: у каждой группы своя манера.", "Freely to friends, politely at work: each group in its own manner.")))
        ])

        if !journal.isEmpty {
            var journalRows = [RealGramListRow("journalHeader", .header(realGramText(context, "ЧТО ДЕЛАЛ", "WHAT IT DID")))]
            for entry in journal {
                journalRows.append(RealGramListRow("entry.\(entry.id)", .text("\(realGramShortDate(entry.timestamp)) · \(title(entry.peerId))\n\(realGramJournalText(context, entry))")))
            }
            if hasMore {
                journalRows.append(RealGramListRow("more", .action(realGramText(context, "Показать раньше", "Show Earlier"), isDestructive: false)))
            }
            journalRows.append(RealGramListRow("clearJournal", .action(realGramText(context, "Очистить журнал", "Clear the Journal"), isDestructive: true)))
            result.append(journalRows)
        }
        return result
    }
    let controller = realGramListController(context: context, title: ("Автоответы", "Auto-Replies"), hero: ("arrowshape.turn.up.left.fill", RealGramIcons.aiColors, ("ИИ отвечает людям вместо вас в выбранных чатах, в вашем стиле.", "The AI answers people for you in the chats you choose, in your style.")), arguments: arguments, sections: sections)
    weakController = controller
    return controller
}

private func realGramJournalText(_ context: AccountContext, _ entry: RealGramAIAutoReplyJournal.Entry) -> String {
    switch entry.kind {
    case .sent:
        return realGramText(context, "Ответил: ", "Replied: ") + entry.text
    case .skipped, .handoff, .error, .guest:
        return entry.text.prefix(1).uppercased() + String(entry.text.dropFirst())
    }
}
