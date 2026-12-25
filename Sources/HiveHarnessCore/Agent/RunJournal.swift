import Foundation

public enum RunStatus: String, Codable, Sendable, Equatable {
    case running
    case completed
    case failed
    /// 应用退出/崩溃时仍未完成的运行;启动时由 SQLiteStore 标记。
    case interrupted
}

public enum RunEventKind: String, Codable, Sendable, Equatable {
    case started
    case model
    case tool
    case approval
    case question
    case answer
    case plan
    case context
    case hook
    case diagnostic
    case cost
    case finished
    case error
}

public struct RunEvent: Codable, Sendable, Equatable, Identifiable {
    public var id: UUID
    public var seq: Int
    public var kind: RunEventKind
    public var title: String
    public var detail: String
    public var timestamp: Date
    public var durationMs: Int?
    public var ok: Bool?
    public var metadata: [String: String]

    public init(
        id: UUID = UUID(),
        seq: Int,
        kind: RunEventKind,
        title: String,
        detail: String = "",
        timestamp: Date = Date(),
        durationMs: Int? = nil,
        ok: Bool? = nil,
        metadata: [String: String] = [:]
    ) {
        self.id = id
        self.seq = seq
        self.kind = kind
        self.title = title
        self.detail = detail
        self.timestamp = timestamp
        self.durationMs = durationMs
        self.ok = ok
        self.metadata = metadata
    }
}

/// 一次 Agent 运行的可审计记录(本地保存,支持导出/回看)。
public struct RunRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var threadID: String
    public var persona: String
    public var status: RunStatus
    public var model: String
    public var startedAt: Date
    public var finishedAt: Date?
    public var replyPreview: String
    public var promptTokens: Int
    public var completionTokens: Int
    public var events: [RunEvent]

    public init(
        id: String,
        threadID: String,
        persona: String,
        status: RunStatus,
        model: String = "",
        startedAt: Date = Date(),
        finishedAt: Date? = nil,
        replyPreview: String = "",
        promptTokens: Int = 0,
        completionTokens: Int = 0,
        events: [RunEvent] = []
    ) {
        self.id = id
        self.threadID = threadID
        self.persona = persona
        self.status = status
        self.model = model
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.replyPreview = replyPreview
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
        self.events = events
    }
}

/// 线程安全的事件收集器;由 AgentLoop 每轮创建。
/// 从运行事件中还原的一组问答。
public struct RunQuestionAnswer: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let question: String
    public let context: String
    public let answer: String?
    public let askedAt: Date
    public let answeredAt: Date?

    public init(
        id: UUID,
        question: String,
        context: String = "",
        answer: String? = nil,
        askedAt: Date,
        answeredAt: Date? = nil
    ) {
        self.id = id
        self.question = question
        self.context = context
        self.answer = answer
        self.askedAt = askedAt
        self.answeredAt = answeredAt
    }
}

public extension RunRecord {
    /// 按 question → answer 顺序配对;未回答的问题保留在末尾。
    var questionAnswers: [RunQuestionAnswer] {
        var result: [RunQuestionAnswer] = []
        var pending: RunEvent?
        for event in events {
            switch event.kind {
            case .question:
                if let pending {
                    result.append(pair(pending, nil))
                }
                pending = event
            case .answer:
                if let question = pending {
                    result.append(pair(question, event))
                    pending = nil
                }
            default:
                break
            }
        }
        if let pending {
            result.append(pair(pending, nil))
        }
        return result
    }

    private func pair(_ question: RunEvent, _ answer: RunEvent?) -> RunQuestionAnswer {
        RunQuestionAnswer(
            id: question.id,
            question: question.detail,
            context: question.metadata["context"] ?? "",
            answer: answer?.detail,
            askedAt: question.timestamp,
            answeredAt: answer?.timestamp
        )
    }
}

public final class RunRecorder: @unchecked Sendable {
    public let id: String
    public let threadID: String
    public let persona: String
    public let startedAt = Date()

    private let lock = NSLock()
    private var events: [RunEvent] = []
    /// 每追加一个事件后回调,用于把 running 运行记录实时落盘(工具/步骤间隙可恢复)。
    public var onEvent: (@Sendable (RunEvent) -> Void)?

    public init(id: String = UUID().uuidString, threadID: String, persona: String) {
        self.id = id
        self.threadID = threadID
        self.persona = persona
    }

    @discardableResult
    public func add(
        _ kind: RunEventKind,
        title: String,
        detail: String = "",
        durationMs: Int? = nil,
        ok: Bool? = nil,
        metadata: [String: String] = [:]
    ) -> RunEvent {
        lock.lock()
        let event = RunEvent(
            seq: events.count + 1,
            kind: kind,
            title: title,
            detail: String(detail.prefix(4_000)),
            durationMs: durationMs,
            ok: ok,
            metadata: metadata
        )
        events.append(event)
        let callback = onEvent
        lock.unlock()
        callback?(event)
        return event
    }

    public func snapshot(
        status: RunStatus,
        model: String,
        replyPreview: String = "",
        promptTokens: Int = 0,
        completionTokens: Int = 0
    ) -> RunRecord {
        let snapshotEvents = lock.withLock { events }
        return RunRecord(
            id: id,
            threadID: threadID,
            persona: persona,
            status: status,
            model: model,
            startedAt: startedAt,
            finishedAt: status == .running ? nil : Date(),
            replyPreview: String(replyPreview.prefix(500)),
            promptTokens: promptTokens,
            completionTokens: completionTokens,
            events: snapshotEvents
        )
    }
}


/// 收集流式响应的部分文本,供失败/取消时持久化恢复。线程安全。
public final class StreamTextBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var text = ""

    public init() {}

    public func append(_ delta: String) {
        lock.withLock { text += delta }
    }

    public var value: String {
        lock.withLock { text }
    }
}


/// 收集本轮新增的工具调用/工具结果消息,成功后并入 checkpoint 供后续轮次回看。
public final class TurnTranscriptBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var messages: [ChatMessage] = []

    public init() {}

    public func append(_ message: ChatMessage) {
        lock.withLock { messages.append(message) }
    }

    public var value: [ChatMessage] {
        lock.withLock { messages }
    }
}
