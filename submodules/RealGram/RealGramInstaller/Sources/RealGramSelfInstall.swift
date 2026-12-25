#if canImport(UIKit)
import Foundation
import UIKit

/// Replaces the running app with a signed ipa of its new version. iOS asks the user, reads the file from this app and then
/// waits for the app to be gone, so it leaves by itself once the file is read. Main queue only.
public final class RealGramSelfInstall {
    public enum State: Equatable {
        case preparing
        /// iOS is asking whether to install.
        case asking
        case sending(Double)
        /// The app is about to close.
        case closing
        /// The user said no, or iOS showed nothing.
        case declined
        case failed(RealGramInstallerError)
    }

    public var state: ((State) -> Void)?
    public var log: ((String) -> Void)?

    private let server: RealGramInstallServer
    private let bundleIdentifier: String
    private let version: String
    private let title: String
    private var observers: [NSObjectProtocol] = []
    private var backgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var hasAsked = false
    private var isRequested = false
    private var usesBrowser = false

    public init(package: URL, bundleIdentifier: String, version: String, title: String) throws {
        self.server = try RealGramInstallServer(file: package)
        self.bundleIdentifier = bundleIdentifier
        self.version = version
        self.title = title
    }

    deinit {
        self.stop()
    }

    public func start() {
        self.state?(.preparing)
        self.server.event = { [weak self] event in
            self?.handle(event)
        }
        self.server.start(completion: { [weak self] result in
            guard let self else {
                return
            }
            if case let .failure(error) = result {
                self.fail(error)
                return
            }
            self.log?("сервер запущен")
            RealGramInstallManifest.link(bundleIdentifier: self.bundleIdentifier, version: self.version, title: self.title, completion: { [weak self] result in
                guard let self else {
                    return
                }
                switch result {
                case let .success(value):
                    self.log?("описание установки: \(value.source)")
                    self.server.installLink = value.link
                    self.ask(value.link)
                case let .failure(error):
                    self.fail(error)
                }
            })
        })
    }

    public func stop() {
        self.server.stop()
        for observer in self.observers {
            NotificationCenter.default.removeObserver(observer)
        }
        self.observers = []
        if self.backgroundTask != .invalid {
            UIApplication.shared.endBackgroundTask(self.backgroundTask)
            self.backgroundTask = .invalid
        }
    }

    private func fail(_ error: RealGramInstallerError) {
        self.log?("ошибка: \(error)")
        self.stop()
        self.state?(.failed(error))
    }

    private func ask(_ link: URL) {
        self.backgroundTask = UIApplication.shared.beginBackgroundTask(withName: "realgram.install", expirationHandler: { [weak self] in
            guard let self, self.backgroundTask != .invalid else {
                return
            }
            self.log?("iOS больше не даёт работать в фоне")
            UIApplication.shared.endBackgroundTask(self.backgroundTask)
            self.backgroundTask = .invalid
        })
        // iOS's question takes the app's focus; getting it back with nothing asked of the server means "no".
        self.observers.append(NotificationCenter.default.addObserver(forName: UIApplication.willResignActiveNotification, object: nil, queue: .main, using: { [weak self] _ in
            self?.log?("вопрос iOS на экране")
            self?.hasAsked = true
        }))
        self.observers.append(NotificationCenter.default.addObserver(forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main, using: { [weak self] _ in
            self?.log?("приложение снова активно")
            self?.checkDeclined()
        }))
        self.state?(.asking)
        UIApplication.shared.open(link, options: [:], completionHandler: { [weak self] isOpened in
            self?.log?(isOpened ? "запрос на установку отправлен" : "iOS не приняла запрос на установку")
            if !isOpened {
                self?.askInBrowser()
            }
        })
        DispatchQueue.main.asyncAfter(deadline: .now() + 12.0, execute: { [weak self] in
            guard let self, !self.hasAsked, !self.isRequested else {
                return
            }
            self.askInBrowser()
        })
    }

    /// Some versions of iOS take such a link only from a browser.
    private func askInBrowser() {
        guard !self.usesBrowser, let page = URL(string: "http://127.0.0.1:\(RealGramInstallServer.port)/install") else {
            return
        }
        self.usesBrowser = true
        self.log?("пробую через браузер")
        UIApplication.shared.open(page, options: [:], completionHandler: nil)
    }

    private func checkDeclined() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 15.0, execute: { [weak self] in
            guard let self, !self.isRequested, !self.observers.isEmpty else {
                return
            }
            self.log?("iOS не попросила файл")
            self.stop()
            self.state?(.declined)
        })
    }

    private func handle(_ event: RealGramInstallServer.Event) {
        switch event {
        case let .requested(request):
            self.log?("iOS: \(request)")
            if request.contains("/app.ipa") {
                self.isRequested = true
            }
        case let .progress(value):
            self.state?(.sending(value))
        case .delivered:
            self.log?("файл передан целиком")
            self.state?(.closing)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: { [weak self] in
                self?.leave()
            })
        }
    }

    /// Goes to the home screen, then ends: iOS keeps the new version waiting for as long as the old one runs.
    private func leave() {
        self.log?("закрываюсь")
        UIControl().sendAction(#selector(URLSessionTask.suspend), to: UIApplication.shared, for: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: {
            exit(0)
        })
    }
}
#endif
