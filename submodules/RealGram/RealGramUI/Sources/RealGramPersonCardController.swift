import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramStringFormatting
import LocalizedPeerData
import PhoneNumberFormat
import ItemListUI
import AccountContext
import RealGramCore
import RealGramIcons

/// "5 000 сообщений".
private func realGramMessagesText(context: AccountContext, _ count: Int) -> String {
    let formatter = NumberFormatter()
    formatter.numberStyle = .decimal
    formatter.groupingSeparator = "\u{00a0}"
    let number = formatter.string(from: NSNumber(value: count)) ?? "\(count)"
    let last = count % 10
    let lastTwo = count % 100
    let word: String
    if last == 1 && lastTwo != 11 {
        word = "сообщение"
    } else if (2 ... 4).contains(last) && !(12 ... 14).contains(lastTwo) {
        word = "сообщения"
    } else {
        word = "сообщений"
    }
    return realGramText(context, "\(number) \(word)", count == 1 ? "1 message" : "\(number) messages")
}

private func realGramCardDepthText(context: AccountContext, _ depth: Int) -> String {
    return depth == RealGramPersonCardDepth.all ? realGramText(context, "весь чат", "whole chat") : realGramMessagesText(context: context, depth)
}

/// "15 мая, через 12 дн." and the age they turn, when the year is known.
private func realGramBirthdayText(context: AccountContext, birthday: TelegramBirthday) -> String {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let calendar = Calendar(identifier: .gregorian)
    let today = calendar.startOfDay(for: Date())
    let components = DateComponents(month: Int(birthday.month), day: Int(birthday.day))
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: RealGramStrings.isRussian(presentationData) ? "ru_RU" : "en_US")
    formatter.dateFormat = RealGramStrings.isRussian(presentationData) ? "d MMMM" : "MMMM d"
    // Midnight today counts, so the search starts a second before it.
    guard let next = calendar.nextDate(after: today.addingTimeInterval(-1.0), matching: components, matchingPolicy: .nextTime) else {
        return "\(birthday.day).\(birthday.month)"
    }
    let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: next)).day ?? 0
    var text = formatter.string(from: next)
    switch days {
    case 0:
        text += realGramText(context, ", сегодня!", ", today!")
    case 1:
        text += realGramText(context, ", завтра", ", tomorrow")
    default:
        text += realGramText(context, ", через \(days) дн.", ", in \(days) days")
    }
    if let year = birthday.year {
        let age = calendar.component(.year, from: next) - Int(year)
        text += realGramText(context, " · исполнится \(age)", " · turning \(age)")
    }
    return text
}

/// Who a person is to the user, on one page: their birthday, what was agreed, what they like, when they last talked.
/// From the AI's memory and as many of the chat's messages as the user chose (`RealGramPersonCardMaker`).
public func realGramPersonCardController(context: AccountContext, peerId: EnginePeer.Id) -> ViewController {
    let maker = RealGramPersonCardMaker.shared(context: context, peerId: peerId)
    weak var weakController: ItemListController?

    let messages = Promise<[EngineMessage]>()
    let noMessages: Signal<[EngineMessage], NoError> = .single([])
    messages.set(noMessages
    |> then(context.engine.messages.realGramRecentMessages(peerId: peerId, limit: 200, wait: 5.0)))

    let chooseDepth: () -> Void = {
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        var actions: [(title: String, isDestructive: Bool, action: () -> Void)] = []
        for depth in RealGramPersonCardDepth.choices + [RealGramPersonCardDepth.all] {
            let title = realGramCardDepthText(context: context, depth)
            actions.append((title: title.prefix(1).uppercased() + title.dropFirst(), isDestructive: false, action: {
                RealGramPersonCardDepth.current = depth
            }))
        }
        let sheet = realGramActionSheet(presentationData: presentationData, title: realGramText(context, "Сколько последних сообщений прочитать для карточки", "How many of the latest messages to read for a card"), actions: actions)
        weakController?.present(sheet, in: .window(.root))
    }

    /// What a tap on a row of the "copy." kind copies.
    let copied = Atomic<[String: String]>(value: [:])
    let openChat: (String?) -> Void = { text in
        let _ = (context.engine.data.get(TelegramEngine.EngineData.Item.Peer.Peer(id: peerId))
        |> deliverOnMainQueue).startStandalone(next: { peer in
            if let peer {
                realGramOpenChat(context: context, from: weakController, peer: peer, text: text)
            }
        })
    }
    let arguments = RealGramListArguments(context: context, tap: { id in
        if id == "refresh" {
            if case .reading = maker.state.stage {
                maker.stopReading()
            } else {
                maker.make(anew: false)
            }
        } else if id == "anew" {
            maker.make(anew: true)
        } else if id == "depth" {
            chooseDepth()
        } else if id == "memory" {
            weakController?.push(realGramAIChatMemoryController(context: context, peerId: peerId))
        } else if id == "chat" {
            openChat(nil)
        } else if id == "call" {
            context.requestCall(peerId: peerId, isVideo: false, completion: {})
        } else if id.hasPrefix("copy."), let text = copied.with({ $0[id] }) {
            UIPasteboard.general.string = text
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else if id.hasPrefix("ideas."), let index = Int(id.dropFirst(6)), let ideas = maker.state.card?.ideas, index < ideas.count {
            openChat(ideas[index])
        }
    })

    let peerData = context.engine.data.subscribe(
        TelegramEngine.EngineData.Item.Peer.Peer(id: peerId),
        TelegramEngine.EngineData.Item.Peer.Birthday(id: peerId),
        TelegramEngine.EngineData.Item.Peer.Presence(id: peerId)
    )
    let sections = combineLatest(queue: .mainQueue(), maker.stateSignal, peerData, messages.get(), realGramChanges(RealGramAIMemory.didChangeNotification), realGramChanges(RealGramPersonCardDepth.didChangeNotification))
    |> map { state, peerData, messages, _, _ -> [[RealGramListRow]] in
        let (peer, birthday, presence) = peerData
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        var facts: [RealGramListRow] = []
        var texts: [String: String] = [:]
        if let about = state.card?.about, !about.isEmpty {
            facts.append(RealGramListRow("about", .info(realGramText(context, "кто это", "who they are"), about)))
        }
        if let peer, case let .user(user) = peer {
            if let phone = user.phone, !phone.isEmpty {
                let number = formatPhoneNumber(context: context, number: phone)
                texts["copy.phone"] = number
                facts.append(RealGramListRow("copy.phone", .info(realGramText(context, "телефон", "mobile"), number)))
            }
            if let username = peer.addressName, !username.isEmpty {
                texts["copy.username"] = "@" + username
                facts.append(RealGramListRow("copy.username", .info(realGramText(context, "имя пользователя", "username"), "@" + username)))
            }
        }
        let _ = copied.swap(texts)
        if let birthday {
            facts.append(RealGramListRow("birthday", .info(realGramText(context, "день рождения", "birthday"), realGramBirthdayText(context: context, birthday: birthday))))
        }
        let cloud = messages.filter { $0.id.namespace == Namespaces.Message.Cloud }.sorted(by: { $0.index < $1.index })
        if let last = cloud.last {
            let isMine = !last.flags.contains(.Incoming)
            let whose = isMine ? realGramText(context, "ваше", "yours") : realGramText(context, "от собеседника", "theirs")
            facts.append(RealGramListRow("last", .info(realGramText(context, "последнее сообщение", "last message"), realGramShortDate(last.timestamp) + ", " + whose)))
        }
        var mine = 0
        var theirs = 0
        var previous: Int32?
        for message in cloud {
            if let previous, message.timestamp - previous >= 6 * 60 * 60 {
                if message.flags.contains(.Incoming) {
                    theirs += 1
                } else {
                    mine += 1
                }
            }
            previous = message.timestamp
        }
        if mine + theirs >= 3 {
            facts.append(RealGramListRow("first", .info(realGramText(context, "кто пишет первым (последние сообщения: \(cloud.count))", "who writes first (latest messages: \(cloud.count))"), realGramText(context, "вы: \(mine), собеседник: \(theirs)", "you: \(mine), they: \(theirs)"))))
        }

        var result: [[RealGramListRow]] = []
        if let peer {
            var status = ""
            if let presence {
                status = stringAndActivityForUserPresence(strings: presentationData.strings, dateTimeFormat: presentationData.dateTimeFormat, presence: presence, relativeTo: Int32(Date().timeIntervalSince1970)).0
            }
            var buttons = [RealGramHero.Button(id: "chat", title: realGramText(context, "чат", "message"), symbol: "message.fill")]
            if case let .user(user) = peer, user.botInfo == nil, user.id != context.account.peerId {
                buttons.append(RealGramHero.Button(id: "call", title: realGramText(context, "звонок", "call"), symbol: "phone.fill"))
            }
            buttons.append(RealGramHero.Button(id: "memory", title: realGramText(context, "память", "memory"), symbol: "bookmark.fill"))
            buttons.append(RealGramHero.Button(id: "refresh", title: state.stage != .idle ? realGramText(context, "читаю…", "reading…") : realGramText(context, "обновить", "refresh"), symbol: "sparkles"))
            result.append([RealGramListRow("hero", .hero(RealGramHero(picture: .peer(peer), title: peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder), text: status, buttons: buttons)))])
        }
        if !facts.isEmpty {
            result.append(facts)
        }

        func add(_ id: String, _ title: String, _ items: [String], footer: String? = nil) {
            if items.isEmpty {
                return
            }
            var rows = [RealGramListRow("\(id).header", .header(title))]
            for (index, item) in items.enumerated() {
                rows.append(RealGramListRow("\(id).\(index)", .text(item)))
            }
            if let footer {
                rows.append(RealGramListRow("\(id).footer", .footer(footer)))
            }
            result.append(rows)
        }
        if let card = state.card {
            add("agreements", realGramText(context, "ДОГОВОРИЛИСЬ", "AGREED"), card.agreements)
            add("dates", realGramText(context, "ВАЖНЫЕ ДАТЫ", "DATES"), card.dates)
            add("likes", realGramText(context, "ЛЮБИТ И НЕ ЛЮБИТ", "LIKES AND DISLIKES"), card.likes)
            add("topics", realGramText(context, "О ЧЁМ ГОВОРИЛИ", "LATELY"), card.topics)
            add("ideas", realGramText(context, "О ЧЁМ НАПИСАТЬ", "WHAT TO WRITE"), card.ideas, footer: realGramText(context, "Нажмите, и текст окажется в поле ввода чата. Отправите сами.", "Tap to put the text into the chat's input. You send it yourself."))
        }

        let depth = RealGramPersonCardDepth.current
        let title: String
        switch state.stage {
        case let .reading(read, total):
            // The first tap may come before anything is read; then there is nothing to stop yet.
            if read == 0 {
                title = realGramText(context, "Читаю переписку…", "Reading the chat…")
            } else if let total, total > read {
                title = realGramText(context, "Прочитано \(read) из \(total). Хватит", "Read \(read) of \(total). Enough")
            } else {
                title = realGramText(context, "Прочитано \(read). Хватит", "Read \(read). Enough")
            }
        case .thinking:
            title = realGramText(context, "ИИ составляет карточку…", "The AI is making the card…")
        case .idle:
            title = state.card == nil ? realGramText(context, "Составить карточку", "Make the Card") : realGramText(context, "Обновить", "Refresh")
        }
        var footer = realGramText(context, "Переписку читает и отбирает сам телефон. ИИ получает только важное и последние сообщения, поэтому токенов уходит примерно одинаково и на 200 сообщений, и на весь чат. При обновлении читается только новое. ИИ может ошибиться.", "The phone itself reads the chat and picks from it. The AI gets only what matters and the latest messages, so 200 messages and a whole chat cost about the same tokens. A refresh reads only what is new. The AI can be wrong.")
        if let card = state.card {
            var made = realGramText(context, "Обновлено \(realGramShortDate(card.createdAt)).", "Updated \(realGramShortDate(card.createdAt)).")
            if let read = card.readCount, let shown = card.shownCount, let tokens = card.tokens {
                let count = realGramMessagesText(context: context, read)
                made += realGramText(context, " Прочитано всего: \(count). В последний раз ИИ получил \(shown), это около \(max(1, tokens / 1000)) тыс. токенов.", " Read in all: \(count). Last time the AI got \(shown) of them, about \(max(1, tokens / 1000))K tokens.")
            }
            footer = made + "\n\n" + footer
        }
        if let problem = state.problem {
            footer = problem + "\n\n" + footer
        }
        var controls = [
            RealGramListRow("refresh", .action(title, isDestructive: false))
        ]
        if state.card?.readCount != nil && state.stage == .idle {
            controls.append(RealGramListRow("anew", .action(realGramText(context, "Прочитать всё заново", "Read Everything Again"), isDestructive: false)))
        }
        controls.append(RealGramListRow("depth", .disclosure(realGramText(context, "Сколько читать", "How Much to Read"), label: realGramCardDepthText(context: context, depth), icon: nil)))
        controls.append(RealGramListRow("memory", .disclosure(realGramText(context, "Память о чате", "Chat Memory"), label: "", icon: RealGramIcons.memorySettingsIcon)))
        controls.append(RealGramListRow("footer", .footer(footer)))
        result.append(controls)
        return result
    }
    let controller = realGramListController(context: context, title: ("Карточка человека", "Person Card"), arguments: arguments, sections: sections)
    weakController = controller
    if maker.state.card == nil && RealGramAISettings.shared.config.isReady {
        maker.make(anew: false)
    }
    return controller
}
