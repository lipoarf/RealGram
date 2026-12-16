import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import TextFormat
import PresentationDataUtils
import AccountContext
import RealGramCore

private enum RealGramEditHistoryEntry: ItemListNodeEntry {
    case version(index: Int32, header: String, text: String)

    var section: ItemListSectionId {
        switch self {
        case let .version(index, _, _):
            return index
        }
    }

    var stableId: Int32 {
        switch self {
        case let .version(index, _, _):
            return index
        }
    }

    static func <(lhs: RealGramEditHistoryEntry, rhs: RealGramEditHistoryEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        switch self {
        case let .version(_, header, text):
            return ItemListMultilineTextItem(presentationData: presentationData, text: header + "\n" + text, enabledEntityTypes: [], sectionId: self.section, style: .blocks)
        }
    }
}

private func realGramEditHistoryDateString(_ date: Int32) -> String {
    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm dd.MM.yyyy"
    return formatter.string(from: Date(timeIntervalSince1970: TimeInterval(date)))
}

/// The earlier versions this account kept of a message's text, oldest first, then the current text.
public func realGramEditHistoryVersions(context: AccountContext, messageId: EngineMessage.Id) -> [RealGramEditVersion] {
    guard let store = realGramEditHistoryStore(account: context.account) else {
        return []
    }
    return store.versions(peerKey: messageId.peerId.toInt64(), namespace: messageId.namespace, messageId: messageId.id)
}

/// Whether the message has earlier versions: a file check, for the context menu.
public func realGramHasEditHistory(context: AccountContext, messageId: EngineMessage.Id) -> Bool {
    guard let store = realGramEditHistoryStore(account: context.account) else {
        return false
    }
    return store.hasVersions(peerKey: messageId.peerId.toInt64(), namespace: messageId.namespace, messageId: messageId.id)
}

public func realGramEditHistoryController(context: AccountContext, messageId: EngineMessage.Id, currentText: String, currentDate: Int32) -> ViewController {
    let versions = realGramEditHistoryVersions(context: context, messageId: messageId)
    let signal = context.sharedContext.presentationData
    |> map { presentationData -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = RealGramStrings.s(presentationData)
        var entries: [RealGramEditHistoryEntry] = []
        for (index, version) in versions.enumerated() {
            entries.append(.version(index: Int32(index), header: realGramEditHistoryDateString(version.date), text: version.text))
        }
        entries.append(.version(index: Int32(versions.count), header: "\(realGramEditHistoryDateString(currentDate)) · \(strings.editHistoryCurrent)", text: currentText))
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.editHistory), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: entries, style: .blocks, animateChanges: false)
        return (controllerState, (listState, ()))
    }
    return ItemListController(context: context, state: signal)
}
