import Foundation

public struct RealGramEditVersion: Equatable {
    public let date: Int32
    public let text: String

    public init(date: Int32, text: String) {
        self.date = date
        self.text = text
    }
}

/// Earlier texts of edited messages: a directory with one JSON-lines file per chat (`<peerKey>.jsonl`).
/// Plain files, not SQLite: the app links SQLCipher, which exports the same sqlite3 symbols as the system library.
public final class RealGramEditHistoryStore: @unchecked Sendable {
    private struct Entry: Codable {
        let ns: Int32
        let mid: Int32
        let date: Int32
        let text: String
    }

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
        let entries = self.entries(peerKey: peerKey).filter { $0.ns == namespace && $0.mid == messageId }
        if let last = entries.max(by: { $0.date < $1.date }), last.text == text {
            return
        }
        guard var line = try? JSONEncoder().encode(Entry(ns: namespace, mid: messageId, date: date, text: text)) else {
            return
        }
        line.append(0x0A)
        let filePath = self.filePath(peerKey: peerKey)
        var contents = FileManager.default.contents(atPath: filePath) ?? Data()
        contents.append(line)
        try? contents.write(to: URL(fileURLWithPath: filePath), options: .atomic)
    }

    /// Oldest first.
    public func versions(peerKey: Int64, namespace: Int32, messageId: Int32) -> [RealGramEditVersion] {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.entries(peerKey: peerKey)
            .filter { $0.ns == namespace && $0.mid == messageId }
            .sorted(by: { $0.date < $1.date })
            .map { RealGramEditVersion(date: $0.date, text: $0.text) }
    }

    private func filePath(peerKey: Int64) -> String {
        return self.path + "/\(peerKey).jsonl"
    }

    private func entries(peerKey: Int64) -> [Entry] {
        guard let data = FileManager.default.contents(atPath: self.filePath(peerKey: peerKey)) else {
            return []
        }
        let decoder = JSONDecoder()
        return data.split(separator: 0x0A).compactMap { try? decoder.decode(Entry.self, from: Data($0)) }
    }
}
