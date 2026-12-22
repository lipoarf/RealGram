import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import PresentationDataUtils
import LocalizedPeerData
import ItemListUI
import AccountContext
import RealGramCore
import RealGramIcons

private func realGramNoteRow(context: AccountContext, index: Int, note: RealGramAIMemory.Note) -> RealGramListRow {
    var text = note.text
    var marks: [String] = []
    if note.isPinned == true {
        marks.append(realGramText(context, "закреплено", "pinned"))
    }
    if note.isAutomatic == true {
        marks.append(realGramText(context, "ИИ записал сам", "noted by the AI"))
    }
    marks.append(realGramShortDate(note.timestamp))
    text += "\n" + marks.joined(separator: " · ")
    return RealGramListRow("note.\(index)", .text(text))
}

/// What can be done with a note: change it, pin it, delete it.
private func realGramPresentNoteActions(context: AccountContext, controller: ViewController?, peerId: Int64?, note: RealGramAIMemory.Note) {
    let accountPeerId = context.account.peerId.toInt64()
    let isPinned = note.isPinned == true
    let sheet = realGramActionSheet(presentationData: context.sharedContext.currentPresentationData.with { $0 }, title: note.text, actions: [
        (realGramText(context, "Изменить", "Edit"), false, { [weak controller] in
            controller?.push(realGramNoteEditorController(context: context, peerId: peerId, note: note))
        }),
        (isPinned ? realGramText(context, "Открепить", "Unpin") : realGramText(context, "Закрепить", "Pin"), false, {
            var updated = note
            updated.isPinned = isPinned ? nil : true
            RealGramAIMemory.shared.replace(accountPeerId: accountPeerId, peerId: peerId, note: note, with: updated)
        }),
        (realGramText(context, "Удалить", "Delete"), true, {
            RealGramAIMemory.shared.replace(accountPeerId: accountPeerId, peerId: peerId, note: note, with: nil)
        })
    ])
    controller?.present(sheet, in: .window(.root))
}

/// A note to change, or a new one when `note` is nil.
private func realGramNoteEditorController(context: AccountContext, peerId: Int64?, note: RealGramAIMemory.Note?) -> ViewController {
    let accountPeerId = context.account.peerId.toInt64()
    return realGramTextEditorController(context: context, title: ("Заметка", "Note"), text: note?.text ?? "", placeholder: ("Один факт: кто, что, когда", "One fact: who, what, when"), footer: peerId == nil ? ("ИИ учитывает это во всех чатах, в том числе в автоответах. Не пишите сюда то, чего другим знать не стоит.", "The AI uses this in every chat, auto-replies included. Leave out what others should not know.") : ("ИИ учитывает это только в этом чате.", "The AI uses this in this chat only."), limit: 500, save: { text in
        guard let note else {
            RealGramAIMemory.shared.add(accountPeerId: accountPeerId, peerId: peerId, text: text)
            return
        }
        if text == note.text {
            return
        }
        // Corrected by the user: theirs from now on.
        var updated = note
        updated.text = text
        updated.isAutomatic = nil
        updated.timestamp = Int32(Date().timeIntervalSince1970)
        RealGramAIMemory.shared.replace(accountPeerId: accountPeerId, peerId: peerId, note: note, with: updated)
    })
}

/// Pinned first, then the newest.
private func realGramSortedNotes(_ notes: [RealGramAIMemory.Note]) -> [RealGramAIMemory.Note] {
    let newest = Array(notes.reversed())
    return newest.filter { $0.isPinned == true } + newest.filter { $0.isPinned != true }
}

/// AI Settings ▸ What the AI Remembers: the notes about the user and every chat the AI knows something about.
public func realGramAIMemoryController(context: AccountContext) -> ViewController {
    let accountPeerId = context.account.peerId.toInt64()
    let shownNotes = Atomic<[RealGramAIMemory.Note]>(value: [])
    let query = ValuePromise<String>("", ignoreRepeated: true)
    weak var weakController: ItemListController?

    let arguments = RealGramListArguments(context: context, tap: { id in
        if id == "add" {
            weakController?.push(realGramNoteEditorController(context: context, peerId: nil, note: nil))
        } else if id == "clear" {
            let sheet = realGramActionSheet(presentationData: context.sharedContext.currentPresentationData.with { $0 }, title: realGramText(context, "ИИ забудет все заметки и описания чатов этого аккаунта. Вернуть их нельзя.", "The AI will forget all of this account's notes and chat descriptions. This cannot be undone."), actions: [
                (realGramText(context, "Очистить всю память", "Clear All Memory"), true, {
                    RealGramAIMemory.shared.clearAll(accountPeerId: accountPeerId)
                })
            ])
            weakController?.present(sheet, in: .window(.root))
        } else if id.hasPrefix("note."), let index = Int(id.dropFirst(5)) {
            let notes = shownNotes.with { $0 }
            if index < notes.count {
                realGramPresentNoteActions(context: context, controller: weakController, peerId: nil, note: notes[index])
            }
        } else if id.hasPrefix("chat."), let peerId = Int64(id.dropFirst(5)) {
            weakController?.push(realGramAIChatMemoryController(context: context, peerId: EnginePeer.Id(peerId)))
        }
    }, edit: { _, text in
        query.set(text)
    })

    let peers = realGramChanges(RealGramAIMemory.didChangeNotification)
    |> mapToSignal { _ -> Signal<[Int64: EnginePeer], NoError> in
        return realGramPeerMap(context: context, peerIds: RealGramAIMemory.shared.peerIds(accountPeerId: accountPeerId))
    }
    let sections = combineLatest(queue: .mainQueue(), peers, query.get())
    |> map { peers, query -> [[RealGramListRow]] in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let words = query.lowercased().split(separator: " ").map { String($0) }
        func matches(_ text: String) -> Bool {
            let text = text.lowercased()
            return words.allSatisfy { text.contains($0) }
        }
        let notes = realGramSortedNotes(RealGramAIMemory.shared.notes(accountPeerId: accountPeerId, peerId: nil)).filter { matches($0.text) }
        let _ = shownNotes.swap(notes)

        var result: [[RealGramListRow]] = [[RealGramListRow("search", .search(query, placeholder: realGramText(context, "Поиск по памяти", "Search the memory")))]]
        var general = [RealGramListRow("generalHeader", .header(realGramText(context, "О ВАС", "ABOUT YOU")))]
        for (index, note) in notes.enumerated() {
            general.append(realGramNoteRow(context: context, index: index, note: note))
        }
        general.append(RealGramListRow("add", .action(realGramText(context, "Добавить заметку", "Add a Note"), isDestructive: false)))
        general.append(RealGramListRow("generalFooter", .footer(realGramText(context, "Эти заметки ИИ видит во всех чатах, в том числе в автоответах.", "The AI sees these notes in every chat, auto-replies included."))))
        result.append(general)

        var chats: [(updated: Int32, row: RealGramListRow)] = []
        for (peerId, peer) in peers {
            let about = RealGramAIMemory.shared.about(accountPeerId: accountPeerId, peerId: peerId)
            let chatNotes = RealGramAIMemory.shared.notes(accountPeerId: accountPeerId, peerId: peerId)
            if about == nil && chatNotes.isEmpty {
                continue
            }
            let title = peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
            if !words.isEmpty && !matches(([title, about?.text ?? ""] + chatNotes.map { $0.text }).joined(separator: "\n")) {
                continue
            }
            let detail = realGramOneLine(about?.text ?? chatNotes.last?.text ?? "")
            let updated = max(about?.timestamp ?? 0, chatNotes.last?.timestamp ?? 0)
            chats.append((updated, RealGramListRow("chat.\(peerId)", .peer(peer, detail: detail, label: chatNotes.isEmpty ? "" : "\(chatNotes.count)"))))
        }
        if !chats.isEmpty {
            var rows = [RealGramListRow("chatsHeader", .header(realGramText(context, "О ЧАТАХ", "ABOUT CHATS")))]
            for chat in chats.sorted(by: { $0.updated > $1.updated }) {
                rows.append(chat.row)
            }
            rows.append(RealGramListRow("chatsFooter", .footer(realGramText(context, "Число справа: сколько фактов ИИ запомнил о чате. В чужие чаты автоответ их не выносит.", "The number is how many facts the AI remembers about the chat. Auto-replies in other chats do not see them."))))
            result.append(rows)
        } else if words.isEmpty {
            result.append([RealGramListRow("chatsFooter", .footer(realGramText(context, "О чатах ИИ пока ничего не запомнил. Он начинает вести описание, когда вы спрашиваете его о чате или включаете автоответ.", "The AI remembers nothing about chats yet. It starts when you ask it about a chat or turn auto-reply on.")))])
        }
        if RealGramAIMemory.shared.count(accountPeerId: accountPeerId) > 0 {
            result.append([RealGramListRow("clear", .action(realGramText(context, "Очистить всю память", "Clear All Memory"), isDestructive: true))])
        }
        return result
    }
    let controller = realGramListController(context: context, title: ("Память ИИ", "AI Memory"), hero: ("bookmark.fill", RealGramIcons.pink, ("Что ИИ запомнил о вас и ваших чатах. Всё можно изменить или стереть.", "What the AI remembers of you and your chats. All of it can be changed or erased.")), arguments: arguments, sections: sections)
    weakController = controller
    return controller
}

/// What the AI knows about one chat: its description and the facts, all of it to be read and corrected.
public func realGramAIChatMemoryController(context: AccountContext, peerId: EnginePeer.Id) -> ViewController {
    let accountPeerId = context.account.peerId.toInt64()
    let chatId = peerId.toInt64()
    let shownNotes = Atomic<[RealGramAIMemory.Note]>(value: [])
    weak var weakController: ItemListController?

    let arguments = RealGramListArguments(context: context, tap: { id in
        if id == "about" {
            weakController?.push(realGramTextEditorController(context: context, title: ("Описание чата", "Chat Description"), text: RealGramAIMemory.shared.about(accountPeerId: accountPeerId, peerId: chatId)?.text ?? "", placeholder: ("Кто собеседник, кто вы для него, о чём говорите", "Who they are, who you are to them, what you talk about"), footer: ("ИИ продолжит обновлять описание по переписке, но то, что написали вы, сохранит.", "The AI goes on updating it from the chat but keeps what you wrote."), limit: 2000, save: { text in
                if text != RealGramAIMemory.shared.about(accountPeerId: accountPeerId, peerId: chatId)?.text ?? "" {
                    RealGramAIMemory.shared.setAbout(accountPeerId: accountPeerId, peerId: chatId, text: text, lastMessageId: nil, isEditedByUser: true)
                }
            }))
        } else if id == "add" {
            weakController?.push(realGramNoteEditorController(context: context, peerId: chatId, note: nil))
        } else if id == "clear" {
            let sheet = realGramActionSheet(presentationData: context.sharedContext.currentPresentationData.with { $0 }, title: realGramText(context, "ИИ забудет описание и факты об этом чате. Вернуть их нельзя.", "The AI will forget this chat's description and facts. This cannot be undone."), actions: [
                (realGramText(context, "Забыть этот чат", "Forget This Chat"), true, {
                    RealGramAIMemory.shared.clearChat(accountPeerId: accountPeerId, peerId: chatId)
                })
            ])
            weakController?.present(sheet, in: .window(.root))
        } else if id.hasPrefix("note."), let index = Int(id.dropFirst(5)) {
            let notes = shownNotes.with { $0 }
            if index < notes.count {
                realGramPresentNoteActions(context: context, controller: weakController, peerId: chatId, note: notes[index])
            }
        }
    })

    let sections = combineLatest(queue: .mainQueue(), realGramChanges(RealGramAIMemory.didChangeNotification), realGramPeerMap(context: context, peerIds: [chatId]))
    |> map { _, peers -> [[RealGramListRow]] in
        let about = RealGramAIMemory.shared.about(accountPeerId: accountPeerId, peerId: chatId)
        let notes = realGramSortedNotes(RealGramAIMemory.shared.notes(accountPeerId: accountPeerId, peerId: chatId))
        let _ = shownNotes.swap(notes)

        var aboutRows: [RealGramListRow] = []
        if let peer = peers[chatId] {
            aboutRows.append(RealGramListRow("aboutHeader", .header(peer.displayTitle(strings: context.sharedContext.currentPresentationData.with { $0 }.strings, displayOrder: .firstLast).uppercased())))
        }
        if let about {
            aboutRows.append(RealGramListRow("about", .text(about.text)))
            aboutRows.append(RealGramListRow("aboutFooter", .footer(realGramText(context, "Обновлено \(realGramShortDate(about.timestamp)). Нажмите, чтобы исправить.", "Updated \(realGramShortDate(about.timestamp)). Tap to correct."))))
        } else {
            aboutRows.append(RealGramListRow("about", .action(realGramText(context, "Написать описание", "Write a Description"), isDestructive: false)))
        }
        var noteRows = [RealGramListRow("notesHeader", .header(realGramText(context, "ФАКТЫ", "FACTS")))]
        for (index, note) in notes.enumerated() {
            noteRows.append(realGramNoteRow(context: context, index: index, note: note))
        }
        noteRows.append(RealGramListRow("add", .action(realGramText(context, "Добавить факт", "Add a Fact"), isDestructive: false)))
        noteRows.append(RealGramListRow("notesFooter", .footer(realGramText(context, "Нажмите на факт, чтобы изменить, закрепить или удалить. Закреплённые ИИ учитывает всегда.", "Tap a fact to edit, pin or delete it. Pinned ones the AI always uses."))))
        var result = [aboutRows, noteRows]
        if about != nil || !notes.isEmpty {
            result.append([RealGramListRow("clear", .action(realGramText(context, "Забыть этот чат", "Forget This Chat"), isDestructive: true))])
        }
        return result
    }
    let controller = realGramListController(context: context, title: ("Память о чате", "Chat Memory"), hero: ("bookmark.fill", RealGramIcons.pink, ("Что ИИ знает об этом чате и человеке.", "What the AI knows of this chat and the person.")), arguments: arguments, sections: sections)
    weakController = controller
    return controller
}
