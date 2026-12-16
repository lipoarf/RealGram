import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramCore
import TelegramPresentationData
import ItemListUI
import PresentationDataUtils
import AccountContext
import RealGramCore
import RealGramIcons

private final class RealGramSettingsControllerArguments {
    let update: ((inout RealGramSettingsValues) -> Void) -> Void

    init(update: @escaping ((inout RealGramSettingsValues) -> Void) -> Void) {
        self.update = update
    }
}

private enum RealGramSettingsSection: Int32 {
    case ghost
    case ghostParts
    case messages
    case notice
    case background
    case protection
    case credit
}

private enum RealGramSettingsEntry: ItemListNodeEntry {
    case ghostHeader(String)
    case ghostMode(String, Bool)

    case ghostPartsHeader(String)
    case ghostNoReadReceipts(String, Bool, enabled: Bool)
    case ghostNoOnline(String, Bool, enabled: Bool)
    case ghostNoTyping(String, Bool, enabled: Bool)
    case ghostNoStoryViews(String, Bool, enabled: Bool)
    case ghostFooter(String)

    case messagesHeader(String)
    case saveDeletedMessages(String, Bool)
    case saveDeletedMedia(String, Bool, enabled: Bool)
    case saveEditHistory(String, Bool)

    case noticeHeader(String)
    case sendNoticePrivate(String, Bool)
    case sendNoticeGroups(String, Bool)
    case noticeFooter(String)

    case backgroundHeader(String)
    case backgroundNotifications(String, Bool)
    case backgroundFooter(String)

    case protectionHeader(String)
    case bypassCopyProtection(String, Bool)
    case protectionFooter(String)

    case credit(String)

    var section: ItemListSectionId {
        switch self {
        case .ghostHeader, .ghostMode:
            return RealGramSettingsSection.ghost.rawValue
        case .ghostPartsHeader, .ghostNoReadReceipts, .ghostNoOnline, .ghostNoTyping, .ghostNoStoryViews, .ghostFooter:
            return RealGramSettingsSection.ghostParts.rawValue
        case .messagesHeader, .saveDeletedMessages, .saveDeletedMedia, .saveEditHistory:
            return RealGramSettingsSection.messages.rawValue
        case .noticeHeader, .sendNoticePrivate, .sendNoticeGroups, .noticeFooter:
            return RealGramSettingsSection.notice.rawValue
        case .backgroundHeader, .backgroundNotifications, .backgroundFooter:
            return RealGramSettingsSection.background.rawValue
        case .protectionHeader, .bypassCopyProtection, .protectionFooter:
            return RealGramSettingsSection.protection.rawValue
        case .credit:
            return RealGramSettingsSection.credit.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .ghostHeader:
            return 0
        case .ghostMode:
            return 1
        case .ghostPartsHeader:
            return 10
        case .ghostNoReadReceipts:
            return 11
        case .ghostNoOnline:
            return 12
        case .ghostNoTyping:
            return 13
        case .ghostNoStoryViews:
            return 14
        case .ghostFooter:
            return 15
        case .messagesHeader:
            return 20
        case .saveDeletedMessages:
            return 21
        case .saveDeletedMedia:
            return 22
        case .saveEditHistory:
            return 23
        case .noticeHeader:
            return 30
        case .sendNoticePrivate:
            return 31
        case .sendNoticeGroups:
            return 32
        case .noticeFooter:
            return 33
        case .backgroundHeader:
            return 35
        case .backgroundNotifications:
            return 36
        case .backgroundFooter:
            return 37
        case .protectionHeader:
            return 40
        case .bypassCopyProtection:
            return 41
        case .protectionFooter:
            return 42
        case .credit:
            return 50
        }
    }

    static func <(lhs: RealGramSettingsEntry, rhs: RealGramSettingsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! RealGramSettingsControllerArguments
        switch self {
        case let .ghostHeader(text), let .ghostPartsHeader(text), let .messagesHeader(text), let .noticeHeader(text), let .backgroundHeader(text), let .protectionHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .ghostFooter(text), let .noticeFooter(text), let .backgroundFooter(text), let .protectionFooter(text), let .credit(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .ghostMode(title, value):
            return self.switchItem(presentationData, title, value, enabled: true) { value in
                arguments.update { $0.ghostEnabled = value }
            }
        case let .ghostNoReadReceipts(title, value, enabled):
            return self.switchItem(presentationData, title, value, enabled: enabled) { value in
                arguments.update { $0.ghostHidesReadReceipts = value }
            }
        case let .ghostNoOnline(title, value, enabled):
            return self.switchItem(presentationData, title, value, enabled: enabled) { value in
                arguments.update { $0.ghostHidesOnline = value }
            }
        case let .ghostNoTyping(title, value, enabled):
            return self.switchItem(presentationData, title, value, enabled: enabled) { value in
                arguments.update { $0.ghostHidesTyping = value }
            }
        case let .ghostNoStoryViews(title, value, enabled):
            return self.switchItem(presentationData, title, value, enabled: enabled) { value in
                arguments.update { $0.ghostHidesStoryViews = value }
            }
        case let .saveDeletedMessages(title, value):
            return self.switchItem(presentationData, title, value, enabled: true) { value in
                arguments.update { $0.saveDeletedMessages = value }
            }
        case let .saveDeletedMedia(title, value, enabled):
            return self.switchItem(presentationData, title, value, enabled: enabled) { value in
                arguments.update { $0.saveDeletedMedia = value }
            }
        case let .saveEditHistory(title, value):
            return self.switchItem(presentationData, title, value, enabled: true) { value in
                arguments.update { $0.saveEditHistory = value }
            }
        case let .sendNoticePrivate(title, value):
            return self.switchItem(presentationData, title, value, enabled: true) { value in
                arguments.update { $0.sendDeletionNotice = value }
            }
        case let .sendNoticeGroups(title, value):
            return self.switchItem(presentationData, title, value, enabled: true) { value in
                arguments.update { $0.sendDeletionNoticeInGroups = value }
            }
        case let .backgroundNotifications(title, value):
            return self.switchItem(presentationData, title, value, enabled: true) { value in
                arguments.update { $0.backgroundNotifications = value }
            }
        case let .bypassCopyProtection(title, value):
            return self.switchItem(presentationData, title, value, enabled: true) { value in
                arguments.update { $0.bypassCopyProtection = value }
            }
        }
    }

    private func switchItem(_ presentationData: ItemListPresentationData, _ title: String, _ value: Bool, enabled: Bool, _ updated: @escaping (Bool) -> Void) -> ListViewItem {
        return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, enabled: enabled, sectionId: self.section, style: .blocks, updated: updated)
    }
}

private func realGramSettingsEntries(strings: RealGramStringsTable, values: RealGramSettingsValues) -> [RealGramSettingsEntry] {
    var entries: [RealGramSettingsEntry] = []

    entries.append(.ghostHeader(strings.ghostHeader))
    entries.append(.ghostMode(strings.ghostMode, values.ghostEnabled))

    entries.append(.ghostPartsHeader(strings.ghostPartsHeader))
    entries.append(.ghostNoReadReceipts(strings.ghostNoReadReceipts, values.ghostHidesReadReceipts, enabled: values.ghostEnabled))
    entries.append(.ghostNoOnline(strings.ghostNoOnline, values.ghostHidesOnline, enabled: values.ghostEnabled))
    entries.append(.ghostNoTyping(strings.ghostNoTyping, values.ghostHidesTyping, enabled: values.ghostEnabled))
    entries.append(.ghostNoStoryViews(strings.ghostNoStoryViews, values.ghostHidesStoryViews, enabled: values.ghostEnabled))
    entries.append(.ghostFooter(strings.ghostFooter))

    entries.append(.messagesHeader(strings.messagesHeader))
    entries.append(.saveDeletedMessages(strings.saveDeletedMessages, values.saveDeletedMessages))
    entries.append(.saveDeletedMedia(strings.saveDeletedMedia, values.saveDeletedMedia, enabled: values.saveDeletedMessages))
    entries.append(.saveEditHistory(strings.saveEditHistory, values.saveEditHistory))

    entries.append(.noticeHeader(strings.noticeHeader))
    entries.append(.sendNoticePrivate(strings.sendNoticePrivate, values.sendDeletionNotice))
    entries.append(.sendNoticeGroups(strings.sendNoticeGroups, values.sendDeletionNoticeInGroups))
    entries.append(.noticeFooter("\(strings.noticeFooterPrefix)\n«\(RealGramTexts.deletionNotice)»"))

    entries.append(.backgroundHeader(strings.backgroundHeader))
    entries.append(.backgroundNotifications(strings.backgroundNotifications, values.backgroundNotifications))
    entries.append(.backgroundFooter(strings.backgroundFooter))

    entries.append(.protectionHeader(strings.protectionHeader))
    entries.append(.bypassCopyProtection(strings.bypassCopyProtection, values.bypassCopyProtection))
    entries.append(.protectionFooter(strings.protectionFooter))

    entries.append(.credit(RealGramTexts.credit))

    return entries
}

/// `RealGramSettings.shared` as a signal, current value first.
public func realGramSettingsSignal() -> Signal<RealGramSettingsValues, NoError> {
    return Signal { subscriber in
        let disposable = RealGramSettings.shared.observe { values in
            subscriber.putNext(values)
        }
        return ActionDisposable {
            disposable.dispose()
        }
    }
}

public func realGramSettingsController(context: AccountContext) -> ViewController {
    let arguments = RealGramSettingsControllerArguments(update: { f in
        RealGramSettings.shared.update(f)
    })

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        realGramSettingsSignal()
    )
    |> map { presentationData, values -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let strings = RealGramStrings.s(presentationData)
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(strings.title), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: realGramSettingsEntries(strings: strings, values: values), style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    return ItemListController(context: context, state: signal)
}

/// The Settings row's icons (vector-drawn, see `RealGramIcons`).
public let realGramSettingsIcon: UIImage = RealGramIcons.realGramSettingsIcon
public let realGramGhostSettingsIcon: UIImage = RealGramIcons.ghostSettingsIcon
