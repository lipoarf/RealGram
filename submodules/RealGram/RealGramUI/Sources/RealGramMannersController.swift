import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import LocalizedPeerData
import ItemListUI
import AccountContext
import RealGramCore
import RealGramIcons

func realGramMoodTitle(_ context: AccountContext, _ mood: RealGramMood) -> String {
    switch mood {
    case .usual:
        return realGramText(context, "Обычное", "Usual")
    case .warm:
        return realGramText(context, "Тёплое", "Warm")
    case .playful:
        return realGramText(context, "Весёлое", "Playful")
    case .calm:
        return realGramText(context, "Спокойное, по делу", "Calm, to the Point")
    case .busy:
        return realGramText(context, "Мне некогда", "No Time")
    case .quarrel:
        return realGramText(context, "Поссорились", "We Quarrelled")
    case .custom:
        return realGramText(context, "Своё", "My Own")
    }
}

private func realGramMoodHint(_ context: AccountContext, _ mood: RealGramMood) -> String {
    switch mood {
    case .usual:
        return realGramText(context, "Пишет так, как обычно пишете вы.", "Writes the way you usually do.")
    case .warm:
        return realGramText(context, "Больше заботы и поддержки.", "More care and support.")
    case .playful:
        return realGramText(context, "Легко и с шутками. Если человеку плохо, шутить перестанет.", "Light and joking. The jokes stop when they are upset.")
    case .calm:
        return realGramText(context, "Без лишних эмоций и шуток.", "Few emotions, no jokes.")
    case .busy:
        return realGramText(context, "Очень коротко. Может сказать, что вы напишете позже.", "Very short. May say you will write later.")
    case .quarrel:
        return realGramText(context, "Коротко и сухо, без шуток и смайлов. Не грубит, не обвиняет и не мирится за вас: извинения и серьёзный разговор оставит вам.", "Short and dry, no jokes or smiles. Never rude, never accuses or makes up for you: apologies and serious talk are left to you.")
    case .custom:
        return realGramText(context, "Опишите настроение своими словами.", "Describe the mood in your own words.")
    }
}

/// A name for a new group and how to write to its people.
private func realGramGroupTemplates(_ context: AccountContext) -> [(name: String, manner: String)] {
    return [
        (realGramText(context, "Друзья", "Friends"), realGramText(context, "Свободно, на «ты», со сленгом и шутками, как обычно с друзьями.", "Freely, with slang and jokes, as with friends.")),
        (realGramText(context, "Семья", "Family"), realGramText(context, "Тепло и уважительно, без мата и грубых шуток.", "Warmly and with respect, no swearing or rude jokes.")),
        (realGramText(context, "Работа", "Work"), realGramText(context, "Вежливо, на «вы», коротко и по делу, без сленга и смайлов.", "Politely, briefly and to the point, no slang or smiles.")),
        (realGramText(context, "Учёба", "Studies"), realGramText(context, "Дружелюбно, помогать с заданиями, без личных тем.", "Friendly, helping with tasks, no personal matters."))
    ]
}

private func realGramPaceTitle(_ context: AccountContext, _ pace: RealGramGroupReply.Pace) -> String {
    switch pace {
    case .rare:
        return realGramText(context, "Редко, не чаще раза в 10 минут", "Rarely, at Most Every 10 Minutes")
    case .usual:
        return realGramText(context, "Обычно, не чаще раза в 3 минуты", "Usual, at Most Every 3 Minutes")
    case .often:
        return realGramText(context, "Часто, не чаще раза в минуту", "Often, at Most Every Minute")
    }
}

/// How the auto-reply writes in one chat: on or off, its mood, and the group the person is in; in a group chat, when it
/// writes at all.
public func realGramAutoReplyChatController(context: AccountContext, peerId: EnginePeer.Id) -> ViewController {
    let isGroupChat = peerId.namespace != Namespaces.Peer.CloudUser
    let accountPeerId = context.account.peerId.toInt64()
    let chatId = peerId.toInt64()
    let manners = RealGramManners.shared
    let settings = RealGramAISettings.shared
    weak var weakController: ItemListController?

    let arguments = RealGramListArguments(context: context, tap: { id in
        if id == "mood.group" {
            manners.setMood(accountPeerId: accountPeerId, peerId: chatId, mood: nil)
        } else if id == "mood.custom" {
            let current = manners.mood(accountPeerId: accountPeerId, peerId: chatId)
            weakController?.push(realGramTextEditorController(context: context, title: ("Своё настроение", "My Own Mood"), text: current?.customText ?? "", placeholder: ("Устал после работы, отвечаю коротко, но без обид", "Tired after work, short answers, no hard feelings"), footer: ("ИИ будет писать в этом чате с таким настроением. Придумывать события и решать за вас он всё равно не станет.", "The AI will write in this chat in this mood. It still won't invent events or decide for you."), limit: 500, save: { text in
                if !text.isEmpty {
                    manners.setMood(accountPeerId: accountPeerId, peerId: chatId, mood: RealGramManners.ChatMood(mood: .custom, customText: text))
                }
            }))
        } else if id.hasPrefix("mood."), let mood = RealGramMood(rawValue: String(id.dropFirst(5))) {
            // The words of the own mood are kept for the next time.
            let text = manners.mood(accountPeerId: accountPeerId, peerId: chatId)?.customText ?? ""
            manners.setMood(accountPeerId: accountPeerId, peerId: chatId, mood: RealGramManners.ChatMood(mood: mood, customText: text))
        } else if id == "group.none" {
            manners.setGroup(accountPeerId: accountPeerId, peerId: chatId, groupId: nil)
        } else if id.hasPrefix("group."), let groupId = Int64(id.dropFirst(6)) {
            manners.setGroup(accountPeerId: accountPeerId, peerId: chatId, groupId: groupId)
        } else if id == "groups" {
            weakController?.push(realGramGroupsController(context: context))
        } else if id.hasPrefix("pace."), let pace = RealGramGroupReply.Pace(rawValue: String(id.dropFirst(5))) {
            settings.updateGroupReply(accountPeerId: accountPeerId, peerId: chatId) { $0.pace = pace }
        }
    }, toggle: { id, value in
        if id == "mentions" {
            settings.updateGroupReply(accountPeerId: accountPeerId, peerId: chatId) { $0.answersMentions = value }
        } else if id == "conversation" {
            settings.updateGroupReply(accountPeerId: accountPeerId, peerId: chatId) { $0.joinsConversation = value }
        } else {
            settings.setAutoReply(accountPeerId: accountPeerId, peerId: chatId, enabled: value)
        }
    })

    let sections = combineLatest(queue: .mainQueue(), realGramAISettingsSignal(), realGramChanges(RealGramManners.didChangeNotification))
    |> map { config, _ -> [[RealGramListRow]] in
        let isOn = settings.isAutoReplyEnabled(accountPeerId: accountPeerId, peerId: chatId)
        var footer = realGramText(context, "ИИ сам отвечает этому человеку вместо вас. Настроение и группу можно выбрать заранее.", "The AI answers this person for you. The mood and the group can be chosen beforehand.")
        if isGroupChat {
            footer = realGramText(context, "ИИ сам пишет в этой группе вместо вас. Когда именно, выберите ниже. Сообщения останутся для вас непрочитанными.", "The AI writes in this group for you. Choose below when. The messages stay unread for you.")
        }
        if !config.isReady {
            footer += "\n\n" + realGramText(context, "ИИ не настроен: добавьте ключ в настройках ИИ.", "The AI is not set up: add a key in AI Settings.")
        }
        if settings.isAutoReplyPaused {
            footer += "\n\n" + realGramText(context, "Сейчас нажат общий «Стоп»: Настройки ▸ RealGram ▸ Автоответы.", "Everything is stopped now: Settings ▸ RealGram ▸ Auto-Replies.")
        }
        var result: [[RealGramListRow]] = [[
            RealGramListRow("on", .toggle(realGramText(context, "ИИ-автоответ", "AI Auto-Reply"), isOn)),
            RealGramListRow("onFooter", .footer(footer))
        ]]
        if isGroupChat && isOn {
            let reply = settings.groupReply(accountPeerId: accountPeerId, peerId: chatId)
            var whenFooter: String
            switch (reply.answersMentions, reply.joinsConversation) {
            case (true, true):
                whenFooter = realGramText(context, "ИИ ответит, когда вас упомянут или ответят на ваше сообщение, и сам вступит в разговор, если есть что сказать.", "The AI answers when somebody mentions you or replies to you, and joins the talk by itself when it has something to say.")
            case (true, false):
                whenFooter = realGramText(context, "ИИ ответит, только когда вас упомянут через @ или ответят на ваше сообщение.", "The AI answers only when somebody mentions you with @ or replies to your message.")
            case (false, true):
                whenFooter = realGramText(context, "ИИ читает беседу в паузах и пишет, если есть что сказать. На упоминания отдельно не отвечает.", "The AI reads the talk when it pauses and writes when it has something to say. Mentions get no answer of their own.")
            case (false, false):
                whenFooter = realGramText(context, "Оба выключены: ИИ в этой группе молчит.", "Both are off: the AI is silent in this group.")
            }
            if reply.joinsConversation {
                whenFooter += "\n\n" + realGramText(context, "Чем чаще ИИ заглядывает в беседу, тем больше расход токенов.", "The oftener the AI looks at the talk, the more tokens it uses.")
            }
            var whenRows = [
                RealGramListRow("whenHeader", .header(realGramText(context, "КОГДА ПИСАТЬ", "WHEN TO WRITE"))),
                RealGramListRow("mentions", .toggle(realGramText(context, "Когда меня упомянули", "When I Am Mentioned"), reply.answersMentions)),
                RealGramListRow("conversation", .toggle(realGramText(context, "Поддерживать беседу", "Join the Conversation"), reply.joinsConversation))
            ]
            if reply.joinsConversation {
                for pace in RealGramGroupReply.Pace.allCases {
                    whenRows.append(RealGramListRow("pace.\(pace.rawValue)", .check(realGramPaceTitle(context, pace), reply.pace == pace)))
                }
            }
            whenRows.append(RealGramListRow("whenFooter", .footer(whenFooter)))
            result.append(whenRows)
        }

        let own = manners.mood(accountPeerId: accountPeerId, peerId: chatId)
        let group = manners.group(accountPeerId: accountPeerId, peerId: chatId)
        let inherited = group.map { $0.mood } ?? .usual
        var moodRows = [RealGramListRow("moodHeader", .header(realGramText(context, "НАСТРОЕНИЕ", "MOOD")))]
        if let group, group.mood != .usual {
            moodRows.append(RealGramListRow("mood.group", .check(realGramText(context, "Как у группы «\(group.name)»: \(realGramMoodTitle(context, group.mood))", "As the Group «\(group.name)»: \(realGramMoodTitle(context, group.mood))"), own == nil)))
        }
        for mood in RealGramMood.allCases {
            let isChosen = own.map { $0.mood == mood } ?? (mood == .usual && inherited == .usual)
            var title = realGramMoodTitle(context, mood)
            if mood == .custom, let text = own?.customText, !text.isEmpty {
                title += ": " + realGramOneLine(text)
            }
            moodRows.append(RealGramListRow("mood.\(mood.rawValue)", .check(title, isChosen)))
        }
        moodRows.append(RealGramListRow("moodFooter", .footer(realGramMoodHint(context, own?.mood ?? inherited))))
        result.append(moodRows)
        if isGroupChat {
            return result
        }

        var groupRows = [RealGramListRow("groupHeader", .header(realGramText(context, "ГРУППА", "GROUP")))]
        groupRows.append(RealGramListRow("group.none", .check(realGramText(context, "Без группы", "No Group"), group == nil)))
        for item in manners.groups(accountPeerId: accountPeerId) {
            groupRows.append(RealGramListRow("group.\(item.id)", .check(item.name, item.id == group?.id)))
        }
        groupRows.append(RealGramListRow("groups", .action(realGramText(context, "Настроить группы", "Set Up Groups"), isDestructive: false)))
        let groupHint = group.flatMap { $0.manner.isEmpty ? nil : $0.manner } ?? realGramText(context, "Группа задаёт, как ИИ пишет сразу всем её людям: например, с друзьями свободно, а по работе на «вы».", "A group sets how the AI writes to all of its people: freely to friends, politely at work.")
        groupRows.append(RealGramListRow("groupFooter", .footer(groupHint)))
        result.append(groupRows)
        return result
    }
    let controller = realGramListController(context: context, title: ("Автоответ", "Auto-Reply"), hero: ("arrowshape.turn.up.left.fill", RealGramIcons.aiColors, (isGroupChat ? "Когда и как ИИ пишет в этой группе." : "Как ИИ общается с этим человеком.", isGroupChat ? "When and how the AI writes in this group." : "How the AI talks to this person.")), arguments: arguments, sections: sections)
    weakController = controller
    return controller
}

/// RealGram ▸ Auto-Replies ▸ Groups of People.
public func realGramGroupsController(context: AccountContext) -> ViewController {
    let accountPeerId = context.account.peerId.toInt64()
    let manners = RealGramManners.shared
    weak var weakController: ItemListController?

    let add: (String, String) -> Void = { name, manner in
        let group = RealGramManners.Group(id: Int64(Date().timeIntervalSince1970 * 1000.0), name: name, manner: manner)
        manners.save(accountPeerId: accountPeerId, group: group)
        weakController?.push(realGramGroupController(context: context, groupId: group.id))
    }
    let arguments = RealGramListArguments(context: context, tap: { id in
        if id == "add" {
            let taken = Set(manners.groups(accountPeerId: accountPeerId).map { $0.name })
            var actions: [(title: String, isDestructive: Bool, action: () -> Void)] = []
            for template in realGramGroupTemplates(context) where !taken.contains(template.name) {
                actions.append((template.name, false, {
                    add(template.name, template.manner)
                }))
            }
            actions.append((realGramText(context, "Своя группа", "My Own Group"), false, {
                add(realGramText(context, "Новая группа", "New Group"), "")
            }))
            weakController?.present(realGramActionSheet(presentationData: context.sharedContext.currentPresentationData.with { $0 }, title: nil, actions: actions), in: .window(.root))
        } else if id.hasPrefix("group."), let groupId = Int64(id.dropFirst(6)) {
            weakController?.push(realGramGroupController(context: context, groupId: groupId))
        }
    })
    let sections = realGramChanges(RealGramManners.didChangeNotification)
    |> map { _ -> [[RealGramListRow]] in
        var rows = [RealGramListRow("header", .header(realGramText(context, "ГРУППЫ ЛЮДЕЙ", "GROUPS OF PEOPLE")))]
        for group in manners.groups(accountPeerId: accountPeerId) {
            rows.append(RealGramListRow("group.\(group.id)", .disclosure(group.name, label: "\(group.peerIds.count)", icon: RealGramIcons.guestSettingsIcon)))
        }
        rows.append(RealGramListRow("add", .action(realGramText(context, "Добавить группу", "Add a Group"), isDestructive: false)))
        rows.append(RealGramListRow("footer", .footer(realGramText(context, "С каждой группой ИИ общается по-своему. Человек может быть только в одной. Если у чата выбрано своё настроение, оно важнее настроения группы.", "The AI writes to each group in its own way. A person can be in one only. A chat's own mood goes before its group's."))))
        return [rows]
    }
    let controller = realGramListController(context: context, title: ("Группы людей", "Groups of People"), hero: ("person.3.fill", RealGramIcons.aiColors, ("У каждой группы своя манера общения.", "Each group is written to in its own manner.")), arguments: arguments, sections: sections)
    weakController = controller
    return controller
}

private func realGramGroupController(context: AccountContext, groupId: Int64) -> ViewController {
    let accountPeerId = context.account.peerId.toInt64()
    let manners = RealGramManners.shared
    let settings = RealGramAISettings.shared
    weak var weakController: ItemListController?
    let peersById = Atomic<[Int64: EnginePeer]>(value: [:])
    let find: () -> RealGramManners.Group? = {
        return manners.groups(accountPeerId: accountPeerId).first(where: { $0.id == groupId })
    }
    let change: ((inout RealGramManners.Group) -> Void) -> Void = { f in
        if var group = find() {
            f(&group)
            manners.save(accountPeerId: accountPeerId, group: group)
        }
    }
    let present: (String?, [(title: String, isDestructive: Bool, action: () -> Void)]) -> Void = { title, actions in
        weakController?.present(realGramActionSheet(presentationData: context.sharedContext.currentPresentationData.with { $0 }, title: title, actions: actions), in: .window(.root))
    }

    let arguments = RealGramListArguments(context: context, tap: { id in
        guard let group = find() else {
            return
        }
        if id == "name" {
            weakController?.push(realGramTextEditorController(context: context, title: ("Название", "Name"), text: group.name, placeholder: ("Одноклассники", "Classmates"), footer: ("ИИ видит название: оно подсказывает, кто эти люди вам.", "The AI sees the name: it tells who these people are to you."), limit: 40, save: { text in
                if !text.isEmpty {
                    change { $0.name = text }
                }
            }))
        } else if id == "manner" {
            weakController?.push(realGramTextEditorController(context: context, title: ("Как общаться", "How to Write"), text: group.manner, placeholder: ("На «вы», коротко, без смайлов", "Politely, briefly, no smiles"), footer: ("Напишите обычными словами, как ИИ должен писать этим людям.", "Say in plain words how the AI should write to these people."), limit: 700, save: { text in
                change { $0.manner = text }
            }))
        } else if id == "add" {
            let picker = context.sharedContext.makePeerSelectionController(PeerSelectionControllerParams(context: context, filter: [.onlyWriteable, .onlyPrivateChats, .excludeSecretChats, .excludeSavedMessages, .excludeBots, .excludeDisabled], hasContactSelector: false, hasGlobalSearch: false, title: realGramText(context, "Кого добавить", "Whom to Add")))
            picker.peerSelected = { [weak picker] peer, _ in
                if case let .user(user) = peer, user.botInfo == nil, peer.id != context.account.peerId {
                    manners.setGroup(accountPeerId: accountPeerId, peerId: peer.id.toInt64(), groupId: groupId)
                }
                picker?.dismiss()
            }
            weakController?.push(picker)
        } else if id == "onAll" {
            present(realGramText(context, "ИИ начнёт сам отвечать всем в группе «\(group.name)», человек: \(group.peerIds.count).", "The AI will start answering everyone in «\(group.name)»: \(group.peerIds.count)."), [
                (realGramText(context, "Включить автоответ всем", "Turn Auto-Reply On for All"), false, {
                    for peerId in group.peerIds {
                        settings.setAutoReply(accountPeerId: accountPeerId, peerId: peerId, enabled: true)
                    }
                })
            ])
        } else if id == "offAll" {
            for peerId in group.peerIds {
                settings.setAutoReply(accountPeerId: accountPeerId, peerId: peerId, enabled: false)
            }
        } else if id == "delete" {
            present(realGramText(context, "Группа удалится, чаты и автоответы останутся.", "The group goes; its chats and auto-replies stay."), [
                (realGramText(context, "Удалить группу", "Delete the Group"), true, {
                    manners.remove(accountPeerId: accountPeerId, groupId: groupId)
                    weakController?.dismiss()
                })
            ])
        } else if id.hasPrefix("mood."), let mood = RealGramMood(rawValue: String(id.dropFirst(5))) {
            change { $0.mood = mood }
        } else if id.hasPrefix("chat."), let peerId = Int64(id.dropFirst(5)) {
            present(nil, [
                (realGramText(context, "Автоответ и настроение", "Auto-Reply and Mood"), false, {
                    weakController?.push(realGramAutoReplyChatController(context: context, peerId: EnginePeer.Id(peerId)))
                }),
                (realGramText(context, "Убрать из группы", "Remove from the Group"), true, {
                    manners.setGroup(accountPeerId: accountPeerId, peerId: peerId, groupId: nil)
                })
            ])
        }
    })

    let data = combineLatest(queue: .mainQueue(), realGramChanges(RealGramManners.didChangeNotification), realGramAISettingsSignal())
    |> mapToSignal { _, _ -> Signal<[Int64: EnginePeer], NoError> in
        return realGramPeerMap(context: context, peerIds: find()?.peerIds ?? [])
    }
    let sections = data
    |> deliverOnMainQueue
    |> map { peers -> [[RealGramListRow]] in
        guard let group = find() else {
            return []
        }
        let _ = peersById.swap(peers)
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        var result: [[RealGramListRow]] = [[
            RealGramListRow("name", .disclosure(realGramText(context, "Название", "Name"), label: group.name, icon: nil)),
            RealGramListRow("mannerHeader", .header(realGramText(context, "КАК ОБЩАТЬСЯ", "HOW TO WRITE"))),
            RealGramListRow("manner", .text(group.manner.isEmpty ? realGramText(context, "Нажмите и опишите", "Tap to describe") : group.manner))
        ]]

        var moodRows = [RealGramListRow("moodHeader", .header(realGramText(context, "НАСТРОЕНИЕ", "MOOD")))]
        for mood in RealGramMood.allCases where mood != .custom {
            moodRows.append(RealGramListRow("mood.\(mood.rawValue)", .check(realGramMoodTitle(context, mood), group.mood == mood)))
        }
        moodRows.append(RealGramListRow("moodFooter", .footer(realGramMoodHint(context, group.mood))))
        result.append(moodRows)

        var peopleRows = [RealGramListRow("peopleHeader", .header(realGramText(context, "КТО В ГРУППЕ", "WHO IS IN IT")))]
        for peer in peers.values.sorted(by: { $0.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) < $1.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) }) {
            let peerId = peer.id.toInt64()
            var details = [settings.isAutoReplyEnabled(accountPeerId: accountPeerId, peerId: peerId) ? realGramText(context, "Автоответ включён", "Auto-reply is on") : realGramText(context, "Автоответ выключен", "Auto-reply is off")]
            if let own = manners.mood(accountPeerId: accountPeerId, peerId: peerId) {
                details.append(realGramMoodTitle(context, own.mood))
            }
            peopleRows.append(RealGramListRow("chat.\(peerId)", .peer(peer, detail: details.joined(separator: " · "), label: "")))
        }
        peopleRows.append(RealGramListRow("add", .action(realGramText(context, "Добавить человека", "Add a Person"), isDestructive: false)))
        result.append(peopleRows)

        var actionRows: [RealGramListRow] = []
        if !group.peerIds.isEmpty {
            actionRows.append(RealGramListRow("onAll", .action(realGramText(context, "Включить автоответ всем", "Turn Auto-Reply On for All"), isDestructive: false)))
            actionRows.append(RealGramListRow("offAll", .action(realGramText(context, "Выключить автоответ всем", "Turn Auto-Reply Off for All"), isDestructive: false)))
        }
        actionRows.append(RealGramListRow("delete", .action(realGramText(context, "Удалить группу", "Delete the Group"), isDestructive: true)))
        result.append(actionRows)
        return result
    }
    let controller = realGramListController(context: context, title: ("Группа", "Group"), hero: ("person.3.fill", RealGramIcons.aiColors, ("Кто в группе и как ИИ пишет этим людям.", "Who is in it and how the AI writes to them.")), arguments: arguments, sections: sections)
    weakController = controller
    return controller
}
