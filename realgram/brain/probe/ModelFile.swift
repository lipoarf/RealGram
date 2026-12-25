import CryptoKit
import Foundation

/// The model's file: downloaded once, going on while the app is in the background, and checked before use.
final class ModelFile: NSObject, URLSessionDownloadDelegate {
    enum State {
        case missing(String?)
        case loading(Double)
        case checking
        case ready
    }

    // The same file as in model.sh.
    static let address = URL(string: "https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/c6a1202a829ddd234650c1adaebfa7215c935c8b/gemma-4-E2B-it.litertlm")!
    static let checksum = "3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415"
    static let size: Int64 = 2_481_831_936

    static let shared = ModelFile()
    static let url = folder(.applicationSupportDirectory).appendingPathComponent("model.litertlm")

    /// Main queue, like everything here.
    var changed: ((State) -> Void)?
    var backgroundCompletion: (() -> Void)?
    private(set) var state: State = .missing(nil) {
        didSet {
            self.changed?(self.state)
        }
    }

    private let resumeFile = folder(.cachesDirectory).appendingPathComponent("resume.data")
    private let unchecked = folder(.cachesDirectory).appendingPathComponent("unchecked.litertlm")
    private var arrived = false
    private var isChecking = false
    private lazy var session: URLSession = {
        let configuration = URLSessionConfiguration.background(withIdentifier: "model")
        configuration.isDiscretionary = false
        configuration.sessionSendsLaunchEvents = true
        return URLSession(configuration: configuration, delegate: self, delegateQueue: .main)
    }()

    /// Finds the file, or a download that went on without the app.
    func restore() {
        if FileManager.default.fileExists(atPath: ModelFile.url.path) {
            self.state = .ready
            return
        }
        if FileManager.default.fileExists(atPath: self.unchecked.path) {
            // Closed while checking it.
            self.check()
            return
        }
        self.session.getAllTasks(completionHandler: { tasks in
            let isLoading = tasks.contains(where: { $0.state == .running })
            DispatchQueue.main.async {
                if isLoading, case .missing = self.state {
                    self.state = .loading(0.0)
                }
            }
        })
    }

    func download() {
        guard case .missing = self.state else {
            return
        }
        let values = try? ModelFile.url.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let free = values?.volumeAvailableCapacityForImportantUsage, free < ModelFile.size + 1_500_000_000 {
            self.state = .missing("Нужно 4 ГБ свободного места, сейчас есть \(free / 1_000_000_000) ГБ.")
            return
        }
        let task: URLSessionDownloadTask
        if let data = try? Data(contentsOf: self.resumeFile) {
            try? FileManager.default.removeItem(at: self.resumeFile)
            task = self.session.downloadTask(withResumeData: data)
        } else {
            task = self.session.downloadTask(with: ModelFile.address)
        }
        self.arrived = false
        self.state = .loading(0.0)
        task.resume()
        Journal.shared.add("скачиваю модель")
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        self.state = .loading(min(1.0, Double(totalBytesWritten) / Double(ModelFile.size)))
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 || status == 206 else {
            self.fail("Сервер ответил \(status).")
            return
        }
        // The file is gone as soon as this returns, so it is moved first and checked after.
        try? FileManager.default.removeItem(at: self.unchecked)
        do {
            try FileManager.default.moveItem(at: location, to: self.unchecked)
        } catch let error {
            self.fail("\(error.localizedDescription)")
            return
        }
        self.check()
    }

    private func check() {
        guard !self.isChecking else {
            return
        }
        self.isChecking = true
        self.arrived = true
        self.state = .checking
        let unchecked = self.unchecked
        DispatchQueue.global(qos: .userInitiated).async {
            let isRight = ModelFile.checksum(of: unchecked) == ModelFile.checksum
            DispatchQueue.main.async {
                self.isChecking = false
                self.accept(unchecked, isRight: isRight)
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error, !self.arrived else {
            return
        }
        if let data = (error as NSError).userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
            try? data.write(to: self.resumeFile)
        }
        self.fail(error.localizedDescription)
    }

    func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        self.backgroundCompletion?()
        self.backgroundCompletion = nil
    }

    private func accept(_ file: URL, isRight: Bool) {
        guard isRight else {
            try? FileManager.default.removeItem(at: file)
            self.fail("Файл пришёл с ошибкой, скачайте ещё раз.")
            return
        }
        do {
            var target = ModelFile.url
            try FileManager.default.moveItem(at: file, to: target)
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try target.setResourceValues(values)
        } catch let error {
            self.fail(error.localizedDescription)
            return
        }
        Journal.shared.add("модель скачана и проверена")
        self.state = .ready
    }

    private func fail(_ reason: String) {
        self.arrived = true
        Journal.shared.add("модель не скачалась: \(reason)")
        self.state = .missing(reason)
    }

    static func checksum(of file: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: file) else {
            return nil
        }
        defer {
            try? handle.close()
        }
        var hash = SHA256()
        var isDone = false
        while !isDone {
            autoreleasepool {
                if let data = try? handle.read(upToCount: 4 << 20), !data.isEmpty {
                    hash.update(data: data)
                } else {
                    isDone = true
                }
            }
        }
        return hash.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
