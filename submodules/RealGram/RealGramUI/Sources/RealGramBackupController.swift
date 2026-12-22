import Foundation
import UIKit
import UniformTypeIdentifiers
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

/// Gives the chosen file's data back; keeps itself alive while the picker is open.
private final class RealGramBackupPicker: NSObject, UIDocumentPickerDelegate {
    private static var current: RealGramBackupPicker?
    private let completion: (Data?) -> Void

    private init(completion: @escaping (Data?) -> Void) {
        self.completion = completion
    }

    static func present(context: AccountContext, completion: @escaping (Data?) -> Void) {
        let delegate = RealGramBackupPicker(completion: completion)
        self.current = delegate
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.propertyList, .data], asCopy: true)
        picker.delegate = delegate
        context.sharedContext.applicationBindings.presentNativeController(picker)
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        RealGramBackupPicker.current = nil
        guard let url = urls.first else {
            return
        }
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        // A backup is a few hundred kilobytes: a film picked by mistake is not read whole.
        if size > 50 * 1024 * 1024 {
            self.completion(nil)
        } else {
            self.completion(try? Data(contentsOf: url))
        }
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        RealGramBackupPicker.current = nil
    }
}

/// RealGram ▸ Backup: the settings and the AI's memory to a file and back.
public func realGramBackupController(context: AccountContext) -> ViewController {
    weak var weakController: ItemListController?
    let alert: (String) -> Void = { text in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        weakController?.present(textAlertController(context: context, title: nil, text: text, actions: [TextAlertAction(type: .defaultAction, title: presentationData.strings.Common_OK, action: {})]), in: .window(.root))
    }

    let arguments = RealGramListArguments(context: context, tap: { id in
        if id == "save" {
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "yyyy-MM-dd"
            let path = NSTemporaryDirectory() + "RealGram-\(formatter.string(from: Date())).plist"
            guard let controller = weakController, let data = RealGramBackup.make(), (try? data.write(to: URL(fileURLWithPath: path), options: .atomic)) != nil else {
                alert(realGramText(context, "Не получилось создать файл.", "Could not make the file."))
                return
            }
            let activity = UIActivityViewController(activityItems: [URL(fileURLWithPath: path)], applicationActivities: nil)
            if let popover = activity.popoverPresentationController {
                popover.sourceView = controller.view
                popover.sourceRect = CGRect(x: controller.view.bounds.midX, y: controller.view.bounds.midY, width: 1.0, height: 1.0)
                popover.permittedArrowDirections = []
            }
            context.sharedContext.applicationBindings.presentNativeController(activity)
        } else if id == "restore" {
            let sheet = realGramActionSheet(presentationData: context.sharedContext.currentPresentationData.with { $0 }, title: realGramText(context, "Нынешние настройки RealGram и память ИИ заменятся теми, что в файле. Вместе с ними вернутся включённые автоответы и автопилот. Берите только свой файл.", "RealGram's present settings and the AI's memory will be replaced by the file's. Auto-replies and the autopilot come back as they were in it. Use only your own file."), actions: [
                (realGramText(context, "Выбрать файл", "Choose a File"), true, {
                    RealGramBackupPicker.present(context: context, completion: { data in
                        if let data, RealGramBackup.restore(data) {
                            alert(realGramText(context, "Восстановлено. Перезапустите RealGram, чтобы применилось оформление. Ключ ИИ, если он был свой, введите заново.", "Restored. Restart RealGram for the design to apply. If you had your own AI key, enter it again."))
                        } else {
                            alert(realGramText(context, "Это не копия RealGram.", "This is not a RealGram backup."))
                        }
                    })
                })
            ])
            weakController?.present(sheet, in: .window(.root))
        }
    })
    let controller = realGramListController(context: context, title: ("Резервная копия", "Backup"), hero: ("doc.fill", RealGramIcons.blue, ("Настройки и память ИИ одним файлом.", "Settings and the AI's memory in one file.")), arguments: arguments, sections: .single([[
        RealGramListRow("save", .action(realGramText(context, "Сохранить в файл", "Save to a File"), isDestructive: false)),
        RealGramListRow("restore", .action(realGramText(context, "Восстановить из файла", "Restore from a File"), isDestructive: false)),
        RealGramListRow("footer", .footer(realGramText(context, "В файле: настройки RealGram, память ИИ и ваши инструкции, чаты с автоответом, автопилот. Пригодится, если переустановите приложение.\n\nНет в файле: ключа и адреса ИИ, разговоров с ассистентом, удалённых сообщений и правок.\n\nВ памяти ИИ есть личное о вас и собеседниках, а файл не зашифрован: храните его у себя.", "In the file: RealGram's settings, the AI's memory and your instructions, the chats with auto-reply, the autopilot. Handy when you install the app anew.\n\nNot in it: the AI key and address, conversations with the assistant, deleted messages and edits.\n\nThe AI's memory holds private things about you and others, and the file is not encrypted: keep it to yourself.")))
    ]]))
    weakController = controller
    return controller
}

/// RealGram ▸ Background: what runs while RealGram is closed.
public func realGramBackgroundController(context: AccountContext) -> ViewController {
    let arguments = RealGramListArguments(context: context, tap: { _ in }, toggle: { id, value in
        if id == "lowPower" {
            RealGramSettings.shared.update { $0.backgroundSleepsInLowPower = value }
        } else if id.hasPrefix("account."), let peerId = Int64(id.dropFirst(8)) {
            RealGramSettings.shared.setSkippedInBackground(accountPeerId: peerId, !value)
        }
    })
    let sections = combineLatest(queue: .mainQueue(), realGramSettingsSignal(), context.sharedContext.activeAccountsWithInfo)
    |> map { values, accounts -> [[RealGramListRow]] in
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        var result: [[RealGramListRow]] = [[
            RealGramListRow("lowPower", .toggle(realGramText(context, "Не работать в энергосбережении", "Rest in Low Power Mode"), values.backgroundSleepsInLowPower)),
            RealGramListRow("lowPowerFooter", .footer(realGramText(context, "Когда на iPhone включён режим энергосбережения, RealGram в фоне засыпает: уведомлений и автоответов не будет, пока вы его не откроете.", "While the iPhone is in Low Power Mode, RealGram sleeps in the background: no notifications and no auto-replies until you open it.")))
        ]]
        let skipped = RealGramSettings.shared.backgroundSkippedAccounts
        var rows = [RealGramListRow("accountsHeader", .header(realGramText(context, "АККАУНТЫ В ФОНЕ", "ACCOUNTS IN THE BACKGROUND")))]
        for account in accounts.accounts {
            let peerId = account.peer.id.toInt64()
            rows.append(RealGramListRow("account.\(peerId)", .toggle(account.peer.displayTitle(strings: presentationData.strings, displayOrder: presentationData.nameDisplayOrder), !skipped.contains(peerId))))
        }
        rows.append(RealGramListRow("accountsFooter", .footer(realGramText(context, "Каждый аккаунт держит в фоне своё соединение. У выключенных уведомления и автоответы придут, когда вы откроете RealGram, зато батарея расходуется меньше.", "Every account keeps its own connection in the background. For the ones turned off, notifications and auto-replies wait until you open RealGram, and the battery lasts longer."))))
        result.append(rows)
        return result
    }
    return realGramListController(context: context, title: ("Работа в фоне", "Background Work"), hero: ("bolt.fill", RealGramIcons.green, ("Какие аккаунты работают в фоне и как беречь батарею.", "Which accounts work in the background, and how to spare the battery.")), arguments: arguments, sections: sections)
}
