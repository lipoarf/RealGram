import Foundation

/// What happened, on the screen and in a file: written at once, since iOS may close the app at any moment.
final class Journal: @unchecked Sendable {
    static let shared = Journal()
    /// Main queue.
    var changed: ((String) -> Void)?

    private let lock = NSLock()
    private let file = folder(.documentDirectory).appendingPathComponent("journal.txt")
    private let stepFile = folder(.documentDirectory).appendingPathComponent("step.txt")
    private let echoes = ProcessInfo.processInfo.environment["PROBE_CHECK"] != nil
    private var lines: String

    private init() {
        self.lines = (try? String(contentsOf: self.file, encoding: .utf8)) ?? ""
    }

    var text: String {
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        return self.lines
    }

    func add(_ line: String) {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        self.lock.lock()
        self.lines += formatter.string(from: Date()) + "  " + line + "\n"
        let text = self.lines
        try? text.write(to: self.file, atomically: true, encoding: .utf8)
        self.lock.unlock()
        if self.echoes {
            print(line)
            fflush(stdout)
        }
        DispatchQueue.main.async {
            self.changed?(text)
        }
    }

    /// What is being done now; still there at the next launch if the app was closed in the middle of it.
    var step: String? {
        get {
            return try? String(contentsOf: self.stepFile, encoding: .utf8)
        }
        set {
            if let newValue {
                try? newValue.write(to: self.stepFile, atomically: true, encoding: .utf8)
            } else {
                try? FileManager.default.removeItem(at: self.stepFile)
            }
        }
    }
}

func folder(_ directory: FileManager.SearchPathDirectory) -> URL {
    let url = FileManager.default.urls(for: directory, in: .userDomainMask)[0]
    try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}
