import Foundation
import UIKit
import Display
import SwiftSignalKit
import TelegramPresentationData
import AccountContext
import RealGramCore
import RealGramIcons

/// A new version over whatever is on screen: what is new in it, and one button that downloads, signs and installs it, or
/// hands the file to the signing app when RealGram has no certificate.
final class RealGramUpdateSheetController: RealGramSheetController {
    private let release: RealGramRelease
    private let url: URL
    private let disposable = MetaDisposable()

    /// The user put it away; true when a download goes on meanwhile.
    var closed: ((Bool) -> Void)?

    init(context: AccountContext, release: RealGramRelease, url: URL, size: Int64) {
        self.release = release
        self.url = url
        let presentationData = context.sharedContext.currentPresentationData.with { $0 }
        let megabytes = size / (1024 * 1024)
        super.init(context: context, content: RealGramSheetContent(
            icon: RealGramIcons.heroIcon("R", colors: RealGramIcons.violet, side: 84.0),
            title: RealGramStrings.t(presentationData, "Вышел RealGram \(release.version)", "RealGram \(release.version) Is Out"),
            subtitle: RealGramStrings.t(presentationData, "У вас \(RealGramRelease.current.version) · \(megabytes) МБ", "You have \(RealGramRelease.current.version) · \(megabytes) MB"),
            items: release.items.map { RealGramSheetContent.Item(icon: $0.icon, title: $0.title, text: $0.text) }
        ))
    }

    required init(coder aDecoder: NSCoder) {
        preconditionFailure()
    }

    deinit {
        self.disposable.dispose()
    }

    override func loadDisplayNode() {
        super.loadDisplayNode()
        self.disposable.set((combineLatest(queue: .mainQueue(), RealGramUpdateDownload.shared.stateSignal, RealGramUpdateCertificate.shared.stateSignal)).startStrict(next: { [weak self] _ in
            self?.updateButtons()
        }))
    }

    override func updateButtons() {
        let later = self.t("Позже", "Later")
        let hide = self.t("Свернуть", "Hide")
        let isReady = RealGramUpdateCertificate.shared.isReady
        switch RealGramUpdateDownload.shared.state(number: self.release.number) {
        case .idle:
            var hint = self.t("Чаты и настройки останутся на месте.", "Your chats and settings stay in place.")
            if RealGramUpdates.shared.failedInstall == self.release.number {
                hint = self.t("В прошлый раз iPhone не поставил обновление. Попробуйте ещё раз, а если не выйдет, откройте файл в ESign: Настройки ▸ RealGram ▸ Обновления.", "Last time the iPhone did not install the update. Try again, and if it does not work, open the file in ESign: Settings ▸ RealGram ▸ Updates.")
            } else if isReady {
                hint = self.t("RealGram сам скачает, подпишет и установит. ", "RealGram will download, sign and install it by itself. ") + hint
            }
            self.show(button: self.t("Обновить", "Update"), later: later, hint: hint)
        case let .downloading(percent):
            self.show(button: self.t("Скачиваю… \(percent)%", "Downloading… \(percent)%"), later: hide, hint: self.t("Окно можно свернуть, но RealGram не закрывайте. Когда скачается, окно появится снова.", "You can hide this window, but keep RealGram open. It comes back when the download is done."), progress: CGFloat(percent) / 100.0)
        case .ready:
            if isReady {
                self.show(button: self.t("Установить", "Install"), later: later, hint: self.t("Скачано. Осталось подписать и установить.", "Downloaded. What is left is to sign and install it."))
            } else {
                self.show(button: self.t("Открыть в ESign", "Open in ESign"), later: later, hint: self.t("Выберите ESign в списке, подпишите и установите поверх этой версии.", "Choose ESign in the list, sign and install it over this version."))
            }
        case let .signing(percent):
            self.show(button: self.t("Подписываю… \(percent)%", "Signing… \(percent)%"), later: hide, hint: self.t("Не закрывайте RealGram.", "Keep RealGram open."), progress: CGFloat(percent) / 100.0)
        case .asking:
            self.show(button: self.t("Жду ответа…", "Waiting…"), later: hide, hint: self.t("Нажмите «Установить» в вопросе iPhone.", "Tap Install when the iPhone asks."))
        case let .sending(percent):
            self.show(button: self.t("Устанавливаю… \(percent)%", "Installing… \(percent)%"), later: hide, hint: self.t("RealGram скоро закроется сам. Откройте его через минуту.", "RealGram will close by itself soon. Open it in a minute."), progress: CGFloat(percent) / 100.0)
        case .closing:
            self.show(button: self.t("Закрываюсь…", "Closing…"), later: nil, hint: self.t("Откройте RealGram через минуту: он уже будет новым.", "Open RealGram in a minute: it will be the new one."))
        case let .notInstalled(_, error):
            self.show(button: self.t("Открыть в ESign", "Open in ESign"), later: later, hint: error + self.t(" Скачанный файл можно поставить через ESign.", " The downloaded file can be installed with ESign."))
        case let .failed(error):
            self.show(button: self.t("Скачать ещё раз", "Download Again"), later: later, hint: self.t("Не скачалось: ", "Download failed: ") + error)
        }
    }

    override func buttonPressed() {
        realGramProceedWithUpdate(context: self.context, release: self.release, url: self.url, from: self.displayNode.view)
    }

    override func didClose() {
        var isDownloading = false
        if case .downloading = RealGramUpdateDownload.shared.state(number: self.release.number) {
            isDownloading = true
        }
        self.closed?(isDownloading)
    }
}

/// The next step of an update, whatever it is now. Without a certificate asks for one before anything else.
func realGramProceedWithUpdate(context: AccountContext, release: RealGramRelease, url: URL, from view: UIView) {
    let download = RealGramUpdateDownload.shared
    switch download.state(number: release.number) {
    case .idle, .failed:
        let start = {
            download.start(url: url, number: release.number, version: release.version, presentationData: context.sharedContext.currentPresentationData.with { $0 })
        }
        RealGramUpdateCertificate.shared.load(completion: { state in
            guard case .missing = state else {
                start()
                return
            }
            let controller = RealGramCertificateSheetController(context: context, purpose: .update)
            controller.completion = { _ in
                start()
            }
            context.sharedContext.presentGlobalController(controller, nil)
        })
    case let .ready(file):
        if RealGramUpdateCertificate.shared.isReady {
            download.install()
        } else {
            realGramShareUpdate(context: context, file: file, from: view)
        }
    case let .notInstalled(file, _):
        realGramShareUpdate(context: context, file: file, from: view)
    case .downloading, .signing, .asking, .sending, .closing:
        break
    }
}

/// Hands the downloaded file to the signing app.
func realGramShareUpdate(context: AccountContext, file: URL, from view: UIView) {
    let activity = UIActivityViewController(activityItems: [file], applicationActivities: nil)
    if let popover = activity.popoverPresentationController {
        popover.sourceView = view
        popover.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1.0, height: 1.0)
        popover.permittedArrowDirections = []
    }
    context.sharedContext.applicationBindings.presentNativeController(activity)
}
