import Foundation

public enum CapsuleError: Error, LocalizedError, Equatable {
    case invalidFormat(String)
    case missingFile(String)
    case invalidWorkspace(String)

    public var errorDescription: String? {
        switch self {
        case .invalidFormat(let reason): return "Handoff Capsule 格式无效: \(reason)"
        case .missingFile(let path): return "Capsule 文件不存在: \(path)"
        case .invalidWorkspace(let path): return "工作区不存在: \(path)"
        }
    }
}

/// 轻量凭据脱敏:用于 Capsule/控制面文本,避免把明显的 API Key/Bearer/密码写进交接文件。
public enum CapsuleRedactor {
    private static let patterns: [(String, String)] = [
        (#"(?i)(authorization\s*[:=]\s*bearer\s+)[A-Za-z0-9._\-]{8,}"#, "$1[REDACTED]"),
        (#"(?i)(bearer\s+)[A-Za-z0-9._\-]{16,}"#, "$1[REDACTED]"),
        (#"\bsk-[A-Za-z0-9_\-]{16,}"#, "[REDACTED]"),
        (#"\b(?:ghp|gho|ghu|ghs|ghr)_[A-Za-z0-9]{20,}"#, "[REDACTED]"),
        (#"\bgithub_pat_[A-Za-z0-9_]{20,}"#, "[REDACTED]"),
        (#"(?i)\b(api[_-]?key|access[_-]?token|secret|password)\s*[:=]\s*['"]?[^\s'"]{8,}"#, "$1=[REDACTED]"),
    ]

    public static func redact(_ text: String) -> String {
        var result = text
        for (pattern, replacement) in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            let range = NSRange(result.startIndex..<result.endIndex, in: result)
            result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: replacement)
        }
        return result
    }

    static func clip(_ text: String, _ limit: Int) -> String {
        guard text.count > limit else { return text }
        return String(text.prefix(limit)) + "…"
    }
}

public struct CapsuleMessage: Codable, Sendable, Equatable {
    /// user / assistant
    public var role: String
    public var text: String
    public var isContinuation: Bool?

    public init(role: String, text: String, isContinuation: Bool? = nil) {
        self.role = role
        self.text = text
        self.isContinuation = isContinuation
    }
}

/// DSH Task control plane 互通 JSON:`{sessionId, goal, plan, decisions, artifacts, updatedAt}`。
public struct CapsuleControl: Codable, Sendable, Equatable {
    public var goal: String
    public var plan: [String]
    public var decisions: [String]
    public var artifacts: [String]
    public var updatedAt: String?

    public init(
        goal: String = "", plan: [String] = [], decisions: [String] = [],
        artifacts: [String] = [], updatedAt: String? = nil
    ) {
        self.goal = goal
        self.plan = plan
        self.decisions = decisions
        self.artifacts = artifacts
        self.updatedAt = updatedAt
    }

    public var hasContent: Bool {
        !goal.isEmpty || !plan.isEmpty || !decisions.isEmpty || !artifacts.isEmpty
    }
}

/// HIVE Capsule:DSH Handoff 兼容的 Markdown 格式(可被 HIVE 导入续接;DSH 同格式可读)。
public struct HandoffCapsule: Codable, Sendable, Equatable {
    public static let maxChars = 12_000
    public static let goalLimit = 800
    public static let itemLimit = 500
    public static let maxItems = 12

    public var sourceSession: String
    public var workspace: String
    public var generatedAt: Date
    public var visibleEvents: Int
    public var logEvents: Int
    public var goal: String
    public var plan: [String]
    public var decisions: [String]
    public var artifacts: [String]
    public var messages: [CapsuleMessage]
    public var recentTools: [String]

    public init(
        sourceSession: String, workspace: String, generatedAt: Date = Date(),
        visibleEvents: Int = 0, logEvents: Int = 0,
        goal: String = "", plan: [String] = [], decisions: [String] = [], artifacts: [String] = [],
        messages: [CapsuleMessage] = [], recentTools: [String] = []
    ) {
        self.sourceSession = sourceSession
        self.workspace = workspace
        self.generatedAt = generatedAt
        self.visibleEvents = visibleEvents
        self.logEvents = logEvents
        self.goal = goal
        self.plan = plan
        self.decisions = decisions
        self.artifacts = artifacts
        self.messages = messages
        self.recentTools = recentTools
    }

    public var control: CapsuleControl {
        CapsuleControl(goal: goal, plan: plan, decisions: decisions, artifacts: artifacts)
    }

    private static func iso(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: date)
    }

    private static func parseISO(_ text: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: text) { return date }
        return ISO8601DateFormatter().date(from: text)
    }

    public func render() -> String {
        var lines: [String] = []
        lines.append("# Task handoff capsule")
        lines.append("")
        lines.append("- source session: \(sourceSession)")
        lines.append("- workspace: \(workspace)")
        lines.append("- generated: \(Self.iso(generatedAt))")
        lines.append("- visible events: \(visibleEvents) / log events: \(logEvents)")
        lines.append("")
        let goalText = CapsuleRedactor.clip(CapsuleRedactor.redact(goal), Self.goalLimit)
        let planItems = plan.prefix(Self.maxItems).map { CapsuleRedactor.clip(CapsuleRedactor.redact($0), Self.itemLimit) }
        let decisionItems = decisions.prefix(Self.maxItems).map { CapsuleRedactor.clip(CapsuleRedactor.redact($0), Self.itemLimit) }
        let artifactItems = artifacts.prefix(Self.maxItems).map { CapsuleRedactor.clip(CapsuleRedactor.redact($0), Self.itemLimit) }
        if !goalText.isEmpty || !planItems.isEmpty || !decisionItems.isEmpty || !artifactItems.isEmpty {
            lines.append("## Task control plane")
            lines.append("")
            if !goalText.isEmpty {
                lines.append("### Goal")
                lines.append("")
                lines.append(goalText)
                lines.append("")
            }
            if !planItems.isEmpty {
                lines.append("### Plan")
                lines.append("")
                for item in planItems { lines.append("- \(item)") }
                lines.append("")
            }
            if !decisionItems.isEmpty {
                lines.append("### Decisions")
                lines.append("")
                for item in decisionItems { lines.append("- \(item)") }
                lines.append("")
            }
            if !artifactItems.isEmpty {
                lines.append("### Artifacts")
                lines.append("")
                for item in artifactItems { lines.append("- \(item)") }
                lines.append("")
            }
        }
        lines.append("## Recent task conversation")
        lines.append("")
        if messages.isEmpty {
            lines.append("(no visible user or assistant text found)")
            lines.append("")
        } else {
            for message in messages {
                let label: String
                if message.role == "user" {
                    label = message.isContinuation == true ? "USER [prior handoff capsule]" : "USER"
                } else {
                    label = "ASSISTANT"
                }
                lines.append("### \(label)")
                lines.append("")
                lines.append(CapsuleRedactor.redact(message.text))
                lines.append("")
            }
        }
        if !recentTools.isEmpty {
            lines.append("## Recent tools invoked")
            lines.append("")
            for tool in recentTools.prefix(20) { lines.append("- \(CapsuleRedactor.redact(tool))") }
            lines.append("")
        }
        lines.append("## Continuation contract")
        lines.append("")
        lines.append("- This is a continuation of the source session, not a new task.")
        lines.append("- Read the workspace state before acting; do not repeat completed work.")
        lines.append("- Verify files, tests, and artifacts rather than trusting this capsule blindly.")
        lines.append("- If a detail is missing, refer to the old session log or ask the user.")
        lines.append("- The original session remains intact and is the audit source.")
        let body = lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        if body.count <= Self.maxChars { return body }
        return String(body.prefix(Self.maxChars - 1)) + "…"
    }

    public func continuationPrompt() -> String {
        """
        [Continuation handoff]
        This session was created as a clean continuation of session \(sourceSession).
        The task handoff capsule is saved as the source of truth in this conversation.

        \(render())

        Continue the task from the current workspace. First verify relevant files and state; do not redo work already marked complete. If the capsule is insufficient, inspect the source session or ask before guessing.
        """
    }

    /// 解析 DSH/HIVE 兼容的 Capsule Markdown(元数据/控制面/最近对话/最近工具)。
    public static func parse(_ markdown: String) throws -> HandoffCapsule {
        let normalized = markdown.replacingOccurrences(of: "\r\n", with: "\n")
        guard normalized.contains("# Task handoff capsule") else {
            throw CapsuleError.invalidFormat("缺少 # Task handoff capsule 标题")
        }
        var sourceSession = ""
        var workspace = ""
        var generatedAt = Date()
        var visibleEvents = 0
        var logEvents = 0
        for line in normalized.components(separatedBy: "\n") {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("- source session: ") {
                sourceSession = String(trimmed.dropFirst("- source session: ".count)).trimmingCharacters(in: .whitespaces)
            } else if trimmed.hasPrefix("- workspace: ") {
                workspace = String(trimmed.dropFirst("- workspace: ".count)).trimmingCharacters(in: .whitespaces)
            } else if trimmed.hasPrefix("- generated: ") {
                let value = String(trimmed.dropFirst("- generated: ".count)).trimmingCharacters(in: .whitespaces)
                generatedAt = parseISO(value) ?? Date()
            } else if trimmed.hasPrefix("- visible events: ") {
                let values = trimmed.components(separatedBy: CharacterSet.decimalDigits.inverted).filter { !$0.isEmpty }
                if values.count >= 2 {
                    visibleEvents = Int(values[0]) ?? 0
                    logEvents = Int(values[1]) ?? 0
                }
            }
        }
        guard !sourceSession.isEmpty else {
            throw CapsuleError.invalidFormat("缺少 source session 元数据")
        }
        // 按二级标题切段。
        let sections = splitSections(normalized)
        var goal = ""
        var plan: [String] = []
        var decisions: [String] = []
        var artifacts: [String] = []
        var messages: [CapsuleMessage] = []
        var tools: [String] = []
        if let controlSection = sections["Task control plane"] {
            let subsections = splitSubsections(controlSection)
            goal = (subsections["Goal"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            plan = bullets(in: subsections["Plan"] ?? "")
            decisions = bullets(in: subsections["Decisions"] ?? "")
            artifacts = bullets(in: subsections["Artifacts"] ?? "")
        }
        if let conversation = sections["Recent task conversation"] {
            let subsections = splitSubsections(conversation)
            // 保留原始顺序:按 ### 出现顺序解析。
            let chunks = ("\n" + conversation).components(separatedBy: "\n### ").dropFirst()
            for chunk in chunks {
                let lines = chunk.components(separatedBy: "\n")
                guard let header = lines.first else { continue }
                let label = header.trimmingCharacters(in: .whitespaces)
                let body = lines.dropFirst().joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
                if label.hasPrefix("USER") {
                    messages.append(CapsuleMessage(role: "user", text: body, isContinuation: label.contains("prior handoff capsule")))
                } else if label.hasPrefix("ASSISTANT") {
                    messages.append(CapsuleMessage(role: "assistant", text: body))
                }
            }
            _ = subsections
        }
        if let toolSection = sections["Recent tools invoked"] {
            tools = bullets(in: toolSection)
        }
        return HandoffCapsule(
            sourceSession: sourceSession, workspace: workspace, generatedAt: generatedAt,
            visibleEvents: visibleEvents, logEvents: logEvents,
            goal: goal, plan: plan, decisions: decisions, artifacts: artifacts,
            messages: messages, recentTools: tools
        )
    }

    // MARK: - Markdown parsing helpers

    private static func splitSections(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        let lines = text.components(separatedBy: "\n")
        var current: String?
        var buffer: [String] = []
        func flush() {
            if let current { result[current] = buffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        for line in lines {
            if line.hasPrefix("## ") {
                flush()
                current = String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces)
                buffer = []
            } else if current != nil {
                buffer.append(line)
            }
        }
        flush()
        return result
    }

    private static func splitSubsections(_ text: String) -> [String: String] {
        var result: [String: String] = [:]
        let lines = text.components(separatedBy: "\n")
        var current: String?
        var buffer: [String] = []
        func flush() {
            if let current { result[current] = buffer.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) }
        }
        for line in lines {
            if line.hasPrefix("### ") {
                flush()
                current = String(line.dropFirst(4)).trimmingCharacters(in: .whitespaces)
                buffer = []
            } else if current != nil {
                buffer.append(line)
            }
        }
        flush()
        return result
    }

    private static func bullets(in text: String) -> [String] {
        text.components(separatedBy: "\n").compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("- ") else { return nil }
            let item = String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            return item.isEmpty ? nil : item
        }
    }
}

public struct CapsuleExportResult: Sendable, Equatable {
    public let capsule: HandoffCapsule
    public let markdown: String
    public let path: String
    public let controlStatePath: String?
    public let dshPath: String?

    public init(capsule: HandoffCapsule, markdown: String, path: String, controlStatePath: String?, dshPath: String?) {
        self.capsule = capsule
        self.markdown = markdown
        self.path = path
        self.controlStatePath = controlStatePath
        self.dshPath = dshPath
    }
}

public struct ImportedCapsule: Sendable, Equatable {
    public let capsule: HandoffCapsule
    public let threadID: String
    public let prompt: String
    public let savedPath: String
    public let controlStatePath: String?

    public init(capsule: HandoffCapsule, threadID: String, prompt: String, savedPath: String, controlStatePath: String?) {
        self.capsule = capsule
        self.threadID = threadID
        self.prompt = prompt
        self.savedPath = savedPath
        self.controlStatePath = controlStatePath
    }
}

/// HIVE Capsule / DSH Handoff 服务:
/// - 导出:读取 HIVE 会话消息 + TaskPlan + 产物台账,渲染 DSH 兼容 Markdown;控制面 JSON 使用 DSH 状态命名
/// - 导入:解析 DSH/HIVE Capsule Markdown,新建 HIVE 线程(user 消息 = continuation prompt)并写入控制面
/// - 可选 `dshDirectory` 显式复制到 DSH home(不默认写入用户 DSH 目录)
public struct HandoffCapsuleService: Sendable {
    public let dataDirectory: URL
    public let artifactsDirectory: URL
    public let dshDirectory: URL?

    public init(dataDirectory: URL? = nil, artifactsDirectory: URL? = nil, dshDirectory: URL? = nil) {
        let base = dataDirectory ?? HandoffCapsuleService.defaultDataDirectory
        self.dataDirectory = base
        self.artifactsDirectory = artifactsDirectory ?? base.appendingPathComponent("artifacts", isDirectory: true)
        self.dshDirectory = dshDirectory
    }

    public static var defaultDataDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("HiveHarness", isDirectory: true)
    }

    private var capsulesDirectory: URL { dataDirectory.appendingPathComponent("capsules", isDirectory: true) }
    private var controlDirectory: URL { dataDirectory.appendingPathComponent("handoffs/state", isDirectory: true) }
    private var databaseURL: URL { dataDirectory.appendingPathComponent("agent.db") }

    public static func controlKey(for sessionID: String) -> String {
        let digest = ArtifactLedger.sha256(Data(sessionID.utf8))
        return String(digest.prefix(24))
    }

    public func writeControlState(_ control: CapsuleControl, sessionID: String, directory: URL? = nil) throws -> URL {
        var state = control
        state.updatedAt = ISO8601DateFormatter().string(from: Date())
        let dir = directory ?? controlDirectory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        struct Payload: Codable {
            let sessionId: String
            let goal: String
            let plan: [String]
            let decisions: [String]
            let artifacts: [String]
            let updatedAt: String?
        }
        let payload = Payload(
            sessionId: sessionID, goal: state.goal, plan: state.plan,
            decisions: state.decisions, artifacts: state.artifacts, updatedAt: state.updatedAt
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(payload)
        let file = dir.appendingPathComponent("\(Self.controlKey(for: sessionID)).json")
        try data.write(to: file, options: .atomic)
        return file
    }

    public func loadControlState(sessionID: String, directory: URL? = nil) -> CapsuleControl? {
        let file = (directory ?? controlDirectory).appendingPathComponent("\(Self.controlKey(for: sessionID)).json")
        guard let data = try? Data(contentsOf: file),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return nil }
        return CapsuleControl(
            goal: object["goal"] as? String ?? "",
            plan: object["plan"] as? [String] ?? [],
            decisions: object["decisions"] as? [String] ?? [],
            artifacts: object["artifacts"] as? [String] ?? [],
            updatedAt: object["updatedAt"] as? String
        )
    }

    // MARK: - Export

    public func exportCapsule(
        workspace: URL,
        threadID: String,
        persona: String = "assistant",
        goal: String? = nil,
        plan: [String]? = nil,
        decisions: [String] = [],
        extraArtifacts: [String] = [],
        now: Date = Date(),
        writeDSHCopy: Bool = false
    ) throws -> CapsuleExportResult {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: workspace.path, isDirectory: &isDir), isDir.boolValue else {
            throw CapsuleError.invalidWorkspace(workspace.path)
        }
        let store = try SQLiteStore(path: databaseURL.path)
        let history = (try? store.loadMessages(threadID: threadID, persona: persona)) ?? []
        // DSH 采样思路:最近 3 条 user + 5 条 assistant,按原始顺序;脱敏/截断。
        let visible = history.enumerated().compactMap { index, message -> (Int, CapsuleMessage)? in
            let text = message.content.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty, message.role == .user || message.role == .assistant else { return nil }
            return (index, CapsuleMessage(role: message.role == .user ? "user" : "assistant", text: CapsuleRedactor.clip(CapsuleRedactor.redact(text), 900)))
        }
        let users = visible.filter { $0.1.role == "user" }.suffix(3)
        let assistants = visible.filter { $0.1.role == "assistant" }.suffix(5)
        let selected = (users + assistants).sorted { $0.0 < $1.0 }.map(\.1)

        let taskPlan = (try? store.loadTaskPlan(threadID: threadID, persona: persona)) ?? .empty
        let planItems = plan ?? taskPlan.items.map(\.content)
        let derivedGoal: String
        if let goal {
            derivedGoal = goal
        } else if let inProgress = taskPlan.items.first(where: { $0.status == .inProgress }) {
            derivedGoal = inProgress.content
        } else {
            derivedGoal = taskPlan.items.first?.content ?? ""
        }
        let runs = (try? store.listRuns(threadID: threadID, persona: persona, limit: 20)) ?? []
        let logEvents = runs.reduce(0) { $0 + $1.events.count }
        var toolNames: [String] = []
        var seenTools = Set<String>()
        for run in runs.reversed() {
            for event in run.events where event.kind == .tool {
                if seenTools.insert(event.title).inserted { toolNames.append(event.title) }
            }
        }
        let ledger = ArtifactLedger(directory: artifactsDirectory)
        let records = ledger.list(threadID: threadID, limit: 20)
        var artifactItems: [String] = []
        for record in records.reversed() {
            artifactItems.append("\(record.path) (sha256:\(record.shortHash), v\(record.version))")
        }
        for path in extraArtifacts { artifactItems.append(path) }
        var uniqueArtifacts: [String] = []
        var seenArtifacts = Set<String>()
        for item in artifactItems where seenArtifacts.insert(item).inserted { uniqueArtifacts.append(item) }

        let capsule = HandoffCapsule(
            sourceSession: threadID,
            workspace: workspace.standardizedFileURL.path,
            generatedAt: now,
            visibleEvents: history.count,
            logEvents: logEvents,
            goal: derivedGoal,
            plan: planItems,
            decisions: decisions,
            artifacts: uniqueArtifacts,
            messages: selected,
            recentTools: Array(toolNames.suffix(20))
        )
        let markdown = capsule.render()
        try FileManager.default.createDirectory(at: capsulesDirectory, withIntermediateDirectories: true)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let filename = "handoff-\(formatter.string(from: now))-\(UUID().uuidString.prefix(8).lowercased()).md"
        let file = capsulesDirectory.appendingPathComponent(filename)
        try markdown.write(to: file, atomically: true, encoding: .utf8)
        let controlPath = try? writeControlState(capsule.control, sessionID: threadID)

        var dshCopy: String?
        if writeDSHCopy, let dshDirectory {
            let dshHandoffs = dshDirectory.appendingPathComponent("handoffs", isDirectory: true)
            try FileManager.default.createDirectory(at: dshHandoffs, withIntermediateDirectories: true)
            let copy = dshHandoffs.appendingPathComponent(filename)
            try markdown.write(to: copy, atomically: true, encoding: .utf8)
            _ = try? writeControlState(capsule.control, sessionID: threadID, directory: dshHandoffs.appendingPathComponent("state", isDirectory: true))
            dshCopy = copy.path
        }
        return CapsuleExportResult(
            capsule: capsule, markdown: markdown, path: file.path,
            controlStatePath: controlPath?.path, dshPath: dshCopy
        )
    }

    // MARK: - Import

    public func importCapsule(
        path: URL,
        workspace: URL,
        persona: String = "assistant",
        threadID: String? = nil,
        now: Date = Date()
    ) throws -> ImportedCapsule {
        guard let markdown = try? String(contentsOf: path, encoding: .utf8) else {
            throw CapsuleError.missingFile(path.path)
        }
        let capsule = try HandoffCapsule.parse(markdown)
        let sanitizedSource = capsule.sourceSession
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .joined()
        let shortSource = String(sanitizedSource.suffix(10))
        let newThread = threadID?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? threadID!.trimmingCharacters(in: .whitespacesAndNewlines)
            : "handoff_\(shortSource.isEmpty ? "dsh" : shortSource)_\(UUID().uuidString.prefix(8).lowercased())"
        let prompt = capsule.continuationPrompt()
        let store = try SQLiteStore(path: databaseURL.path)
        try store.saveMessages(threadID: newThread, persona: persona, messages: [.text(.user, prompt)])
        let title = "Handoff: " + String(capsule.goal.isEmpty ? capsule.sourceSession : capsule.goal).prefix(60)
        let session = SessionRecord(
            id: newThread,
            persona: persona,
            title: title,
            preview: String(prompt.prefix(160)),
            createdAt: now,
            updatedAt: now
        )
        try? store.upsertSession(session)
        let controlPath = try? writeControlState(HandoffCapsule(
            sourceSession: newThread, workspace: workspace.path,
            goal: capsule.goal, plan: capsule.plan, decisions: capsule.decisions, artifacts: capsule.artifacts
        ).control, sessionID: newThread)
        try? FileManager.default.createDirectory(at: capsulesDirectory, withIntermediateDirectories: true)
        let saved = capsulesDirectory.appendingPathComponent("imported-\(UUID().uuidString.prefix(8).lowercased())-\(path.lastPathComponent)")
        try? markdown.write(to: saved, atomically: true, encoding: .utf8)
        return ImportedCapsule(
            capsule: capsule, threadID: newThread, prompt: prompt,
            savedPath: saved.path, controlStatePath: controlPath?.path
        )
    }

    public func listCapsules() -> [URL] {
        var urls: [URL] = []
        if let files = try? FileManager.default.contentsOfDirectory(at: capsulesDirectory, includingPropertiesForKeys: [.contentModificationDateKey]) {
            urls.append(contentsOf: files.filter { $0.pathExtension.lowercased() == "md" })
        }
        return urls.sorted { $0.lastPathComponent > $1.lastPathComponent }
    }
}
