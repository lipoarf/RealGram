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

private final class RealGramSettingsControllerArguments {
    let update: ((inout RealGramSettingsValues) -> Void) -> Void

    init(update: @escaping ((inout RealGramSettingsValues) -> Void) -> Void) {
        self.update = update
    }
}

private enum RealGramSettingsSection: Int32 {
    case messages
    case notice
    case ghost
    case credit
}

private enum RealGramSettingsEntry: ItemListNodeEntry {
    case messagesHeader(String)
    case saveDeletedMessages(String, Bool)
    case saveDeletedMedia(String, Bool, enabled: Bool)
    case saveEditHistory(String, Bool)

    case noticeHeader(String)
    case sendNoticePrivate(String, Bool)
    case sendNoticeGroups(String, Bool)
    case noticeFooter(String)

    case ghostHeader(String)
    case ghostNoReadReceipts(String, Bool)
    case ghostNoOnline(String, Bool)
    case ghostNoTyping(String, Bool)
    case ghostFooter(String)

    case credit(String)

    var section: ItemListSectionId {
        switch self {
        case .messagesHeader, .saveDeletedMessages, .saveDeletedMedia, .saveEditHistory:
            return RealGramSettingsSection.messages.rawValue
        case .noticeHeader, .sendNoticePrivate, .sendNoticeGroups, .noticeFooter:
            return RealGramSettingsSection.notice.rawValue
        case .ghostHeader, .ghostNoReadReceipts, .ghostNoOnline, .ghostNoTyping, .ghostFooter:
            return RealGramSettingsSection.ghost.rawValue
        case .credit:
            return RealGramSettingsSection.credit.rawValue
        }
    }

    var stableId: Int32 {
        switch self {
        case .messagesHeader:
            return 0
        case .saveDeletedMessages:
            return 1
        case .saveDeletedMedia:
            return 2
        case .saveEditHistory:
            return 3
        case .noticeHeader:
            return 10
        case .sendNoticePrivate:
            return 11
        case .sendNoticeGroups:
            return 12
        case .noticeFooter:
            return 13
        case .ghostHeader:
            return 20
        case .ghostNoReadReceipts:
            return 21
        case .ghostNoOnline:
            return 22
        case .ghostNoTyping:
            return 23
        case .ghostFooter:
            return 24
        case .credit:
            return 30
        }
    }

    static func <(lhs: RealGramSettingsEntry, rhs: RealGramSettingsEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! RealGramSettingsControllerArguments
        switch self {
        case let .messagesHeader(text), let .noticeHeader(text), let .ghostHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .noticeFooter(text), let .ghostFooter(text), let .credit(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .saveDeletedMessages(title, value):
            return self.switchItem(presentationData, title, value) { value in
                arguments.update { $0.saveDeletedMessages = value }
            }
        case let .saveDeletedMedia(title, value, enabled):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, enabled: enabled, sectionId: self.section, style: .blocks, updated: { value in
                arguments.update { $0.saveDeletedMedia = value }
            })
        case let .saveEditHistory(title, value):
            return self.switchItem(presentationData, title, value) { value in
                arguments.update { $0.saveEditHistory = value }
            }
        case let .sendNoticePrivate(title, value):
            return self.switchItem(presentationData, title, value) { value in
                arguments.update { $0.sendDeletionNotice = value }
            }
        case let .sendNoticeGroups(title, value):
            return self.switchItem(presentationData, title, value) { value in
                arguments.update { $0.sendDeletionNoticeInGroups = value }
            }
        case let .ghostNoReadReceipts(title, value):
            return self.switchItem(presentationData, title, value) { value in
                arguments.update { $0.ghostNoReadReceipts = value }
            }
        case let .ghostNoOnline(title, value):
            return self.switchItem(presentationData, title, value) { value in
                arguments.update { $0.ghostNoOnline = value }
            }
        case let .ghostNoTyping(title, value):
            return self.switchItem(presentationData, title, value) { value in
                arguments.update { $0.ghostNoTyping = value }
            }
        }
    }

    private func switchItem(_ presentationData: ItemListPresentationData, _ title: String, _ value: Bool, _ updated: @escaping (Bool) -> Void) -> ListViewItem {
        return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: updated)
    }
}

private func realGramSettingsEntries(strings: RealGramStringsTable, values: RealGramSettingsValues) -> [RealGramSettingsEntry] {
    var entries: [RealGramSettingsEntry] = []

    entries.append(.messagesHeader(strings.messagesHeader))
    entries.append(.saveDeletedMessages(strings.saveDeletedMessages, values.saveDeletedMessages))
    entries.append(.saveDeletedMedia(strings.saveDeletedMedia, values.saveDeletedMedia, enabled: values.saveDeletedMessages))
    entries.append(.saveEditHistory(strings.saveEditHistory, values.saveEditHistory))

    entries.append(.noticeHeader(strings.noticeHeader))
    entries.append(.sendNoticePrivate(strings.sendNoticePrivate, values.sendDeletionNotice))
    entries.append(.sendNoticeGroups(strings.sendNoticeGroups, values.sendDeletionNoticeInGroups))
    entries.append(.noticeFooter("\(strings.noticeFooterPrefix)\n«\(RealGramTexts.deletionNotice)»"))

    entries.append(.ghostHeader(strings.ghostHeader))
    entries.append(.ghostNoReadReceipts(strings.ghostNoReadReceipts, values.ghostNoReadReceipts))
    entries.append(.ghostNoOnline(strings.ghostNoOnline, values.ghostNoOnline))
    entries.append(.ghostNoTyping(strings.ghostNoTyping, values.ghostNoTyping))
    entries.append(.ghostFooter(strings.ghostFooter))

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

/// The Settings row's icon: a white «R» on RealGram's violet, the size of Telegram's settings icons.
public let realGramSettingsIcon: UIImage? = generateImage(CGSize(width: 30.0, height: 30.0), rotatedContext: { size, context in
    let bounds = CGRect(origin: CGPoint(), size: size)
    context.clear(bounds)
    context.addPath(UIBezierPath(roundedRect: bounds, cornerRadius: 7.0).cgPath)
    context.clip()
    var locations: [CGFloat] = [0.0, 1.0]
    let colors = [UIColor(rgb: 0x9B5CFF).cgColor, UIColor(rgb: 0x5A30D2).cgColor] as CFArray
    if let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: &locations) {
        context.drawLinearGradient(gradient, start: CGPoint(), end: CGPoint(x: 0.0, y: size.height), options: [])
    }
    UIGraphicsPushContext(context)
    let text = NSAttributedString(string: "R", attributes: [
        .font: UIFont.systemFont(ofSize: 19.0, weight: .bold),
        .foregroundColor: UIColor.white
    ])
    let textSize = text.size()
    text.draw(at: CGPoint(x: (size.width - textSize.width) / 2.0, y: (size.height - textSize.height) / 2.0))
    UIGraphicsPopContext()
})
