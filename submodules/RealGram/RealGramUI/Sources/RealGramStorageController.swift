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

/// Deletes kept messages and earlier texts older than `keepDeletedDays`, once a day while RealGram runs.
public enum RealGramStorage {
    private static let day: Int32 = 24 * 60 * 60

    /// Call it once per account context. The first look is a minute after the launch, out of its way.
    public static func start(context: AccountContext) {
        self.schedule(context: context, after: 60.0)
    }

    private static func schedule(context: AccountContext, after delay: Double) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: { [weak context] in
            guard let context else {
                return
            }
            let defaults = RealGramSettings.sharedDefaults()
            let key = "realgram.storage.cleanedAt.\(context.account.peerId.toInt64())"
            let now = Int32(Date().timeIntervalSince1970)
            if RealGramSettings.shared.values.keepDeletedDays > 0 && now - Int32(clamping: defaults.integer(forKey: key)) >= RealGramStorage.day {
                defaults.set(Int(now), forKey: key)
                let _ = RealGramStorage.clean(context: context).startStandalone()
            }
            RealGramStorage.schedule(context: context, after: 6.0 * 60.0 * 60.0)
        })
    }

    static func clean(context: AccountContext) -> Signal<Never, NoError> {
        let days = RealGramSettings.shared.values.keepDeletedDays
        if days <= 0 {
            return .complete()
        }
        return context.engine.messages.realGramRemoveKept(peerId: nil, before: Int32(Date().timeIntervalSince1970) - Int32(days) * RealGramStorage.day)
    }
}

private struct RealGramStorageState {
    var chats: [RealGramKeptChat]
    var edits: [Int64: (count: Int, size: Int64)]
    var peers: [Int64: EnginePeer]
}

private func realGramStorageState(context: AccountContext) -> Signal<RealGramStorageState, NoError> {
    let store = realGramEditHistoryStore(account: context.account)
    let edits = Signal<[Int64: (count: Int, size: Int64)], NoError> { subscriber in
        var result: [Int64: (count: Int, size: Int64)] = [:]
        for record in store?.records() ?? [] {
            let current = result[record.peerKey] ?? (0, 0)
            result[record.peerKey] = (current.count + 1, current.size + record.size)
        }
        subscriber.putNext(result)
        subscriber.putCompletion()
        return EmptyDisposable
    }
    |> runOn(Queue.concurrentDefaultQueue())
    return combineLatest(context.engine.messages.realGramKeptChats(), edits)
    |> mapToSignal { chats, edits -> Signal<RealGramStorageState, NoError> in
        return realGramPeerMap(context: context, peerIds: Array(Set(chats.map { $0.peerId.toInt64() } + Array(edits.keys))))
        |> take(1)
        |> map { peers -> RealGramStorageState in
            return RealGramStorageState(chats: chats, edits: edits, peers: peers)
        }
    }
}

/// RealGram ▸ Storage: what the kept messages take, how long they stay, and clearing them chat by chat.
public func realGramStorageController(context: AccountContext) -> ViewController {
    let reload = ValuePromise<Int>(0, ignoreRepeated: false)
    let isBusy = ValuePromise<Bool>(false, ignoreRepeated: true)
    let currentState = Atomic<RealGramStorageState?>(value: nil)
    weak var weakController: ItemListController?

    let run: (Signal<Never, NoError>) -> Void = { signal in
        isBusy.set(true)
        let _ = (signal
        |> deliverOnMainQueue).startStandalone(completed: {
            isBusy.set(false)
            reload.set(0)
        })
    }
    let confirm: (String, String, @escaping () -> Void) -> Void = { title, button, action in
        let sheet = realGramActionSheet(presentationData: context.sharedContext.currentPresentationData.with { $0 }, title: title, actions: [(button, true, action)])
        weakController?.present(sheet, in: .window(.root))
    }

    let arguments = RealGramListArguments(context: context, tap: { id in
        if id == "clear" {
            confirm(realGramText(context, "Сохранённые удалённые сообщения с их фото, видео и файлами и история правок этого аккаунта сотрутся навсегда.", "This account's kept deleted messages with their media, and the edit history, will be gone for good."), realGramText(context, "Очистить всё", "Clear Everything"), {
                run(context.engine.messages.realGramRemoveKept(peerId: nil, before: nil))
            })
        } else if id.hasPrefix("keep."), let days = Int(id.dropFirst(5)) {
            let current = RealGramSettings.shared.values.keepDeletedDays
            if days == current {
                return
            }
            let apply = {
                RealGramSettings.shared.update { $0.keepDeletedDays = days }
                if days > 0 {
                    run(RealGramStorage.clean(context: context))
                }
            }
            if days == 0 || (current != 0 && days > current) {
                apply()
            } else {
                confirm(realGramText(context, "Всё, что сохранено больше \(days) дней назад, сотрётся сейчас и будет стираться дальше.", "Everything kept more than \(days) days ago will be deleted now, and so on from now."), realGramText(context, "Хранить \(days) дней", "Keep for \(days) Days"), apply)
            }
        } else if id.hasPrefix("chat."), let peerId = Int64(id.dropFirst(5)) {
            let hasDeleted = currentState.with { $0?.chats.contains(where: { $0.peerId.toInt64() == peerId }) ?? false }
            var actions: [(title: String, isDestructive: Bool, action: () -> Void)] = []
            if hasDeleted {
                actions.append((realGramText(context, "Показать удалённые", "Show Deleted Messages"), false, {
                    weakController?.push(realGramDeletedMessagesController(context: context, peerId: EnginePeer.Id(peerId)))
                }))
            }
            actions.append((realGramText(context, "Очистить этот чат", "Clear This Chat"), true, {
                run(context.engine.messages.realGramRemoveKept(peerId: EnginePeer.Id(peerId), before: nil))
            }))
            let sheet = realGramActionSheet(presentationData: context.sharedContext.currentPresentationData.with { $0 }, title: realGramText(context, "Очистка сотрёт копии удалённых сообщений и историю правок этого чата навсегда. Сам чат останется.", "Clearing deletes this chat's kept messages and edit history for good. The chat itself stays."), actions: actions)
            weakController?.present(sheet, in: .window(.root))
        }
    })

    let loading: Signal<RealGramStorageState?, NoError> = .single(nil)
    let state = loading
    |> then(reload.get()
    |> mapToSignal { _ -> Signal<RealGramStorageState?, NoError> in
        return realGramStorageState(context: context)
        |> map { state -> RealGramStorageState? in
            return state
        }
    })
    let sections = combineLatest(queue: .mainQueue(), state, realGramSettingsSignal(), isBusy.get())
    |> map { state, values, isBusy -> [[RealGramListRow]] in
        let _ = currentState.swap(state)
        let formatting = DataSizeStringFormatting(presentationData: context.sharedContext.currentPresentationData.with { $0 })
        func size(_ value: Int64) -> String {
            return dataSizeString(value, formatting: formatting)
        }
        let isWaiting = state == nil || isBusy
        let deletedCount = state?.chats.reduce(0, { $0 + $1.count }) ?? 0
        let deletedSize = state?.chats.reduce(Int64(0), { $0 + $1.size }) ?? 0
        let editCount = state?.edits.values.reduce(0, { $0 + $1.count }) ?? 0
        let editSize = state?.edits.values.reduce(Int64(0), { $0 + $1.size }) ?? 0

        var result: [[RealGramListRow]] = []
        var total = [RealGramListRow("totalHeader", .header(realGramText(context, "ЗАНЯТО", "IN USE")))]
        if isWaiting {
            total.append(RealGramListRow("waiting", .footer(realGramText(context, "Считаю…", "Counting…"))))
        } else {
            total.append(RealGramListRow("total", .text(realGramText(context, "Удалённые сообщения: \(deletedCount), файлы \(size(deletedSize))\nИзменённые сообщения: \(editCount), \(size(editSize))", "Deleted messages: \(deletedCount), files \(size(deletedSize))\nEdited messages: \(editCount), \(size(editSize))"))))
            if deletedCount + editCount > 0 {
                total.append(RealGramListRow("clear", .action(realGramText(context, "Очистить всё", "Clear Everything"), isDestructive: true)))
            }
            total.append(RealGramListRow("totalFooter", .footer(realGramText(context, "Считается этот аккаунт. Обычный кэш Telegram чистится отдельно: Настройки ▸ Данные и память.", "This account only. Telegram's own cache is cleared separately: Settings ▸ Data and Storage."))))
        }
        result.append(total)

        let choices: [(Int, String)] = [
            (0, realGramText(context, "Всегда", "For Ever")),
            (90, realGramText(context, "90 дней", "90 Days")),
            (30, realGramText(context, "30 дней", "30 Days")),
            (7, realGramText(context, "7 дней", "7 Days"))
        ]
        var keep = [RealGramListRow("keepHeader", .header(realGramText(context, "СКОЛЬКО ХРАНИТЬ", "HOW LONG TO KEEP")))]
        for (days, title) in choices {
            keep.append(RealGramListRow("keep.\(days)", .check(title, values.keepDeletedDays == days)))
        }
        keep.append(RealGramListRow("keepFooter", .footer(realGramText(context, "Более старое стирается само раз в день. Действует для всех аккаунтов.", "Older ones are deleted by themselves once a day. Applies to all accounts."))))
        result.append(keep)

        if let state, !isBusy {
            var chats: [Int64: (deleted: Int, edited: Int, size: Int64)] = [:]
            for chat in state.chats {
                chats[chat.peerId.toInt64()] = (chat.count, 0, chat.size)
            }
            for (peerId, edits) in state.edits {
                let current = chats[peerId] ?? (0, 0, 0)
                chats[peerId] = (current.deleted, edits.count, current.size + edits.size)
            }
            var rows = [RealGramListRow("chatsHeader", .header(realGramText(context, "ПО ЧАТАМ", "BY CHAT")))]
            for (peerId, chat) in chats.sorted(by: { $0.value.size != $1.value.size ? $0.value.size > $1.value.size : $0.key < $1.key }) {
                guard let peer = state.peers[peerId] else {
                    continue
                }
                var parts: [String] = []
                if chat.deleted > 0 {
                    parts.append(realGramText(context, "удалённых: \(chat.deleted)", "deleted: \(chat.deleted)"))
                }
                if chat.edited > 0 {
                    parts.append(realGramText(context, "изменённых: \(chat.edited)", "edited: \(chat.edited)"))
                }
                rows.append(RealGramListRow("chat.\(peerId)", .peer(peer, detail: parts.joined(separator: ", "), label: size(chat.size))))
            }
            if rows.count > 1 {
                result.append(rows)
            }
        }
        return result
    }
    let controller = realGramListController(context: context, title: ("Хранилище", "Storage"), hero: ("internaldrive.fill", RealGramIcons.gray, ("Сколько места занимают удалённые сообщения и файлы.", "How much space deleted messages and files take.")), arguments: arguments, sections: sections)
    weakController = controller
    return controller
}
