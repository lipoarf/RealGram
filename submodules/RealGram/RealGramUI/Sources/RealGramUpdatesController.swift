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

/// Looks for a new version at launch, whenever RealGram is opened and every few hours. A newer one comes up as a sheet
/// over the screen, or as a notification in the background; the channel autopilot hears of it too. After an update shows
/// what is new. Main queue only.
public final class RealGramUpdateManager {
    public static let shared = RealGramUpdateManager()

    /// Opening RealGram asks the internet again no sooner than this.
    private static let checkInterval: Double = 10.0 * 60.0
    /// "Later" keeps the sheet away for this long.
    private static let laterInterval: Double = 24.0 * 60.0 * 60.0

    private weak var context: AccountContext?
    private var present: ((ViewController) -> Void)?
    private var timer: SwiftSignalKit.Timer?
    private weak var sheet: RealGramUpdateSheetController?
    private weak var certificateSheet: RealGramCertificateSheetController?
    private let unlockDisposable = MetaDisposable()
    private let downloadDisposable = MetaDisposable()

    private init() {
    }

    /// `present` shows a page over the app's main screen.
    public func start(context: AccountContext, present: @escaping (ViewController) -> Void) {
        self.context = context
        self.present = present
        if self.timer == nil {
            let timer = SwiftSignalKit.Timer(timeout: 3.0 * 60.0 * 60.0, repeat: true, completion: { [weak self] in
                self?.check()
            }, queue: Queue.mainQueue())
            self.timer = timer
            timer.start()
            // The timer sleeps with the app, so coming back is the moment to look.
            NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main, using: { [weak self] _ in
                self?.opened()
            })
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0, execute: { [weak self] in
            guard let self else {
                return
            }
            RealGramUpdateDownload.shared.removeOldFiles()
            self.showWhatsNew()
            RealGramUpdateCertificate.shared.load(completion: { [weak self] _ in
                guard let self else {
                    return
                }
                self.askForCertificateIfNeeded()
                self.showSheetIfNeeded()
                self.check()
            })
        })
    }

    private func opened() {
        // A new day while RealGram stayed open is a new «opened today» for the counters.
        RealGramUsage.shared.report()
        self.askForCertificateIfNeeded()
        self.showSheetIfNeeded()
        if let checkedAt = RealGramUpdates.shared.checkedAt, abs(checkedAt.timeIntervalSinceNow) < RealGramUpdateManager.checkInterval {
            return
        }
        self.check()
    }

    private func showWhatsNew() {
        guard let context = self.context else {
            return
        }
        let seen = RealGramUpdates.shared.seenRelease
        let current = RealGramRelease.current
        if current.number <= seen || UIApplication.shared.applicationState != .active {
            return
        }
        RealGramUpdates.shared.seenRelease = current.number
        // The first time only this version; after that everything since the last one seen.
        let releases = RealGramRelease.embedded.filter { $0.number > (seen == 0 ? current.number - 1 : seen) }
        self.present?(realGramWhatsNewController(context: context, releases: releases))
    }

    private func check() {
        RealGramUpdates.shared.check(completion: { [weak self] result in
            guard let self, case .success = result, let context = self.context else {
                return
            }
            RealGramChannelAutopilot.shared.releasesUpdated()
            guard let available = RealGramUpdates.shared.available else {
                return
            }
            if UIApplication.shared.applicationState == .active {
                self.showSheetIfNeeded()
            } else if available.release.number > RealGramUpdates.shared.announcedRelease {
                RealGramUpdates.shared.announcedRelease = available.release.number
                let presentationData = context.sharedContext.currentPresentationData.with { $0 }
                RealGramLocalNotifications.postNotice(context: context, peerId: context.account.peerId, title: RealGramStrings.t(presentationData, "Вышел RealGram \(available.release.version)", "RealGram \(available.release.version) is out"), body: available.release.title + RealGramStrings.t(presentationData, ". Откройте RealGram, чтобы обновиться.", ". Open RealGram to update."))
            }
        })
    }

    /// Right after RealGram is installed, not when an update is already waiting. Once for each certificate it is signed
    /// with.
    private func askForCertificateIfNeeded() {
        let certificate = RealGramUpdateCertificate.shared
        guard let context = self.context, case .missing = certificate.state, RealGramUpdates.shared.available == nil, RealGramUpdates.shared.askedCertificate != certificate.installedKey else {
            return
        }
        self.unlockDisposable.set((context.sharedContext.appLockContext.isPasscodeLocked
        |> filter { !$0 }
        |> take(1)
        |> deliverOnMainQueue).startStrict(next: { [weak self] _ in
            guard let self, self.certificateSheet == nil, self.sheet == nil, UIApplication.shared.applicationState == .active else {
                return
            }
            let sheet = RealGramCertificateSheetController(context: context, purpose: .launch)
            sheet.completion = { [weak self] _ in
                RealGramUpdates.shared.askedCertificate = certificate.installedKey
                self?.showSheetIfNeeded()
            }
            self.certificateSheet = sheet
            context.sharedContext.presentGlobalController(sheet, nil)
        }))
    }

    /// Shows the sheet for a version the user has not put off, once a passcode lock is open.
    private func showSheetIfNeeded(isDownloaded: Bool = false) {
        guard let context = self.context, let available = RealGramUpdates.shared.available else {
            return
        }
        if !isDownloaded && RealGramUpdates.shared.isPostponed(number: available.release.number, for: RealGramUpdateManager.laterInterval) {
            return
        }
        self.unlockDisposable.set((context.sharedContext.appLockContext.isPasscodeLocked
        |> filter { !$0 }
        |> take(1)
        |> deliverOnMainQueue).startStrict(next: { [weak self] _ in
            guard let self, self.sheet == nil, self.certificateSheet == nil, UIApplication.shared.applicationState == .active else {
                return
            }
            let sheet = RealGramUpdateSheetController(context: context, release: available.release, url: available.url, size: available.size)
            sheet.closed = { [weak self] isDownloading in
                RealGramUpdates.shared.postpone(number: available.release.number)
                if isDownloading {
                    self?.showWhenDownloaded()
                }
            }
            self.sheet = sheet
            context.sharedContext.presentGlobalController(sheet, nil)
        }))
    }

    private func showWhenDownloaded() {
        self.downloadDisposable.set((RealGramUpdateDownload.shared.stateSignal
        |> filter { state in
            if case .downloading = state {
                return false
            }
            return true
        }
        |> take(1)
        |> deliverOnMainQueue).startStrict(next: { [weak self] _ in
            self?.showSheetIfNeeded(isDownloaded: true)
        }))
    }
}

private final class RealGramUpdatesArguments {
    let check: () -> Void
    let download: () -> Void
    let share: () -> Void
    let open: (RealGramRelease) -> Void
    let setUsesRules: (Bool) -> Void
    let certificate: () -> Void

    init(check: @escaping () -> Void, download: @escaping () -> Void, share: @escaping () -> Void, open: @escaping (RealGramRelease) -> Void, setUsesRules: @escaping (Bool) -> Void, certificate: @escaping () -> Void) {
        self.check = check
        self.download = download
        self.share = share
        self.open = open
        self.setUsesRules = setUsesRules
        self.certificate = certificate
    }
}

private enum RealGramUpdatesEntry: ItemListNodeEntry {
    case hero(RealGramHero)
    case newHeader(String)
    case newRelease(String, String, RealGramRelease)
    case download(String, Bool)
    case share(String)
    case newFooter(String)
    case check(String, Bool)
    case checkFooter(String)
    case certificate(String, String)
    case certificateFooter(String)
    case historyHeader(String)
    case release(Int32, String, String, RealGramRelease)
    case rulesHeader(String)
    case usesRules(String, Bool)
    case rulesFooter(String)

    var section: ItemListSectionId {
        switch self {
        case .hero, .newHeader, .newRelease, .download, .share, .newFooter:
            return 0
        case .check, .checkFooter:
            return 1
        case .certificate, .certificateFooter:
            return 2
        case .historyHeader, .release:
            return 3
        case .rulesHeader, .usesRules, .rulesFooter:
            return 4
        }
    }

    var stableId: Int32 {
        switch self {
        case .hero:
            return -1
        case .newHeader:
            return 0
        case .newRelease:
            return 1
        case .download:
            return 2
        case .share:
            return 3
        case .newFooter:
            return 4
        case .check:
            return 5
        case .checkFooter:
            return 6
        case .certificate:
            return 7
        case .certificateFooter:
            return 8
        case .historyHeader:
            return 9
        case let .release(index, _, _, _):
            return 100 + index
        case .rulesHeader:
            return 10000
        case .usesRules:
            return 10001
        case .rulesFooter:
            return 10002
        }
    }

    static func <(lhs: RealGramUpdatesEntry, rhs: RealGramUpdatesEntry) -> Bool {
        return lhs.stableId < rhs.stableId
    }

    func item(presentationData: ItemListPresentationData, arguments: Any) -> ListViewItem {
        let arguments = arguments as! RealGramUpdatesArguments
        switch self {
        case let .hero(hero):
            return RealGramHeroItem(presentationData: presentationData, context: nil, hero: hero, sectionId: self.section)
        case let .newHeader(text), let .historyHeader(text), let .rulesHeader(text):
            return ItemListSectionHeaderItem(presentationData: presentationData, text: text, sectionId: self.section)
        case let .newFooter(text), let .checkFooter(text), let .certificateFooter(text), let .rulesFooter(text):
            return ItemListTextItem(presentationData: presentationData, text: .plain(text), sectionId: self.section)
        case let .newRelease(title, label, release), let .release(_, title, label, release):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.open(release)
            })
        case let .download(title, enabled):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: enabled ? .generic : .disabled, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                if enabled {
                    arguments.download()
                }
            })
        case let .share(title):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: .generic, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                arguments.share()
            })
        case let .check(title, enabled):
            return ItemListActionItem(presentationData: presentationData, systemStyle: .glass, title: title, kind: enabled ? .generic : .disabled, alignment: .natural, sectionId: self.section, style: .blocks, action: {
                if enabled {
                    arguments.check()
                }
            })
        case let .certificate(title, label):
            return ItemListDisclosureItem(presentationData: presentationData, systemStyle: .glass, title: title, label: label, sectionId: self.section, style: .blocks, action: {
                arguments.certificate()
            })
        case let .usesRules(title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.setUsesRules(value)
            })
        }
    }
}

private func realGramUpdatesEntries(presentationData: PresentationData, download: RealGramUpdateDownload.State, certificate: RealGramUpdateCertificate.State, isChecking: Bool, checkError: String?) -> [RealGramUpdatesEntry] {
    let t: (String, String) -> String = { russian, english in
        return RealGramStrings.t(presentationData, russian, english)
    }
    let updates = RealGramUpdates.shared
    var isReady = false
    if case .ready = certificate {
        isReady = true
    }
    var entries: [RealGramUpdatesEntry] = []
    entries.append(.hero(RealGramHero(picture: .icon("R", RealGramIcons.violet), title: "RealGram \(RealGramRelease.current.version)", text: updates.available.map { t("Вышла версия \($0.release.version)", "Version \($0.release.version) is out") } ?? t("У вас последняя версия", "You have the latest version"))))
    if let available = updates.available {
        entries.append(.newHeader(t("ДОСТУПНО ОБНОВЛЕНИЕ", "UPDATE AVAILABLE")))
        entries.append(.newRelease("RealGram \(available.release.version)", available.release.title, available.release))
        let megabytes = available.size / (1024 * 1024)
        var installError = ""
        switch download {
        case .idle:
            entries.append(.download(isReady ? t("Обновить (\(megabytes) МБ)", "Update (\(megabytes) MB)") : t("Скачать (\(megabytes) МБ)", "Download (\(megabytes) MB)"), true))
        case let .downloading(percent):
            entries.append(.download(t("Скачиваю… \(percent)%", "Downloading… \(percent)%"), false))
        case .ready:
            if isReady {
                entries.append(.download(t("Установить", "Install"), true))
            }
            entries.append(.share(t("Открыть в ESign…", "Open in ESign…")))
        case let .signing(percent):
            entries.append(.download(t("Подписываю… \(percent)%", "Signing… \(percent)%"), false))
        case .asking:
            entries.append(.download(t("Нажмите «Установить» в вопросе iPhone", "Tap Install when the iPhone asks"), false))
        case let .sending(percent):
            entries.append(.download(t("Устанавливаю… \(percent)%", "Installing… \(percent)%"), false))
        case .closing:
            entries.append(.download(t("Закрываюсь…", "Closing…"), false))
        case let .notInstalled(_, error):
            entries.append(.share(t("Открыть в ESign…", "Open in ESign…")))
            installError = error + " "
        case let .failed(error):
            entries.append(.download(t("Не скачалось: \(error). Ещё раз", "Download failed: \(error). Try again"), true))
        }
        if isReady && installError.isEmpty {
            entries.append(.newFooter(t("RealGram скачает новую версию, подпишет её вашим сертификатом и попросит iPhone установить. Потом закроется сам: откройте его через минуту. Чаты и настройки останутся.", "RealGram downloads the new version, signs it with your certificate and asks the iPhone to install it. Then it closes by itself: open it in a minute. Chats and settings stay.")))
        } else {
            entries.append(.newFooter(installError + t("Когда файл скачается, нажмите «Открыть в ESign», выберите ESign в списке, подпишите и установите поверх: чаты и настройки останутся. Не закрывайте приложение, пока идёт загрузка.", "When the file is downloaded, tap Open in ESign, choose ESign in the list, sign and install it over this one: chats and settings stay. Keep the app open while it downloads.")))
        }
    }

    entries.append(.check(isChecking ? t("Проверяю…", "Checking…") : t("Проверить обновления", "Check for Updates"), !isChecking))
    var footer = t("У вас RealGram \(RealGramRelease.current.version).", "You have RealGram \(RealGramRelease.current.version).")
    if let checkError {
        footer += " " + checkError
    } else if let checkedAt = updates.checkedAt {
        if updates.available == nil {
            footer += t(" Это последняя версия.", " This is the latest version.")
        }
        footer += t(" Проверено: ", " Checked: ") + RealGramAutopilotFormat.date(Int32(checkedAt.timeIntervalSince1970)) + "."
    }
    entries.append(.checkFooter(footer))

    switch certificate {
    case .unknown, .unavailable:
        break
    case .missing:
        entries.append(.certificate(t("Сертификат", "Certificate"), t("Не выбран", "Not Chosen")))
        entries.append(.certificateFooter(t("Выберите свой .p12 один раз, и RealGram будет обновляться сам, без ESign.", "Choose your .p12 once, and RealGram will update by itself, without ESign.")))
    case let .ready(name):
        entries.append(.certificate(t("Сертификат", "Certificate"), t("Выбран", "Chosen")))
        entries.append(.certificateFooter(t("\(name). Хранится только на этом iPhone.", "\(name). It is kept on this iPhone only.")))
    }

    entries.append(.historyHeader(t("ЧТО НОВОГО", "WHAT'S NEW")))
    for (index, release) in RealGramRelease.embedded.enumerated() {
        entries.append(.release(Int32(index), "RealGram \(release.version)", release.title, release))
    }

    if !updates.remoteRules.isEmpty {
        entries.append(.rulesHeader(t("ПРАВИЛА ИИ ИЗ ИНТЕРНЕТА", "AI RULES FROM THE INTERNET")))
        entries.append(.usesRules(t("Использовать", "Use Them"), updates.usesRemoteRules))
        entries.append(.rulesFooter(t("Улучшения для ИИ, которые приходят без переустановки. Сейчас:\n", "Improvements for the AI that come without reinstalling. Now:\n") + updates.remoteRules))
    }
    return entries
}

/// Whether a check is under way, and what went wrong with the last one.
private struct RealGramUpdateCheckState: Equatable {
    var isChecking = false
    var error: String?
}

/// Settings ▸ RealGram ▸ Updates.
public func realGramUpdatesController(context: AccountContext) -> ViewController {
    var pushControllerImpl: ((ViewController) -> Void)?
    var shareImpl: ((URL) -> Void)?
    var proceedImpl: (() -> Void)?
    var presentImpl: ((ViewController) -> Void)?
    let checkState = ValuePromise<RealGramUpdateCheckState>(RealGramUpdateCheckState(), ignoreRepeated: false)

    let arguments = RealGramUpdatesArguments(check: {
        checkState.set(RealGramUpdateCheckState(isChecking: true))
        RealGramUpdates.shared.check(completion: { result in
            let presentationData = context.sharedContext.currentPresentationData.with { $0 }
            switch result {
            case .success:
                RealGramChannelAutopilot.shared.releasesUpdated()
                checkState.set(RealGramUpdateCheckState())
            case .failure(.unavailable):
                checkState.set(RealGramUpdateCheckState(error: RealGramStrings.t(presentationData, "Список версий пока не опубликован.", "The list of versions is not published yet.")))
            case let .failure(.network(error)):
                checkState.set(RealGramUpdateCheckState(error: RealGramStrings.t(presentationData, "Не удалось проверить: ", "Could not check: ") + error))
            }
        })
    }, download: {
        proceedImpl?()
    }, share: {
        switch RealGramUpdateDownload.shared.state {
        case let .ready(file), let .notInstalled(file, _):
            shareImpl?(file)
        default:
            break
        }
    }, open: { release in
        pushControllerImpl?(realGramWhatsNewController(context: context, releases: [release]))
    }, setUsesRules: { value in
        RealGramUpdates.shared.usesRemoteRules = value
        checkState.set(RealGramUpdateCheckState())
    }, certificate: {
        let choose = {
            context.sharedContext.presentGlobalController(RealGramCertificateSheetController(context: context, purpose: .settings), nil)
        }
        guard RealGramUpdateCertificate.shared.isReady else {
            choose()
            return
        }
        presentImpl?(realGramActionSheet(presentationData: context.sharedContext.currentPresentationData.with { $0 }, title: nil, actions: [
            (realGramText(context, "Выбрать другой", "Choose Another"), false, choose),
            (realGramText(context, "Удалить с iPhone", "Remove from iPhone"), true, {
                RealGramUpdateCertificate.shared.remove()
            })
        ]))
    })

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        RealGramUpdateDownload.shared.stateSignal,
        RealGramUpdateCertificate.shared.stateSignal,
        checkState.get()
    )
    |> map { presentationData, download, certificate, check -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(RealGramStrings.t(presentationData, "Обновления", "Updates")), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: realGramUpdatesEntries(presentationData: presentationData, download: download, certificate: certificate, isChecking: check.isChecking, checkError: check.error), style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushControllerImpl = { [weak controller] c in
        controller?.push(c)
    }
    presentImpl = { [weak controller] c in
        controller?.present(c, in: .window(.root))
    }
    proceedImpl = { [weak controller] in
        if let controller, let available = RealGramUpdates.shared.available {
            realGramProceedWithUpdate(context: context, release: available.release, url: available.url, from: controller.view)
        }
    }
    shareImpl = { [weak controller] file in
        if let controller {
            realGramShareUpdate(context: context, file: file, from: controller.view)
        }
    }
    return controller
}
