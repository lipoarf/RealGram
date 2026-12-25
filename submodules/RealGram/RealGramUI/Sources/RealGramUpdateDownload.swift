import Foundation
import UIKit
import SwiftSignalKit
import TelegramPresentationData
import RealGramCore
import RealGramInstaller

/// Gets a newer RealGram onto the phone: downloads it and, with the user's certificate, signs it and has iOS install it
/// over this copy. Without a certificate it stops at the file, for the signing app. Main queue only.
final class RealGramUpdateDownload: NSObject, URLSessionDownloadDelegate {
    enum State: Equatable {
        case idle
        case downloading(Int)
        /// The file is here, not signed.
        case ready(URL)
        case signing(Int)
        /// iOS is asking the user.
        case asking
        case sending(Int)
        case closing
        /// The file is here, but RealGram could not install it.
        case notInstalled(URL, String)
        case failed(String)

        /// Whether it goes on by itself.
        var isBusy: Bool {
            switch self {
            case .downloading, .signing, .asking, .sending, .closing:
                return true
            case .idle, .ready, .notInstalled, .failed:
                return false
            }
        }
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
    private var version = ""
    private var presentationData: PresentationData?
    private var installation: RealGramSelfInstall?
    /// iOS left the last request without an answer.
    private var isUnanswered = false

    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("realgram-update", isDirectory: true)

    var stateSignal: Signal<State, NoError> {
        return self.statePromise.get()
    }

    /// The state of version `number`'s update: another version's does not count.
    func state(number: Int) -> State {
        return self.number == number ? self.state : .idle
    }

    /// Files of an update that is over, one way or the other.
    func removeOldFiles() {
        if case .idle = self.state {
            let folder = self.folder
            DispatchQueue.global(qos: .utility).async {
                let _ = try? FileManager.default.removeItem(at: folder)
            }
        }
    }

    // MARK: Downloading

    func start(url: URL, number: Int, version: String, presentationData: PresentationData) {
        if self.state.isBusy {
            return
        }
        if case let .ready(file) = self.state, self.number == number, FileManager.default.fileExists(atPath: file.path) {
            return
        }
        self.number = number
        self.version = version
        self.presentationData = presentationData
        self.state = .downloading(0)
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: .main)
        self.session = session
        session.downloadTask(with: url).resume()
    }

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
        let file = self.folder.appendingPathComponent("RealGram-\(self.version).ipa")
        do {
            let _ = try? FileManager.default.removeItem(at: self.folder)
            try FileManager.default.createDirectory(at: self.folder, withIntermediateDirectories: true)
            try FileManager.default.moveItem(at: location, to: file)
            self.state = .ready(file)
        } catch let error {
            self.state = .failed(error.localizedDescription)
            return
        }
        // iOS asks its question only over an app in use; otherwise the window comes back with the button.
        if RealGramUpdateCertificate.shared.isReady && UIApplication.shared.applicationState == .active {
            self.install()
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        session.finishTasksAndInvalidate()
        self.session = nil
        if let error {
            self.state = .failed(error.localizedDescription)
        }
    }

    // MARK: Installing

    func install() {
        guard case let .ready(file) = self.state, let identity = RealGramUpdateCertificate.shared.identity else {
            return
        }
        self.state = .signing(0)
        let target = self.folder.appendingPathComponent("signed.ipa")
        let title = "RealGram \(self.version)"
        let usesBrowser = self.isUnanswered
        DispatchQueue.global(qos: .userInitiated).async {
            let result: Result<RealGramSelfInstall, RealGramInstallerError>
            do {
                let free = try? FileManager.default.temporaryDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
                // The signed copy, and the app iOS unpacks from it.
                if let free, free < 600 * 1024 * 1024 {
                    throw RealGramInstallerError.notEnoughSpace
                }
                let signer = try RealGramPackageSigner(package: file, installed: RealGramUpdateCertificate.installed, identity: identity)
                try signer.sign(to: target, progress: { value in
                    let percent = Int(value * 100.0)
                    DispatchQueue.main.async {
                        if case .signing = self.state {
                            self.state = .signing(percent)
                        }
                    }
                })
                result = .success(try RealGramSelfInstall(package: target, bundleIdentifier: signer.bundleIdentifier, version: signer.version, title: title, usesBrowser: usesBrowser))
            } catch let error as RealGramInstallerError {
                result = .failure(error)
            } catch let error {
                result = .failure(.signingFailed(error.localizedDescription))
            }
            DispatchQueue.main.async {
                switch result {
                case let .success(installation):
                    self.start(installation, file: file)
                case let .failure(error):
                    self.fail(error, file: file)
                }
            }
        }
    }

    private func start(_ installation: RealGramSelfInstall, file: URL) {
        self.installation = installation
        installation.state = { [weak self] state in
            guard let self else {
                return
            }
            switch state {
            case .preparing, .asking:
                self.state = .asking
            case let .sending(value):
                self.state = .sending(Int(value * 100.0))
            case .closing:
                // The next launch tells by this whether it worked.
                RealGramUpdates.shared.installStarted(number: self.number)
                self.state = .closing
            case .declined, .unanswered:
                self.isUnanswered = state == .unanswered
                self.installation = nil
                self.state = .ready(file)
            case let .failed(error):
                self.fail(error, file: file)
            }
        }
        installation.start()
    }

    private func fail(_ error: RealGramInstallerError, file: URL) {
        self.installation = nil
        guard let presentationData = self.presentationData else {
            self.state = .failed(String(describing: error))
            return
        }
        self.state = .notInstalled(file, realGramInstallerErrorText(presentationData, error))
    }
}
