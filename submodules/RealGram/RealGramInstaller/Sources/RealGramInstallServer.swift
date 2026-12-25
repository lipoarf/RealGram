import Foundation
import Network

/// Gives iOS the signed ipa. iOS installs only what it downloads itself, so RealGram serves the file on the phone's own
/// loopback address: nothing leaves the phone. Main queue only.
public final class RealGramInstallServer {
    public enum Event {
        case requested(String)
        case progress(Double)
        /// The whole file has been read.
        case delivered
    }

    /// Manifests kept on GitHub name this port.
    public static let port: UInt16 = 47931

    public var event: ((Event) -> Void)?
    /// Where "/install" sends the browser.
    public var installLink: URL?

    private let file: URL
    private let size: Int64
    private var listener: NWListener?
    private var active = 0
    private var sent: Int64 = 0
    private var isDelivered = false
    /// Sending works here, so that a busy main thread does not hold it up.
    private let queue = DispatchQueue(label: "realgram.install-server")

    public init(file: URL) throws {
        self.file = file
        guard let size = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.size] as? NSNumber else {
            throw RealGramInstallerError.damagedPackage("file")
        }
        self.size = size.int64Value
    }

    public func start(completion: @escaping (Result<Void, RealGramInstallerError>) -> Void) {
        let parameters = NWParameters.tcp
        parameters.requiredInterfaceType = .loopback
        parameters.allowLocalEndpointReuse = true
        guard let port = NWEndpoint.Port(rawValue: RealGramInstallServer.port), let listener = try? NWListener(using: parameters, on: port) else {
            completion(.failure(.network("port")))
            return
        }
        self.listener = listener
        var isAnswered = false
        listener.stateUpdateHandler = { state in
            guard !isAnswered else {
                return
            }
            switch state {
            case .ready:
                isAnswered = true
                completion(.success(()))
            case let .failed(error), let .waiting(error):
                isAnswered = true
                listener.cancel()
                completion(.failure(.network(String(describing: error))))
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.accept(connection)
        }
        listener.start(queue: .main)
    }

    public func stop() {
        self.listener?.cancel()
        self.listener = nil
        self.event = nil
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: self.queue)
        self.receive(connection, head: Data())
    }

    private func receive(_ connection: NWConnection, head: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024, completion: { [weak self] data, _, isComplete, error in
            let head = head + (data ?? Data())
            if let end = head.range(of: Data("\r\n\r\n".utf8)) {
                let text = String(decoding: head[head.startIndex ..< end.lowerBound], as: UTF8.self)
                DispatchQueue.main.async {
                    self?.answer(connection, text)
                }
            } else if isComplete || error != nil || head.count > 64 * 1024 {
                connection.cancel()
            } else {
                self?.receive(connection, head: head)
            }
        })
    }

    private func answer(_ connection: NWConnection, _ head: String) {
        let lines = head.components(separatedBy: "\r\n")
        let request = lines[0].split(separator: " ")
        guard request.count >= 2 else {
            connection.cancel()
            return
        }
        let isHead = request[0] == "HEAD"
        let path = String(request[1].split(separator: "?", omittingEmptySubsequences: false)[0])
        let range = lines.first(where: { $0.lowercased().hasPrefix("range:") }).map { String($0.dropFirst("range:".count)).trimmingCharacters(in: .whitespaces) }
        self.event?(.requested("\(request[0]) \(path)" + (range.map { " \($0)" } ?? "")))

        if path == "/app.ipa" {
            self.sendFile(connection, isHead: isHead, range: range)
        } else if path == "/install", let link = self.installLink {
            let escaped = link.absoluteString.replacingOccurrences(of: "&", with: "&amp;")
            let page = "<!doctype html><meta charset=utf-8><meta name=viewport content=\"width=device-width\"><meta http-equiv=refresh content=\"0;url=\(escaped)\"><body style=\"font:17px -apple-system;text-align:center;padding-top:40vh\"><a href=\"\(escaped)\">RealGram</a>"
            self.send(connection, status: "200 OK", type: "text/html; charset=utf-8", body: isHead ? Data() : Data(page.utf8), length: page.utf8.count)
        } else {
            self.send(connection, status: "404 Not Found", type: "text/plain", body: Data(), length: 0)
        }
    }

    private func send(_ connection: NWConnection, status: String, type: String, body: Data, length: Int) {
        let header = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(length)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(header.utf8) + body, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed({ _ in
            connection.cancel()
        }))
    }

    /// "bytes=from-to", of which either may be left out.
    static func parse(range: String, size: Int64) -> ClosedRange<Int64>? {
        guard size > 0, range.lowercased().hasPrefix("bytes="), !range.contains(",") else {
            return nil
        }
        let parts = range.dropFirst("bytes=".count).split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 2 else {
            return nil
        }
        if let first = Int64(parts[0]) {
            let last = min(Int64(parts[1]) ?? size - 1, size - 1)
            return first >= 0 && first <= last ? first ... last : nil
        } else if let count = Int64(parts[1]), count > 0 {
            return max(0, size - count) ... (size - 1)
        }
        return nil
    }

    private func sendFile(_ connection: NWConnection, isHead: Bool, range: String?) {
        let part = range.flatMap { RealGramInstallServer.parse(range: $0, size: self.size) }
        let bytes = part ?? 0 ... max(0, self.size - 1)
        var header = part == nil ? "HTTP/1.1 200 OK\r\n" : "HTTP/1.1 206 Partial Content\r\nContent-Range: bytes \(bytes.lowerBound)-\(bytes.upperBound)/\(self.size)\r\n"
        header += "Content-Type: application/octet-stream\r\nAccept-Ranges: bytes\r\nContent-Length: \(bytes.upperBound - bytes.lowerBound + 1)\r\nConnection: close\r\n\r\n"
        guard !isHead, let handle = try? FileHandle(forReadingFrom: self.file), (try? handle.seek(toOffset: UInt64(bytes.lowerBound))) != nil else {
            connection.send(content: Data(header.utf8), contentContext: .finalMessage, isComplete: true, completion: .contentProcessed({ _ in
                connection.cancel()
            }))
            return
        }
        self.active += 1
        connection.send(content: Data(header.utf8), completion: .contentProcessed({ _ in }))
        self.queue.async {
            self.pump(connection, handle: handle, left: bytes.upperBound - bytes.lowerBound + 1)
        }
    }

    private func pump(_ connection: NWConnection, handle: FileHandle, left: Int64) {
        let chunk = left > 0 ? ((try? handle.read(upToCount: Int(min(left, 512 * 1024)))) ?? Data()) : Data()
        if chunk.isEmpty {
            try? handle.close()
            connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed({ _ in
                connection.cancel()
            }))
            DispatchQueue.main.async {
                self.ended()
            }
            return
        }
        connection.send(content: chunk, completion: .contentProcessed({ error in
            if error != nil {
                try? handle.close()
                connection.cancel()
                DispatchQueue.main.async {
                    self.ended()
                }
                return
            }
            DispatchQueue.main.async {
                self.sent += Int64(chunk.count)
                self.event?(.progress(min(1.0, Double(self.sent) / Double(max(1, self.size)))))
            }
            self.pump(connection, handle: handle, left: left - Int64(chunk.count))
        }))
    }

    /// iOS may read the file in parts, one after another: it is delivered when all of it went and nobody asks for more.
    private func ended() {
        self.active -= 1
        guard self.active == 0, self.sent >= self.size else {
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: { [weak self] in
            guard let self, self.active == 0, !self.isDelivered else {
                return
            }
            self.isDelivered = true
            self.event?(.delivered)
        })
    }
}
