import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import TelegramStringFormatting
import LocalizedPeerData
import PresentationDataUtils
import ItemListUI
import AccountContext
import RealGramCore
import RealGramIcons

private struct RealGramArchiveItem {
    let id: String
    let isDeleted: Bool
    let peer: EnginePeer
    let timestamp: Int32
    let text: String
    let search: String
    let message: EngineRawMessage
}

private func realGramArchiveItems(context: AccountContext) -> Signal<[RealGramArchiveItem], NoError> {
    let presentationData = context.sharedContext.currentPresentationData.with { $0 }
    let contentSettings = context.currentContentSettings.with { $0 }
    let store = realGramEditHistoryStore(account: context.account)

    func item(_ message: EngineRawMessage, isDeleted: Bool, timestamp: Int32) -> RealGramArchiveItem? {
        let engineMessage = EngineMessage(message)
        guard let rawPeer = message.peers[message.id.peerId] else {
            return nil
        }
        let peer = EnginePeer(rawPeer)
        let title = peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder)
        var text = realGramOneLine(descriptionStringForMessage(contentSettings: contentSettings, message: engineMessage, strings: presentationData.strings, nameDisplayOrder: presentationData.nameDisplayOrder, dateTimeFormat: presentationData.dateTimeFormat, accountPeerId: context.account.peerId).0.string)
        if let author = engineMessage.author, author.id != peer.id {
            text = author.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder) + ": " + text
        }
        return RealGramArchiveItem(id: "\(isDeleted ? "d" : "e").\(message.id.peerId.toInt64()).\(message.id.namespace).\(message.id.id)", isDeleted: isDeleted, peer: peer, timestamp: timestamp, text: text, search: (title + " " + text + " " + message.text).lowercased(), message: message)
    }

    let deleted = context.engine.messages.realGramAllDeletedMessages()
    |> deliverOn(Queue.concurrentDefaultQueue())
    |> map { messages -> [RealGramArchiveItem] in
        return messages.compactMap { item($0, isDeleted: true, timestamp: $0.realGramDeletedAttribute?.deletedAt ?? $0.timestamp) }
    }
    let records = Signal<[RealGramEditHistoryStore.Record], NoError> { subscriber in
        subscriber.putNext(Array((store?.records() ?? []).prefix(500)))
        subscriber.putCompletion()
        return EmptyDisposable
    }
    |> runOn(Queue.concurrentDefaultQueue())
    let edited = records
    |> mapToSignal { records -> Signal<[RealGramArchiveItem], NoError> in
        if records.isEmpty {
            return .single([])
        }
        var editedAt: [EngineMessage.Id: Int32] = [:]
        for record in records {
            editedAt[EngineMessage.Id(peerId: EnginePeer.Id(record.peerKey), namespace: record.namespace, id: record.messageId)] = record.recordedAt
        }
        let dates = editedAt
        return context.engine.data.get(TelegramEngine.EngineData.Item.Messages.Messages(ids: Set(dates.keys)))
        |> deliverOn(Queue.concurrentDefaultQueue())
        |> map { messages -> [RealGramArchiveItem] in
            return messages.compactMap { id, message in
                return item(message._asMessage(), isDeleted: false, timestamp: dates[id] ?? message.timestamp)
            }
        }
    }
    return combineLatest(deleted, edited)
    |> map { deleted, edited -> [RealGramArchiveItem] in
        return (deleted + edited).sorted(by: { $0.timestamp > $1.timestamp })
    }
}

/// RealGram ▸ Deleted and Edited: what people took back or changed in every chat, the latest first, with a search.
public func realGramArchiveController(context: AccountContext) -> ViewController {
    enum Filter: Int {
        case all
        case deleted
        case edited
    }
    let maxRows = 200
    let query = ValuePromise<String>("", ignoreRepeated: true)
    let filter = ValuePromise<Filter>(.all, ignoreRepeated: true)
    let shown = Atomic<[String: RealGramArchiveItem]>(value: [:])
    weak var weakController: ItemListController?

    let arguments = RealGramListArguments(context: context, tap: { id in
        if id == "filter" {
            let sheet = realGramActionSheet(presentationData: context.sharedContext.currentPresentationData.with { $0 }, title: nil, actions: [
                (realGramText(context, "Все", "All"), false, { filter.set(.all) }),
                (realGramText(context, "Только удалённые", "Deleted Only"), false, { filter.set(.deleted) }),
                (realGramText(context, "Только изменённые", "Edited Only"), false, { filter.set(.edited) })
            ])
            weakController?.present(sheet, in: .window(.root))
        } else if let item = shown.with({ $0[id] }) {
            let sheet = realGramActionSheet(presentationData: context.sharedContext.currentPresentationData.with { $0 }, title: String(item.text.prefix(200)), actions: [
                (item.isDeleted ? realGramText(context, "Все удалённые в этом чате", "All Deleted in This Chat") : realGramText(context, "История правок", "Edit History"), false, {
                    if item.isDeleted {
                        weakController?.push(realGramDeletedMessagesController(context: context, peerId: item.peer.id))
                    } else {
                        weakController?.push(realGramEditHistoryController(context: context, message: item.message))
                    }
                }),
                (realGramText(context, "Открыть чат", "Open the Chat"), false, {
                    realGramOpenChat(context: context, from: weakController, peer: item.peer)
                })
            ])
            weakController?.present(sheet, in: .window(.root))
        }
    }, edit: { _, text in
        query.set(text)
    })

    let loading: Signal<[RealGramArchiveItem]?, NoError> = .single(nil)
    let items = loading
    |> then(realGramArchiveItems(context: context)
    |> map { items -> [RealGramArchiveItem]? in
        return items
    })
    let sections = combineLatest(queue: .mainQueue(), items, query.get(), filter.get())
    |> map { items, query, filter -> [[RealGramListRow]] in
        let filterTitle: String
        switch filter {
        case .all:
            filterTitle = realGramText(context, "Все", "All")
        case .deleted:
            filterTitle = realGramText(context, "Удалённые", "Deleted")
        case .edited:
            filterTitle = realGramText(context, "Изменённые", "Edited")
        }
        var result: [[RealGramListRow]] = [[
            RealGramListRow("search", .search(query, placeholder: realGramText(context, "Имя или слова", "Name or words"))),
            RealGramListRow("filter", .disclosure(realGramText(context, "Показывать", "Show"), label: filterTitle, icon: RealGramIcons.archiveSettingsIcon))
        ]]
        guard let items else {
            result.append([RealGramListRow("footer", .footer(realGramText(context, "Собираю…", "Gathering…")))])
            return result
        }
        let words = query.lowercased().split(separator: " ").map { String($0) }
        let found = items.filter { item in
            if (filter == .deleted && !item.isDeleted) || (filter == .edited && item.isDeleted) {
                return false
            }
            return words.allSatisfy { item.search.contains($0) }
        }
        let visible = Array(found.prefix(maxRows))
        let _ = shown.swap(Dictionary(visible.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }))
        var rows: [RealGramListRow] = []
        for item in visible {
            let mark = item.isDeleted ? realGramText(context, "Удалено", "Deleted") : realGramText(context, "Изменено", "Edited")
            rows.append(RealGramListRow(item.id, .peer(item.peer, detail: "\(mark): \(item.text)", label: realGramShortDate(item.timestamp))))
        }
        if found.isEmpty {
            rows.append(RealGramListRow("footer", .footer(items.isEmpty ? realGramText(context, "Пока никто ничего не удалял и не менял. Сюда попадает то, что RealGram сохранил, пока был запущен.", "Nobody has deleted or changed anything yet. What RealGram kept while it was running shows up here.") : realGramText(context, "Ничего не нашлось.", "Nothing found."))))
        } else if found.count > visible.count {
            rows.append(RealGramListRow("footer", .footer(realGramText(context, "Показаны последние \(visible.count) из \(found.count). Остальное найдёт поиск.", "The last \(visible.count) of \(found.count) are shown. Search finds the rest."))))
        }
        result.append(rows)
        return result
    }
    let controller = realGramListController(context: context, title: ("Удалённые и изменённые", "Deleted and Edited"), hero: ("clock.arrow.circlepath", RealGramIcons.red, ("Всё, что удалили или исправили в ваших чатах.", "Everything deleted or edited in your chats.")), arguments: arguments, sections: sections)
    weakController = controller
    return controller
}
