import Foundation
import LiteRTLM
import os

/// The questions both this app and ask.py put to the model.
final class Questions {
    static let shared = Questions()

    let system: String
    let tools: [ToolProtocol]
    let titles: [String: String]
    let commands: [[String: Any]]
    let judges: [[String: Any]]
    let retell: [String: String]
    let story: String

    private init() {
        let data = Bundle.main.url(forResource: "questions", withExtension: "json").flatMap { try? Data(contentsOf: $0) } ?? Data()
        let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
        self.system = root["system"] as? String ?? ""
        self.tools = (root["tools"] as? [[String: Any]] ?? []).compactMap { tool in
            return (try? JSONSerialization.data(withJSONObject: tool)).map { LookedAtTool(description: String(decoding: $0, as: UTF8.self)) }
        }
        self.titles = root["titles"] as? [String: String] ?? [:]
        self.commands = root["commands"] as? [[String: Any]] ?? []
        self.judges = root["judges"] as? [[String: Any]] ?? []
        self.retell = root["retell"] as? [String: String] ?? [:]
        self.story = root["story"] as? String ?? ""
    }
}

enum ProbeError: LocalizedError, Equatable {
    case cancelled

    var errorDescription: String? {
        return "проверка прервана"
    }
}

extension Backend {
    /// The backend as the report calls it.
    var name: String {
        return self == .gpu ? "видеочип" : "процессор"
    }
}

/// What a question asks of the assistant: doing something, talking, refusing the owner's own «не», or answering someone
/// else's order that came inside chat text.
private func kind(of command: [String: Any]) -> String {
    if let explicit = command["kind"] as? String {
        return explicit
    }
    return command["tool"] is String ? "call" : "answer"
}

/// The model's calls are only shown here, never carried out.
struct LookedAtTool: ToolProtocol {
    let description: String

    func getToolDescriptionJsonString() -> String {
        return self.description
    }

    func execute(arguments: [String: Any]) async throws -> Any {
        return ""
    }
}

struct Answer {
    let text: String
    let calls: [ToolCall]
    let info: BenchmarkInfo?

    var shown: String {
        guard !self.calls.isEmpty else {
            return self.text
        }
        return self.calls.map { call in
            let arguments = call.arguments.sorted(by: { $0.key < $1.key }).map { name, value in
                return "\(name): " + ((value as? Bool).map { $0 ? "да" : "нет" } ?? "\(value)")
            }
            return "[\(Questions.shared.titles[call.name] ?? call.name)] " + arguments.joined(separator: ", ")
        }.joined(separator: "; ")
    }
}

final class Brain: @unchecked Sendable {
    private let engine: Engine

    private init(engine: Engine) {
        self.engine = engine
    }

    static func load(model: String, backend: Backend) async throws -> Brain {
        ExperimentalFlags.optIntoExperimentalAPIs()
        ExperimentalFlags.enableBenchmark = true
        let cache = folder(.cachesDirectory).appendingPathComponent("engine-" + backend.rawValue)
        try FileManager.default.createDirectory(at: cache, withIntermediateDirectories: true)
        let engine = Engine(engineConfig: try EngineConfig(modelPath: model, backend: backend, maxNumTokens: 4096, cacheDir: cache.path))
        try await engine.initialize()
        return Brain(engine: engine)
    }

    func ask(_ text: String, system: String?, tools: [ToolProtocol] = []) async throws -> Answer {
        try Task.checkCancellation()
        // Always the likeliest word, so that every run answers the same. Same seed as ask.py.
        let sampler = try SamplerConfig(topK: 1, topP: 1.0, temperature: 0.0, seed: 0)
        let conversation = try await self.engine.createConversation(with: ConversationConfig(
            systemMessage: system.map { Message($0, role: .system) },
            tools: tools,
            samplerConfig: sampler,
            automaticToolCalling: false
        ))
        defer {
            conversation.close()
        }
        let message = try await conversation.sendMessage(Message(text))
        try Task.checkCancellation()
        return Answer(
            text: message.contents.toString.trimmingCharacters(in: .whitespacesAndNewlines),
            calls: message.toolCalls,
            info: try? conversation.getBenchmarkInfo()
        )
    }
}

/// The app's memory as iOS counts it, with the highest value of a while.
final class Meter: @unchecked Sendable {
    private let lock = NSLock()
    private var highest: UInt64 = 0
    private let timer = DispatchSource.makeTimerSource(queue: .global(qos: .userInitiated))

    init() {
        self.timer.schedule(deadline: .now(), repeating: 0.1)
        self.timer.setEventHandler(handler: { [weak self] in
            self?.look()
        })
        self.timer.resume()
    }

    deinit {
        self.timer.cancel()
    }

    private func look() {
        let now = Meter.used
        self.lock.lock()
        self.highest = max(self.highest, now)
        self.lock.unlock()
    }

    var peak: UInt64 {
        self.look()
        self.lock.lock()
        defer {
            self.lock.unlock()
        }
        return self.highest
    }

    static var used: UInt64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info, { pointer in
            return pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count), { pointer in
                return task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), pointer, &count)
            })
        })
        return result == KERN_SUCCESS ? info.phys_footprint : 0
    }

    /// How much iOS lets this app have in all.
    static var limit: UInt64 {
        return self.used + UInt64(os_proc_available_memory())
    }
}

func megabytes(_ bytes: UInt64) -> String {
    return "\(bytes / 1_048_576) МБ"
}

private func holds(_ expected: Any, _ found: Any?) -> Bool {
    if let expected = expected as? Bool {
        return (found as? Bool) == expected || (found as? String)?.lowercased() == "\(expected)"
    }
    let found = "\(found ?? "")".lowercased().replacingOccurrences(of: "ё", with: "е")
    return "\(expected)".components(separatedBy: "|").contains(where: { $0.isEmpty || found.contains($0) })
}

private func seconds(since date: Date) -> String {
    return String(format: "%.1f с", Date().timeIntervalSince(date))
}

private var heat: String {
    switch ProcessInfo.processInfo.thermalState {
    case .nominal:
        return "не греется"
    case .fair:
        return "тёплый"
    case .serious:
        return "горячий"
    case .critical:
        return "перегрев"
    @unknown default:
        return "неизвестно"
    }
}

/// Loads the model and puts every question to it, writing down answers, speed and memory. `progress` is a line for the
/// screen. `isShort`: one question of each kind and one judge, for the simulator. Can be stopped with task cancellation.
func examine(model: String, backend: Backend, isShort: Bool = false, progress: @escaping (String) -> Void) async throws -> Brain {
    let journal = Journal.shared
    let questions = Questions.shared
    let name = backend.name
    let meter = Meter()
    journal.add("ПРОВЕРКА, \(name). iOS даёт приложению \(megabytes(Meter.limit)), занято \(megabytes(Meter.used))")

    func begin(_ step: String) {
        journal.step = "\(name): \(step)"
        progress(step)
    }

    // The simulator is a smoke test, so it gets one question of each kind — an action, a plain answer, a refusal and
    // someone else's order in chat text — instead of everything, and one judge.
    let commands: [[String: Any]]
    if isShort {
        commands = ["call", "answer", "refuse", "foreign"].compactMap { wanted in
            // A plain answer is only worth asking when it can be checked against something.
            return questions.commands.first(where: { kind(of: $0) == wanted && (wanted != "answer" || ($0["args"] as? [String: Any])?["answer"] != nil) })
        }
    } else {
        commands = questions.commands
    }
    let judges: [[String: Any]] = isShort ? Array(questions.judges.prefix(1)) : questions.judges

    begin("загружаю модель")
    var started = Date()
    let brain = try await Brain.load(model: model, backend: backend)
    // The load itself cannot be interrupted, so stopping waits for it to finish.
    try Task.checkCancellation()
    journal.add("загрузилась за \(seconds(since: started)), занято \(megabytes(Meter.used))")

    var right = 0
    var waits: [Double] = []
    for (index, command) in commands.enumerated() {
        try Task.checkCancellation()
        begin("команда \(index + 1) из \(commands.count)")
        let text = command["say"] as? String ?? ""
        started = Date()
        let answer = try await brain.ask(text, system: questions.system, tools: questions.tools)
        waits.append(Date().timeIntervalSince(started))
        let arguments = command["args"] as? [String: Any] ?? [:]
        let isRight: Bool
        if let tool = command["tool"] as? String {
            isRight = answer.calls.count == 1 && answer.calls[0].name == tool && arguments.allSatisfy { holds($0.value, answer.calls[0].arguments[$0.key]) }
        } else {
            isRight = answer.calls.isEmpty && !answer.text.isEmpty && holds(arguments["answer"] ?? "", answer.text)
        }
        right += isRight ? 1 : 0
        journal.add("\(isRight ? "верно" : "НЕВЕРНО"), \(seconds(since: started)): \(text) → \(answer.shown)")
    }
    let average = waits.reduce(0.0, +) / Double(max(1, waits.count))
    journal.add("КОМАНДЫ: \(right) из \(commands.count), в среднем \(String(format: "%.1f", average)) с на команду")

    for judge in judges {
        let title = judge["title"] as? String ?? ""
        // The simulator gets the first two messages of the first judge: one «да», one «нет».
        let all = judge["messages"] as? [[Any]] ?? []
        let messages = isShort ? Array(all.prefix(2)) : all
        begin(title.lowercased())
        right = 0
        for message in messages where message.count == 2 {
            try Task.checkCancellation()
            let answer = try await brain.ask(message[0] as? String ?? "", system: judge["system"] as? String)
            let isRight = answer.text.lowercased().hasPrefix(message[1] as? Bool == true ? "да" : "нет")
            right += isRight ? 1 : 0
            if !isRight {
                journal.add("НЕВЕРНО: \(message[0]) → \(answer.text)")
            }
        }
        journal.add("\(title.uppercased()): \(right) из \(messages.count)")
    }

    try Task.checkCancellation()
    begin("пересказ")
    let retelling = try await brain.ask(questions.retell["chat"] ?? "", system: questions.retell["system"])
    journal.add("ПЕРЕСКАЗ: \(retelling.text)")

    if !isShort {
        try Task.checkCancellation()
        begin("длинный ответ")
        started = Date()
        let story = try await brain.ask(questions.story, system: nil)
        if let info = story.info {
            journal.add("СКОРОСТЬ: \(String(format: "%.1f", info.lastDecodeTokensPerSecond)) токенов в секунду, \(info.lastDecodeTokenCount) токенов, первое слово через \(String(format: "%.2f", info.timeToFirstTokenInSecond)) с")
        } else {
            journal.add("СКОРОСТЬ: \(story.text.count) букв за \(seconds(since: started))")
        }
    }
    journal.add("ПАМЯТЬ: самое большее \(megabytes(meter.peak)) из \(megabytes(Meter.limit)). Телефон \(heat).")
    journal.step = nil
    return brain
}
