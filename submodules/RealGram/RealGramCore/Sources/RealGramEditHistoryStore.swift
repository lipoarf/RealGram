import Foundation

public struct RealGramEditVersion: Equatable {
    public let date: Int32
    public let text: String

    public init(date: Int32, text: String) {
        self.date = date
        self.text = text
    }
}

/// Earlier texts of edited messages: one JSON-lines file per message (`<peerKey>/<namespace>_<messageId>.jsonl`),
/// appended to, so an edit reads and writes only its own message's few lines.
/// Plain files, not SQLite: the app links SQLCipher, which exports the same sqlite3 symbols as the system library.
public final class RealGramEditHistoryStore: @unchecked Sendable {
    private struct Entry: Codable {
        let date: Int32
        let text: String
    }

    /// A message edited more often (a bot streaming its answer) keeps only its newest versions.
    public static let maxVersionsPerMessage = 50

    private static let sharedLock = NSLock()
    nonisolated(unsafe) private static var sharedStores: [String: RealGramEditHistoryStore] = [:]

    /// The store of an account, under `<containerPath>/realgram/edits`.
    public static func shared(containerPath: String) -> RealGramEditHistoryStore? {
        let path = containerPath + "/realgram/edits"
        sharedLock.lock()
        defer { sharedLock.unlock() }
        if let store = sharedStores[path] {
            return store
        }
        guard let store = try? RealGramEditHistoryStore(path: path) else {
            return nil
        }
        sharedStores[path] = store
        return store
    }

    private let path: String
    private let lock = NSLock()

    public init(path: String) throws {
        self.path = path
        try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true, attributes: nil)
    }

    public func record(peerKey: Int64, namespace: Int32, messageId: Int32, date: Int32, text: String) {
        self.lock.lock()
        defer { self.lock.unlock() }
        let filePath = self.filePath(peerKey: peerKey, namespace: namespace, messageId: messageId)
        var entries = self.entries(filePath: filePath)
        if let last = entries.max(by: { $0.date < $1.date }), last.text == text {
            return
        }
        guard var line = try? JSONEncoder().encode(Entry(date: date, text: text)) else {
            return
        }
        line.append(0x0A)
        if entries.count >= RealGramEditHistoryStore.maxVersionsPerMessage {
            entries.append(Entry(date: date, text: text))
            entries.sort(by: { $0.date < $1.date })
            let encoder = JSONEncoder()
            var contents = Data()
            for entry in entries.suffix(RealGramEditHistoryStore.maxVersionsPerMessage) {
                if let data = try? encoder.encode(entry) {
                    contents.append(data)
                    contents.append(0x0A)
                }
            }
            try? contents.write(to: URL(fileURLWithPath: filePath), options: .atomic)
            return
        }
        if let handle = FileHandle(forWritingAtPath: filePath) {
            handle.seekToEndOfFile()
            handle.write(line)
            handle.closeFile()
        } else {
            try? FileManager.default.createDirectory(atPath: self.peerPath(peerKey: peerKey), withIntermediateDirectories: true, attributes: nil)
            try? line.write(to: URL(fileURLWithPath: filePath), options: .atomic)
        }
    }

    /// Oldest first.
    public func versions(peerKey: Int64, namespace: Int32, messageId: Int32) -> [RealGramEditVersion] {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.entries(filePath: self.filePath(peerKey: peerKey, namespace: namespace, messageId: messageId))
            .sorted(by: { $0.date < $1.date })
            .map { RealGramEditVersion(date: $0.date, text: $0.text) }
    }

    /// Whether the message has earlier texts: a file check, cheap enough for a menu being built.
    public func hasVersions(peerKey: Int64, namespace: Int32, messageId: Int32) -> Bool {
        return FileManager.default.fileExists(atPath: self.filePath(peerKey: peerKey, namespace: namespace, messageId: messageId))
    }

    private func peerPath(peerKey: Int64) -> String {
        return self.path + "/\(peerKey)"
    }

    private func filePath(peerKey: Int64, namespace: Int32, messageId: Int32) -> String {
        return self.peerPath(peerKey: peerKey) + "/\(namespace)_\(messageId).jsonl"
    }

    private func entries(filePath: String) -> [Entry] {
        guard let data = FileManager.default.contents(atPath: filePath) else {
            return []
        }
        let decoder = JSONDecoder()
        return data.split(separator: 0x0A).compactMap { try? decoder.decode(Entry.self, from: Data($0)) }
    }
}
