import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import LocalizedPeerData
import ItemListUI
import PresentationDataUtils
import AccountContext
import RealGramCore

/// A row of RealGram's plainer settings screens: what it shows and an id its screen knows it by.
struct RealGramListRow: Equatable {
    enum Kind: Equatable {
        case header(String)
        case footer(String)
        case peer(EnginePeer, detail: String, label: String)
        case disclosure(String, label: String, icon: UIImage?)
        case action(String, isDestructive: Bool)
        case toggle(String, Bool)
        case check(String, Bool)
        /// A text of any length; a tap on it is the row's.
        case text(String)
        case search(String, placeholder: String)
        case editor(String, placeholder: String, limit: Int)
    }

    var id: String
    var kind: Kind

    init(_ id: String, _ kind: Kind) {
        self.id = id
        self.kind = kind
    }
}

final class RealGramListArguments {
    let context: AccountContext
    let tap: (String) -> Void
    let toggle: (String, Bool) -> Void
    let edit: (String, String) -> Void

    init(context: AccountContext, tap: @escaping (String) -> Void, toggle: @escaping (String, Bool) -> Void = { _, _ in }, edit: @escaping (String, String) -> Void = { _, _ in }) {
        self.context = context
        self.tap = tap
        self.toggle = toggle
        self.edit = edit
    }
}

private struct RealGramListEntry: ItemListNodeEntry {
    let section: ItemListSectionId
    let index: Int
    let row: RealGramListRow

    var stableId: String {
        return self.row.id
    }

    static func <(lhs: RealGramListEntry, rhs: RealGramListEntry) -> Bool {
        return lhs.index < rhs.index
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! RealGramListArguments
        let id = self.row.id
        switch self.row.kind {
        case let .header(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .footer(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .peer(peer, detail, label):
            let data = arguments.context.sharedContext.currentPresentationData.with { $0 }
            let title = peer.id == arguments.context.account.peerId ? data.strings.DialogList_SavedMessages : peer.displayTitle(strings: data.strings, displayOrder: data.nameDisplayOrder)
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, context: arguments.context, iconPeer: peer, title: title, label: label, additionalDetailLabel: detail.isEmpty ? nil : detail, sectionId: self.section, style: .blocks, action: {
                arguments.tap(id)
            })
        case let .disclosure(title, label, icon):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, icon: icon, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.tap(id)
            })
        case let .action(title, isDestructive):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: isDestructive ? .destructive : .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.tap(id)
            })
        case let .toggle(title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.toggle(id, value)
            })
        case let .check(title, value):
            return ItemListCheckboxItem(presentationData: presentationData, systemStyle: .glass, title: title, style: .left, checked: value, zeroSeparatorInsets: false, sectionId: self.section, action: {
                arguments.tap(id)
            })
        case let .text(text):
            return ItemListMultilineTextItem(presentationData: presentationData, text: text, enabledEntityTypes: [], sectionId: self.section, style: .blocks, action: {
                arguments.tap(id)
            })
        case let .search(text, placeholder):
            return ItemListSingleLineInputItem(presentationData: presentationData, systemStyle: .glass, title: NSAttributedString(string: ""), text: text, placeholder: placeholder, type: .regular(capitalization: false, autocorrection: false), clearType: .always, sectionId: self.section, textUpdated: { text in
                arguments.edit(id, text)
            }, action: {})
        case let .editor(text, placeholder, limit):
            return ItemListMultilineInputItem(presentationData: presentationData, systemStyle: .glass, text: text, placeholder: placeholder, maxLength: ItemListMultilineInputItemTextLimit(value: limit, display: false), sectionId: self.section, style: .blocks, textUpdated: { text in
                arguments.edit(id, text)
            })
        }
    }
}

/// A screen of such rows, one array a section.
func realGramListController(context: AccountContext, title: (String, String), arguments: RealGramListArguments, done: (() -> Void)? = nil, sections: Signal<[[RealGramListRow]], NoError>) -> ItemListController {
    let signal = combineLatest(queue: .mainQueue(), context.sharedContext.presentationData, sections)
    |> map { presentationData, sections -> (ItemListControllerState, (ItemListNodeState, Any)) in
        var entries: [RealGramListEntry] = []
        for (section, rows) in sections.enumerated() {
            for row in rows {
                entries.append(RealGramListEntry(section: ItemListSectionId(section), index: entries.count, row: row))
            }
        }
        var doneButton: ItemListNavigationButton?
        if let done {
            doneButton = ItemListNavigationButton(content: .text(presentationData.strings.Common_Done), style: .bold, enabled: true, action: {
                done()
            })
        }
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(RealGramStrings.t(presentationData, title.0, title.1)), leftNavigationButton: nil, rightNavigationButton: doneButton, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }
    return ItemListController(context: context, state: signal)
}

/// Fires at once and at every `name` notification.
func realGramChanges(_ name: Notification.Name) -> Signal<Int, NoError> {
    return Signal { subscriber in
        subscriber.putNext(0)
        let observer = NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main, using: { _ in
            subscriber.putNext(0)
        })
        return ActionDisposable {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}

func realGramText(_ context: AccountContext, _ russian: String, _ english: String) -> String {
    return RealGramStrings.t(context.sharedContext.currentPresentationData.with { $0 }, russian, english)
}

/// "14:05" today, "21.12 14:05" before.
func realGramShortDate(_ timestamp: Int32) -> String {
    let date = Date(timeIntervalSince1970: TimeInterval(timestamp))
    let formatter = DateFormatter()
    formatter.dateFormat = Calendar.current.isDateInToday(date) ? "HH:mm" : "dd.MM HH:mm"
    return formatter.string(from: date)
}

func realGramOneLine(_ text: String) -> String {
    return String(text.replacingOccurrences(of: "\n", with: " ").prefix(200))
}

func realGramOpenChat(context: AccountContext, from controller: ViewController?, peer: EnginePeer) {
    guard let navigationController = controller?.navigationController as? NavigationController else {
        return
    }
    context.sharedContext.navigateToChatController(NavigateToChatControllerParams(navigationController: navigationController, context: context, chatLocation: .peer(peer)))
}

/// One text to write or change; Done saves it.
func realGramTextEditorController(context: AccountContext, title: (String, String), text: String, placeholder: (String, String), footer: (String, String), limit: Int, save: @escaping (String) -> Void) -> ViewController {
    let current = Atomic<String>(value: text)
    let shown = ValuePromise<String>(text, ignoreRepeated: true)
    var dismissImpl: (() -> Void)?
    let arguments = RealGramListArguments(context: context, tap: { _ in }, edit: { _, value in
        let _ = current.swap(value)
        shown.set(value)
    })
    let controller = realGramListController(context: context, title: title, arguments: arguments, done: {
        save(current.with { $0 }.trimmingCharacters(in: .whitespacesAndNewlines))
        dismissImpl?()
    }, sections: shown.get()
    |> map { text -> [[RealGramListRow]] in
        return [[
            RealGramListRow("text", .editor(text, placeholder: realGramText(context, placeholder.0, placeholder.1), limit: limit)),
            RealGramListRow("footer", .footer(realGramText(context, footer.0, footer.1)))
        ]]
    })
    dismissImpl = { [weak controller] in
        controller?.view.endEditing(true)
        controller?.dismiss()
    }
    return controller
}
