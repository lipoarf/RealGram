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

/// Downloads a newer RealGram to a file for the signing app. iOS lets no app replace itself, so the last step, signing
/// and installing, is in the app the user installs RealGram with. Main queue only.
final class RealGramUpdateDownload: NSObject, URLSessionDownloadDelegate {
    enum State: Equatable {
        case idle
        case downloading(Int)
        case ready(URL)
        case failed(String)
    }

    static let shared = RealGramUpdateDownload()

    private let statePromise = ValuePromise<State>(.idle, ignoreRepeated: true)
    private(set) var state: State = .idle {
        didSet {
            self.statePromise.set(self.state)
        }
    }
    private var session: URLSession?
    private var number = 0

    var stateSignal: Signal<State, NoError> {
        return self.statePromise.get()
    }

    /// The state of version `number`'s download: another version's does not count.
    func state(number: Int) -> State {
        return self.number == number ? self.state : .idle
    }

    func start(url: URL, number: Int, version: String) {
        if case .downloading = self.state {
            return
        }
        if case let .ready(file) = self.state, self.number == number, FileManager.default.fileExists(atPath: file.path) {
            return
        }
        self.number = number
        self.fileName = "RealGram-\(version).ipa"
        self.state = .downloading(0)
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
        self.session = session
        session.downloadTask(with: url).resume()
    }

    private var fileName = "RealGram.ipa"

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        if totalBytesExpectedToWrite > 0 {
            self.state = .downloading(Int(totalBytesWritten * 100 / totalBytesExpectedToWrite))
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        if let status = (downloadTask.response as? HTTPURLResponse)?.statusCode, status != 200 {
            self.state = .failed("HTTP \(status)")
            return
        }
        // The file goes away when this returns.
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("realgram-update", isDirectory: true)
        let file = folder.appendingPathComponent(self.fileName)
        do {
            let _ = try? FileManager.default.removeItem(at: folder)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: location, to: file)
            self.state = .ready(file)
        } catch let error {
            self.state = .failed(error.localizedDescription)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        self.session = nil
        if let error {
            self.state = .failed(error.localizedDescription)
        }
    }
}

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
            self.showWhatsNew()
            self.showSheetIfNeeded()
            self.check()
        })
    }

    private func opened() {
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
            guard let self, self.sheet == nil, UIApplication.shared.applicationState == .active else {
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

    init(check: @escaping () -> Void, download: @escaping () -> Void, share: @escaping () -> Void, open: @escaping (RealGramRelease) -> Void, setUsesRules: @escaping (Bool) -> Void) {
        self.check = check
        self.download = download
        self.share = share
        self.open = open
        self.setUsesRules = setUsesRules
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
        case .historyHeader, .release:
            return 2
        case .rulesHeader, .usesRules, .rulesFooter:
            return 3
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
        case .historyHeader:
            return 7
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
        case let .newFooter(text), let .checkFooter(text), let .rulesFooter(text):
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
        case let .usesRules(title, value):
            return ItemListSwitchItem(presentationData: presentationData, systemStyle: .glass, title: title, value: value, sectionId: self.section, style: .blocks, updated: { value in
                arguments.setUsesRules(value)
            })
        }
    }
}

private func realGramUpdatesEntries(presentationData: PresentationData, download: RealGramUpdateDownload.State, isChecking: Bool, checkError: String?) -> [RealGramUpdatesEntry] {
    let t: (String, String) -> String = { russian, english in
        return RealGramStrings.t(presentationData, russian, english)
    }
    let updates = RealGramUpdates.shared
    var entries: [RealGramUpdatesEntry] = []
    entries.append(.hero(RealGramHero(picture: .icon("R", RealGramIcons.violet), title: "RealGram \(RealGramRelease.current.version)", text: updates.available.map { t("Вышла версия \($0.release.version)", "Version \($0.release.version) is out") } ?? t("У вас последняя версия", "You have the latest version"))))
    if let available = updates.available {
        entries.append(.newHeader(t("ДОСТУПНО ОБНОВЛЕНИЕ", "UPDATE AVAILABLE")))
        entries.append(.newRelease("RealGram \(available.release.version)", available.release.title, available.release))
        let megabytes = available.size / (1024 * 1024)
        switch download {
        case .idle:
            entries.append(.download(t("Скачать (\(megabytes) МБ)", "Download (\(megabytes) MB)"), true))
        case let .downloading(percent):
            entries.append(.download(t("Скачиваю… \(percent)%", "Downloading… \(percent)%"), false))
        case .ready:
            entries.append(.share(t("Открыть в ESign…", "Open in ESign…")))
        case let .failed(error):
            entries.append(.download(t("Не скачалось: \(error). Ещё раз", "Download failed: \(error). Try again"), true))
        }
        entries.append(.newFooter(t("Когда файл скачается, нажмите «Открыть в ESign», выберите ESign в списке, подпишите и установите поверх: чаты и настройки останутся. Сам себя заменить RealGram не может, этого не разрешает iOS. Не закрывайте приложение, пока идёт загрузка.", "When the file is downloaded, tap Open in ESign, choose ESign in the list, sign and install it over this one: chats and settings stay. RealGram cannot replace itself, iOS does not allow it. Keep the app open while it downloads.")))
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
        if let available = RealGramUpdates.shared.available {
            RealGramUpdateDownload.shared.start(url: available.url, number: available.release.number, version: available.release.version)
        }
    }, share: {
        if case let .ready(file) = RealGramUpdateDownload.shared.state {
            shareImpl?(file)
        }
    }, open: { release in
        pushControllerImpl?(realGramWhatsNewController(context: context, releases: [release]))
    }, setUsesRules: { value in
        RealGramUpdates.shared.usesRemoteRules = value
        checkState.set(RealGramUpdateCheckState())
    })

    let signal = combineLatest(queue: .mainQueue(),
        context.sharedContext.presentationData,
        RealGramUpdateDownload.shared.stateSignal,
        checkState.get()
    )
    |> map { presentationData, download, check -> (ItemListControllerState, (ItemListNodeState, Any)) in
        let controllerState = ItemListControllerState(presentationData: ItemListPresentationData(presentationData), title: .text(RealGramStrings.t(presentationData, "Обновления", "Updates")), leftNavigationButton: nil, rightNavigationButton: nil, backNavigationButton: ItemListBackButton(title: presentationData.strings.Common_Back))
        let listState = ItemListNodeState(presentationData: ItemListPresentationData(presentationData), entries: realGramUpdatesEntries(presentationData: presentationData, download: download, isChecking: check.isChecking, checkError: check.error), style: .blocks, animateChanges: false)
        return (controllerState, (listState, arguments))
    }

    let controller = ItemListController(context: context, state: signal)
    pushControllerImpl = { [weak controller] c in
        controller?.push(c)
    }
    shareImpl = { [weak controller] file in
        if let controller {
            realGramShareUpdate(context: context, file: file, from: controller.view)
        }
    }
    return controller
}
