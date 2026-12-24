import Foundation

/// The AI's connection and behaviour (Settings ▸ RealGram ▸ AI). Any OpenAI-compatible chat completions API.
public struct RealGramAIConfig: Equatable {
    public static let defaultEndpoint = "https://aethel-store.com/v1"
    public static let defaultModel = "deepseek-v4.1-flash-1214-uncensored"

    public var endpoint: String
    /// Empty: the key the build carries (`RealGramBuildSecrets.aiApiKey`).
    public var apiKey: String
    public var model: String
    /// The user's own instructions, added to every conversation (style, language, what to avoid).
    public var persona: String
    public var temperature: Double
    /// The assistant asks before it sends a message in a chat.
    public var confirmBeforeSending: Bool
    /// How many of a chat's last messages the AI reads as context (`unlimitedContext`: the whole chat, within
    /// `contextCharacterBudget`). Older ones it can still read and search through its tools.
    public var contextMessageCount: Int
    /// Seconds an auto-reply waits before it answers (so several messages in a row get one answer).
    public var autoReplyDelay: Int
    /// Auto-replies say they come from an AI assistant.
    public var autoReplySignature: Bool

    public static let defaults = RealGramAIConfig(
        endpoint: RealGramAIConfig.defaultEndpoint,
        apiKey: "",
        model: RealGramAIConfig.defaultModel,
        persona: "",
        temperature: 0.7,
        confirmBeforeSending: true,
        contextMessageCount: 200,
        autoReplyDelay: 3,
        autoReplySignature: false
    )

    /// `contextMessageCount` for "the whole chat".
    public static let unlimitedContext = 100_000
    /// The choices Settings offers for `contextMessageCount`.
    public static let contextChoices: [Int] = [50, 200, 500, 2000, RealGramAIConfig.unlimitedContext]
    /// At most this many characters of a chat go into one request (about 80k tokens), newest kept.
    public static let contextCharacterBudget = 240_000

    public var effectiveApiKey: String {
        let key = self.apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        return key.isEmpty ? RealGramBuildSecrets.aiApiKey : key
    }

    public var isReady: Bool {
        return !self.effectiveApiKey.isEmpty && !self.endpoint.isEmpty && !self.model.isEmpty
    }

    /// `…/v1` becomes `…/v1/chat/completions`; a full address is kept.
    public var completionsURL: URL? {
        var base = self.endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        while base.hasSuffix("/") {
            base.removeLast()
        }
        if !base.hasSuffix("/chat/completions") {
            base += "/chat/completions"
        }
        return URL(string: base)
    }
}

/// When the auto-reply writes in a group it is on for. With both off it stays silent there.
public struct RealGramGroupReply: Codable, Equatable {
    /// How often it may join a conversation nobody called the user to.
    public enum Pace: String, Codable, CaseIterable {
        case rare
        case usual
        case often

        /// The least time between two looks at the conversation, in seconds: each look is a request to the model.
        public var interval: Double {
            switch self {
            case .rare:
                return 10.0 * 60.0
            case .usual:
                return 3.0 * 60.0
            case .often:
                return 60.0
            }
        }
    }

    /// Someone mentions the user or replies to them.
    public var answersMentions: Bool
    /// It joins the common conversation by itself, where it has something to say.
    public var joinsConversation: Bool
    public var pace: Pace

    public init(answersMentions: Bool = true, joinsConversation: Bool = false, pace: Pace = .usual) {
        self.answersMentions = answersMentions
        self.joinsConversation = joinsConversation
        self.pace = pace
    }

    public var isSilent: Bool {
        return !self.answersMentions && !self.joinsConversation
    }
}

/// The AI's settings and the chats it answers by itself, in the app group's defaults.
public final class RealGramAISettings: @unchecked Sendable {
    private enum Key {
        static let endpoint = "realgram.ai.endpoint"
        static let apiKey = "realgram.ai.apiKey"
        static let model = "realgram.ai.model"
        static let persona = "realgram.ai.persona"
        static let temperature = "realgram.ai.temperature"
        static let confirmBeforeSending = "realgram.ai.confirmBeforeSending"
        static let contextMessageCount = "realgram.ai.contextMessageCount"
        static let autoReplyDelay = "realgram.ai.autoReplyDelay"
        static let autoReplySignature = "realgram.ai.autoReplySignature"
        static let autoReplyChats = "realgram.ai.autoReplyChats"
        static let autoReplyPaused = "realgram.ai.autoReplyPaused"
        static let groupReplies = "realgram.ai.groupReplies"
    }

    public static let shared = RealGramAISettings(defaults: RealGramSettings.sharedDefaults())

    private let defaults: UserDefaults
    private let lock = NSLock()
    private var current: RealGramAIConfig
    private var autoReplyChats: Set<String>
    private var autoReplyPaused: Bool
    private var groupReplies: [String: RealGramGroupReply]
    private var observers: [Int: (RealGramAIConfig) -> Void] = [:]
    private var nextObserverId = 0

    public init(defaults: UserDefaults) {
        self.defaults = defaults
        self.current = RealGramAISettings.load(defaults)
        self.autoReplyChats = Set((defaults.array(forKey: Key.autoReplyChats) as? [String]) ?? [])
        self.autoReplyPaused = defaults.bool(forKey: Key.autoReplyPaused)
        self.groupReplies = RealGramAISettings.loadGroupReplies(defaults)
    }

    private static func loadGroupReplies(_ defaults: UserDefaults) -> [String: RealGramGroupReply] {
        guard let data = defaults.data(forKey: Key.groupReplies) else {
            return [:]
        }
        return (try? JSONDecoder().decode([String: RealGramGroupReply].self, from: data)) ?? [:]
    }

    /// Reads the stored values again, after a backup has replaced them.
    func reload() {
        self.lock.lock()
        self.current = RealGramAISettings.load(self.defaults)
        self.autoReplyChats = Set((self.defaults.array(forKey: Key.autoReplyChats) as? [String]) ?? [])
        self.autoReplyPaused = self.defaults.bool(forKey: Key.autoReplyPaused)
        self.groupReplies = RealGramAISettings.loadGroupReplies(self.defaults)
        let observers = Array(self.observers.values)
        let current = self.current
        self.lock.unlock()
        for observer in observers {
            observer(current)
        }
    }

    private static func load(_ defaults: UserDefaults) -> RealGramAIConfig {
        let d = RealGramAIConfig.defaults
        func string(_ key: String, _ fallback: String) -> String {
            return defaults.string(forKey: key) ?? fallback
        }
        func bool(_ key: String, _ fallback: Bool) -> Bool {
            return defaults.object(forKey: key) == nil ? fallback : defaults.bool(forKey: key)
        }
        func int(_ key: String, _ fallback: Int) -> Int {
            return defaults.object(forKey: key) == nil ? fallback : defaults.integer(forKey: key)
        }
        // 40 and 100 were the choices before the long ones: both become the new default.
        var contextMessageCount = int(Key.contextMessageCount, d.contextMessageCount)
        if contextMessageCount == 40 || contextMessageCount == 100 || contextMessageCount <= 0 {
            contextMessageCount = d.contextMessageCount
        }
        let temperature: Double = defaults.object(forKey: Key.temperature) == nil ? d.temperature : defaults.double(forKey: Key.temperature)
        return RealGramAIConfig(
            endpoint: string(Key.endpoint, d.endpoint),
            apiKey: string(Key.apiKey, d.apiKey),
            model: string(Key.model, d.model),
            persona: string(Key.persona, d.persona),
            temperature: temperature,
            confirmBeforeSending: bool(Key.confirmBeforeSending, d.confirmBeforeSending),
            contextMessageCount: contextMessageCount,
            autoReplyDelay: int(Key.autoReplyDelay, d.autoReplyDelay),
            autoReplySignature: bool(Key.autoReplySignature, d.autoReplySignature)
        )
    }

    /// The one "stop": while on, no chat of any account is answered; the chats stay chosen.
    public var isAutoReplyPaused: Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.autoReplyPaused
    }

    public func setAutoReplyPaused(_ value: Bool) {
        self.lock.lock()
        self.autoReplyPaused = value
        self.defaults.set(value, forKey: Key.autoReplyPaused)
        let observers = Array(self.observers.values)
        let current = self.current
        self.lock.unlock()
        for observer in observers {
            observer(current)
        }
    }

    public var config: RealGramAIConfig {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.current
    }

    public func update(_ f: (inout RealGramAIConfig) -> Void) {
        self.lock.lock()
        var updated = self.current
        f(&updated)
        self.current = updated
        self.defaults.set(updated.endpoint, forKey: Key.endpoint)
        self.defaults.set(updated.apiKey, forKey: Key.apiKey)
        self.defaults.set(updated.model, forKey: Key.model)
        self.defaults.set(updated.persona, forKey: Key.persona)
        self.defaults.set(updated.temperature, forKey: Key.temperature)
        self.defaults.set(updated.confirmBeforeSending, forKey: Key.confirmBeforeSending)
        self.defaults.set(updated.contextMessageCount, forKey: Key.contextMessageCount)
        self.defaults.set(updated.autoReplyDelay, forKey: Key.autoReplyDelay)
        self.defaults.set(updated.autoReplySignature, forKey: Key.autoReplySignature)
        let observers = Array(self.observers.values)
        self.lock.unlock()
        for observer in observers {
            observer(updated)
        }
    }

    public func observe(_ f: @escaping (RealGramAIConfig) -> Void) -> RealGramDisposable {
        self.lock.lock()
        let id = self.nextObserverId
        self.nextObserverId += 1
        self.observers[id] = f
        let current = self.current
        self.lock.unlock()
        f(current)
        return RealGramDisposable { [weak self] in
            guard let self else {
                return
            }
            self.lock.lock()
            self.observers.removeValue(forKey: id)
            self.lock.unlock()
        }
    }

    private func autoReplyKey(accountPeerId: Int64, peerId: Int64) -> String {
        return "\(accountPeerId):\(peerId)"
    }

    public func isAutoReplyEnabled(accountPeerId: Int64, peerId: Int64) -> Bool {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.autoReplyChats.contains(self.autoReplyKey(accountPeerId: accountPeerId, peerId: peerId))
    }

    public func autoReplyPeerIds(accountPeerId: Int64) -> [Int64] {
        self.lock.lock()
        defer { self.lock.unlock() }
        let prefix = "\(accountPeerId):"
        return self.autoReplyChats.compactMap { item -> Int64? in
            guard item.hasPrefix(prefix) else {
                return nil
            }
            return Int64(item.dropFirst(prefix.count))
        }
    }

    /// When the auto-reply writes in a group: on mentions only, until the user chooses.
    public func groupReply(accountPeerId: Int64, peerId: Int64) -> RealGramGroupReply {
        self.lock.lock()
        defer { self.lock.unlock() }
        return self.groupReplies[self.autoReplyKey(accountPeerId: accountPeerId, peerId: peerId)] ?? RealGramGroupReply()
    }

    public func updateGroupReply(accountPeerId: Int64, peerId: Int64, _ f: (inout RealGramGroupReply) -> Void) {
        self.lock.lock()
        let key = self.autoReplyKey(accountPeerId: accountPeerId, peerId: peerId)
        var updated = self.groupReplies[key] ?? RealGramGroupReply()
        f(&updated)
        self.groupReplies[key] = updated
        if let data = try? JSONEncoder().encode(self.groupReplies) {
            self.defaults.set(data, forKey: Key.groupReplies)
        }
        let observers = Array(self.observers.values)
        let current = self.current
        self.lock.unlock()
        for observer in observers {
            observer(current)
        }
    }

    public func setAutoReply(accountPeerId: Int64, peerId: Int64, enabled: Bool) {
        self.lock.lock()
        let key = self.autoReplyKey(accountPeerId: accountPeerId, peerId: peerId)
        if enabled {
            self.autoReplyChats.insert(key)
        } else {
            self.autoReplyChats.remove(key)
        }
        self.defaults.set(Array(self.autoReplyChats).sorted(), forKey: Key.autoReplyChats)
        let observers = Array(self.observers.values)
        let current = self.current
        self.lock.unlock()
        for observer in observers {
            observer(current)
        }
    }
}

public enum RealGramAIRole: String {
    case system
    case user
    case assistant
    case tool
}

public struct RealGramAIToolCall: Equatable {
    public var id: String
    public var name: String
    /// JSON text, as the model wrote it.
    public var arguments: String

    public init(id: String, name: String, arguments: String) {
        self.id = id
        self.name = name
        self.arguments = arguments
    }

    /// The arguments as a dictionary (empty when they do not parse).
    public var parsedArguments: [String: Any] {
        guard let data = self.arguments.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data), let dictionary = object as? [String: Any] else {
            return [:]
        }
        return dictionary
    }
}

public struct RealGramAIMessage {
    public var role: RealGramAIRole
    public var content: String?
    public var toolCalls: [RealGramAIToolCall]
    public var toolCallId: String?

    public init(role: RealGramAIRole, content: String?, toolCalls: [RealGramAIToolCall] = [], toolCallId: String? = nil) {
        self.role = role
        self.content = content
        self.toolCalls = toolCalls
        self.toolCallId = toolCallId
    }

    public static func system(_ text: String) -> RealGramAIMessage {
        return RealGramAIMessage(role: .system, content: text)
    }

    public static func user(_ text: String) -> RealGramAIMessage {
        return RealGramAIMessage(role: .user, content: text)
    }

    public static func toolResult(id: String, _ text: String) -> RealGramAIMessage {
        return RealGramAIMessage(role: .tool, content: text, toolCallId: id)
    }

    var json: [String: Any] {
        var result: [String: Any] = ["role": self.role.rawValue]
        if let content = self.content {
            result["content"] = content
        } else {
            result["content"] = NSNull()
        }
        if !self.toolCalls.isEmpty {
            result["tool_calls"] = self.toolCalls.map { call -> [String: Any] in
                return [
                    "id": call.id,
                    "type": "function",
                    "function": [
                        "name": call.name,
                        "arguments": call.arguments
                    ] as [String: Any]
                ]
            }
        }
        if let toolCallId = self.toolCallId {
            result["tool_call_id"] = toolCallId
        }
        return result
    }
}

/// A function the model may call. `parameters` is a JSON schema object.
public struct RealGramAITool {
    public var name: String
    public var description: String
    public var parameters: [String: Any]

    public init(name: String, description: String, parameters: [String: Any]) {
        self.name = name
        self.description = description
        self.parameters = parameters
    }

    /// An object schema with string/integer properties: `properties` maps a name to (type, description).
    public init(name: String, description: String, properties: [(name: String, type: String, description: String)], required: [String]) {
        var props: [String: Any] = [:]
        for property in properties {
            props[property.name] = ["type": property.type, "description": property.description]
        }
        self.init(name: name, description: description, parameters: [
            "type": "object",
            "properties": props,
            "required": required
        ])
    }

    var json: [String: Any] {
        return [
            "type": "function",
            "function": [
                "name": self.name,
                "description": self.description,
                "parameters": self.parameters
            ] as [String: Any]
        ]
    }
}

public enum RealGramAIError: Error {
    case notConfigured
    case network(String)
    case server(Int, String)
    case badResponse

    public var text: String {
        switch self {
        case .notConfigured:
            return "AI: no API key (Settings > RealGram > AI)"
        case let .network(text):
            return "AI: \(text)"
        case let .server(code, text):
            return "AI \(code): \(text)"
        case .badResponse:
            return "AI: unreadable answer"
        }
    }
}

public final class RealGramAICancel {
    private var task: URLSessionDataTask?
    var streamTask: RealGramAIStreamTask?
    private(set) var isCancelled = false

    init(task: URLSessionDataTask?) {
        self.task = task
    }

    public func cancel() {
        self.isCancelled = true
        self.task?.cancel()
        self.task = nil
        self.streamTask?.cancel()
        self.streamTask = nil
    }
}

/// One streamed chat completions request (server-sent events). An answer that is not a stream (an error, or a server
/// that ignores `stream`) is read whole.
final class RealGramAIStreamTask: NSObject, URLSessionDataDelegate {
    private let request: URLRequest
    private let onContent: (String) -> Void
    private let completion: (Result<RealGramAIMessage, RealGramAIError>) -> Void

    private let lock = NSLock()
    private var session: URLSession?
    private var statusCode = 0
    private var isEventStream = false
    private var lineBuffer = Data()
    private var rawBody = Data()
    private var content = ""
    private var toolCalls: [Int: (id: String, name: String, arguments: String)] = [:]
    private var contentDispatchPending = false
    private var finished = false

    init(request: URLRequest, onContent: @escaping (String) -> Void, completion: @escaping (Result<RealGramAIMessage, RealGramAIError>) -> Void) {
        self.request = request
        self.onContent = onContent
        self.completion = completion
        super.init()
    }

    func start() {
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 1
        let session = URLSession(configuration: .default, delegate: self, delegateQueue: queue)
        self.session = session
        session.dataTask(with: self.request).resume()
    }

    func cancel() {
        self.lock.lock()
        self.finished = true
        self.lock.unlock()
        self.session?.invalidateAndCancel()
        self.session = nil
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        if let response = response as? HTTPURLResponse {
            self.statusCode = response.statusCode
            let contentType = (response.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            self.isEventStream = contentType.contains("event-stream") && response.statusCode < 400
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        if !self.isEventStream {
            self.rawBody.append(data)
            return
        }
        self.lineBuffer.append(data)
        while let newline = self.lineBuffer.firstIndex(of: 10) {
            let lineData = self.lineBuffer.subdata(in: self.lineBuffer.startIndex ..< newline)
            self.lineBuffer.removeSubrange(self.lineBuffer.startIndex ... newline)
            guard var line = String(data: lineData, encoding: .utf8) else {
                continue
            }
            line = line.trimmingCharacters(in: .whitespacesAndNewlines)
            self.handle(line: line)
        }
    }

    private func handle(line: String) {
        guard line.hasPrefix("data:") else {
            return
        }
        let payload = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
        if payload == "[DONE]" {
            return
        }
        guard let data = payload.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data), let json = object as? [String: Any] else {
            return
        }
        guard let choices = json["choices"] as? [[String: Any]], let first = choices.first, let delta = first["delta"] as? [String: Any] else {
            return
        }
        var contentChanged = false
        self.lock.lock()
        if let text = delta["content"] as? String, !text.isEmpty {
            self.content += text
            contentChanged = true
        }
        if let calls = delta["tool_calls"] as? [[String: Any]] {
            for call in calls {
                let index = (call["index"] as? NSNumber)?.intValue ?? 0
                var current = self.toolCalls[index] ?? (id: "", name: "", arguments: "")
                if let id = call["id"] as? String, !id.isEmpty {
                    current.id = id
                }
                if let function = call["function"] as? [String: Any] {
                    if let name = function["name"] as? String {
                        current.name += name
                    }
                    if let arguments = function["arguments"] as? String {
                        current.arguments += arguments
                    }
                }
                self.toolCalls[index] = current
            }
        }
        let shouldDispatch = contentChanged && !self.contentDispatchPending
        if shouldDispatch {
            self.contentDispatchPending = true
        }
        self.lock.unlock()
        if shouldDispatch {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: { [weak self] in
                guard let self else {
                    return
                }
                self.lock.lock()
                self.contentDispatchPending = false
                let text = self.content
                let finished = self.finished
                self.lock.unlock()
                if !finished {
                    self.onContent(RealGramAIClient.cleanText(text))
                }
            })
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        self.lock.lock()
        if self.finished {
            self.lock.unlock()
            return
        }
        self.finished = true
        let content = self.content
        let toolCalls = self.toolCalls
        self.lock.unlock()
        session.finishTasksAndInvalidate()

        let result: Result<RealGramAIMessage, RealGramAIError>
        if let error = error as NSError? {
            result = .failure(.network(error.localizedDescription))
        } else if !self.isEventStream {
            result = RealGramAIClient.parse(data: self.rawBody, statusCode: self.statusCode)
        } else {
            let calls = toolCalls.keys.sorted().compactMap { index -> RealGramAIToolCall? in
                guard let call = toolCalls[index], !call.name.isEmpty else {
                    return nil
                }
                return RealGramAIToolCall(id: call.id.isEmpty ? "call_\(index)" : call.id, name: call.name, arguments: call.arguments.isEmpty ? "{}" : call.arguments)
            }
            let text = RealGramAIClient.cleanText(content)
            result = .success(RealGramAIMessage(role: .assistant, content: text.isEmpty ? nil : text, toolCalls: calls))
        }
        let completion = self.completion
        DispatchQueue.main.async {
            completion(result)
        }
    }
}

/// One chat completions request at a time per call; the answer comes on the main queue.
public final class RealGramAIClient {
    private let config: RealGramAIConfig

    public init(config: RealGramAIConfig = RealGramAISettings.shared.config) {
        self.config = config
    }

    /// Text without a model's reasoning block (`<think>…</think>`), also one still open (a stream in progress, or an
    /// answer cut off by its token limit), which is never part of the answer.
    public static func cleanText(_ text: String) -> String {
        var result = text
        while let start = result.range(of: "<think>"), let end = result.range(of: "</think>", range: start.upperBound ..< result.endIndex) {
            result.removeSubrange(start.lowerBound ..< end.upperBound)
        }
        if let start = result.range(of: "<think>") {
            result.removeSubrange(start.lowerBound ..< result.endIndex)
        }
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The request for `messages`; nil when the AI is not set up or the body does not encode.
    static func makeRequest(config: RealGramAIConfig, messages: [RealGramAIMessage], tools: [RealGramAITool], maxTokens: Int, stream: Bool) -> URLRequest? {
        guard config.isReady, let url = config.completionsURL else {
            return nil
        }
        var body: [String: Any] = [
            "model": config.model,
            "messages": messages.map { $0.json },
            "temperature": config.temperature,
            "max_tokens": maxTokens,
            "stream": stream
        ]
        if !tools.isEmpty {
            body["tools"] = tools.map { $0.json }
            body["tool_choice"] = "auto"
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 180.0
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if stream {
            request.setValue("text/event-stream", forHTTPHeaderField: "Accept")
        }
        request.setValue("Bearer \(config.effectiveApiKey)", forHTTPHeaderField: "Authorization")
        guard let data = try? JSONSerialization.data(withJSONObject: body) else {
            return nil
        }
        request.httpBody = data
        return request
    }

    /// Streams the answer: `onContent` gets the text so far (on the main queue, at most about ten times a second),
    /// `completion` the whole message. A server that refuses streaming is asked again without it. (The model reasons
    /// before it answers whatever the request says: tested with `reasoning_effort`, `thinking` and
    /// `chat_template_kwargs`, all about 4 s; speed comes from fewer round trips.)
    @discardableResult
    public func stream(messages: [RealGramAIMessage], tools: [RealGramAITool] = [], maxTokens: Int = 2000, onContent: @escaping (String) -> Void, completion: @escaping (Result<RealGramAIMessage, RealGramAIError>) -> Void) -> RealGramAICancel {
        let config = self.config
        let cancel = RealGramAICancel(task: nil)
        func attempt(stream: Bool) {
            guard let request = RealGramAIClient.makeRequest(config: config, messages: messages, tools: tools, maxTokens: maxTokens, stream: stream) else {
                DispatchQueue.main.async {
                    completion(.failure(.notConfigured))
                }
                return
            }
            let streamTask = RealGramAIStreamTask(request: request, onContent: onContent, completion: { result in
                if cancel.isCancelled {
                    return
                }
                if stream, case let .failure(error) = result, case let .server(code, _) = error, code == 400 || code == 404 || code == 422 {
                    attempt(stream: false)
                    return
                }
                completion(result)
            })
            cancel.streamTask = streamTask
            streamTask.start()
        }
        attempt(stream: true)
        return cancel
    }

    @discardableResult
    public func complete(messages: [RealGramAIMessage], tools: [RealGramAITool] = [], maxTokens: Int = 2000, completion: @escaping (Result<RealGramAIMessage, RealGramAIError>) -> Void) -> RealGramAICancel {
        let config = self.config
        guard let request = RealGramAIClient.makeRequest(config: config, messages: messages, tools: tools, maxTokens: maxTokens, stream: false) else {
            DispatchQueue.main.async {
                completion(.failure(.notConfigured))
            }
            return RealGramAICancel(task: nil)
        }

        let task = URLSession.shared.dataTask(with: request) { data, response, error in
            let result: Result<RealGramAIMessage, RealGramAIError>
            if let error = error as NSError? {
                if error.code == NSURLErrorCancelled {
                    return
                }
                result = .failure(.network(error.localizedDescription))
            } else {
                let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
                result = RealGramAIClient.parse(data: data, statusCode: statusCode)
            }
            DispatchQueue.main.async {
                completion(result)
            }
        }
        task.resume()
        return RealGramAICancel(task: task)
    }

    static func parse(data: Data?, statusCode: Int) -> Result<RealGramAIMessage, RealGramAIError> {
        guard let data, let object = try? JSONSerialization.jsonObject(with: data), let json = object as? [String: Any] else {
            if statusCode >= 400 {
                return .failure(.server(statusCode, String(data: data ?? Data(), encoding: .utf8) ?? ""))
            }
            return .failure(.badResponse)
        }
        if let error = json["error"] as? [String: Any] {
            let message = (error["message"] as? String) ?? "error"
            return .failure(.server(statusCode, message))
        }
        if statusCode >= 400 {
            return .failure(.server(statusCode, String(data: data, encoding: .utf8) ?? ""))
        }
        guard let choices = json["choices"] as? [[String: Any]], let first = choices.first, let message = first["message"] as? [String: Any] else {
            return .failure(.badResponse)
        }
        var toolCalls: [RealGramAIToolCall] = []
        if let calls = message["tool_calls"] as? [[String: Any]] {
            for call in calls {
                guard let function = call["function"] as? [String: Any], let name = function["name"] as? String else {
                    continue
                }
                let id = (call["id"] as? String) ?? "call_\(toolCalls.count)"
                var arguments = "{}"
                if let text = function["arguments"] as? String {
                    arguments = text
                } else if let dictionary = function["arguments"] as? [String: Any], let argumentsData = try? JSONSerialization.data(withJSONObject: dictionary), let text = String(data: argumentsData, encoding: .utf8) {
                    arguments = text
                }
                toolCalls.append(RealGramAIToolCall(id: id, name: name, arguments: arguments))
            }
        }
        let content = (message["content"] as? String).map(RealGramAIClient.cleanText)
        return .success(RealGramAIMessage(role: .assistant, content: content, toolCalls: toolCalls))
    }
}
