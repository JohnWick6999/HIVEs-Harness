import CryptoKit
import Foundation

/// N6b: 本地 Automations(定时 / 文件变更 / Git commit 触发)。
/// 不依赖云;默认关闭;由 AppState 本地循环扫描触发,执行时只读工具集。
public struct AutomationDefinition: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    /// schedule / file / gitHook
    public var trigger: String
    /// schedule: 5 段 cron(分 时 日 月 周)
    public var cron: String?
    /// file: 工作区相对路径 glob
    public var path: String?
    /// gitHook: 仅支持 post-commit(通过监听 HEAD 变化实现,不修改仓库 hooks)
    public var event: String?
    public var prompt: String
    public var persona: String?
    public var enabled: Bool
    public var description: String?

    public init(
        id: String,
        name: String? = nil,
        trigger: String,
        cron: String? = nil,
        path: String? = nil,
        event: String? = nil,
        prompt: String,
        persona: String? = nil,
        enabled: Bool = true,
        description: String? = nil
    ) {
        self.id = id
        self.name = name ?? id
        self.trigger = trigger
        self.cron = cron
        self.path = path
        self.event = event
        self.prompt = prompt
        self.persona = persona
        self.enabled = enabled
        self.description = description
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, trigger, cron, path, event, prompt, persona, enabled, description
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? id
        trigger = try c.decode(String.self, forKey: .trigger)
        cron = try c.decodeIfPresent(String.self, forKey: .cron)
        path = try c.decodeIfPresent(String.self, forKey: .path)
        event = try c.decodeIfPresent(String.self, forKey: .event)
        prompt = try c.decode(String.self, forKey: .prompt)
        persona = try c.decodeIfPresent(String.self, forKey: .persona)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        description = try c.decodeIfPresent(String.self, forKey: .description)
    }

    public var triggerSummary: String {
        switch trigger {
        case "schedule": return "cron \(cron ?? "?")"
        case "file": return "文件变更 \(path ?? "?")"
        case "gitHook": return "git \(event ?? "post-commit")"
        default: return trigger
        }
    }
}

public struct AutomationConfiguration: Codable, Sendable, Equatable {
    public static let relativePath = ".hive/automations.json"
    public static let disabled = AutomationConfiguration(version: 1, enabled: false, automations: [])

    public var version: Int
    public var enabled: Bool
    public var automations: [AutomationDefinition]

    public init(version: Int = 1, enabled: Bool = false, automations: [AutomationDefinition] = []) {
        self.version = version
        self.enabled = enabled
        self.automations = automations
    }

    private enum CodingKeys: String, CodingKey {
        case version, enabled, automations
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = try c.decodeIfPresent(Int.self, forKey: .version) ?? 1
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? false
        automations = try c.decodeIfPresent([AutomationDefinition].self, forKey: .automations) ?? []
    }
}

public enum AutomationError: Error, LocalizedError, Equatable {
    case invalid(String)
    public var errorDescription: String? {
        switch self {
        case .invalid(let reason): return "Automations 配置无效: \(reason)"
        }
    }
}

public struct AutomationRunRecord: Codable, Sendable, Equatable {
    public var automationID: String
    public var trigger: String
    public var startedAt: Date
    public var durationMs: Int
    public var status: String
    public var detail: String
    public var runID: String?

    public init(
        automationID: String,
        trigger: String,
        startedAt: Date,
        durationMs: Int,
        status: String,
        detail: String,
        runID: String? = nil
    ) {
        self.automationID = automationID
        self.trigger = trigger
        self.startedAt = startedAt
        self.durationMs = durationMs
        self.status = status
        self.detail = detail
        self.runID = runID
    }
}

public struct AutomationRuntimeState: Codable, Sendable, Equatable {
    public var lastScheduledSlots: [String: String]
    public var fileSnapshots: [String: String]
    public var gitHeads: [String: String]
    public var lastRuns: [String: AutomationRunRecord]

    public static let empty = AutomationRuntimeState(
        lastScheduledSlots: [:], fileSnapshots: [:], gitHeads: [:], lastRuns: [:]
    )

    public init(
        lastScheduledSlots: [String: String] = [:],
        fileSnapshots: [String: String] = [:],
        gitHeads: [String: String] = [:],
        lastRuns: [String: AutomationRunRecord] = [:]
    ) {
        self.lastScheduledSlots = lastScheduledSlots
        self.fileSnapshots = fileSnapshots
        self.gitHeads = gitHeads
        self.lastRuns = lastRuns
    }

    private enum CodingKeys: String, CodingKey {
        case lastScheduledSlots, fileSnapshots, gitHeads, lastRuns
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        lastScheduledSlots = try c.decodeIfPresent([String: String].self, forKey: .lastScheduledSlots) ?? [:]
        fileSnapshots = try c.decodeIfPresent([String: String].self, forKey: .fileSnapshots) ?? [:]
        gitHeads = try c.decodeIfPresent([String: String].self, forKey: .gitHeads) ?? [:]
        lastRuns = try c.decodeIfPresent([String: AutomationRunRecord].self, forKey: .lastRuns) ?? [:]
    }
}

public struct AutomationTrigger: Sendable, Equatable, Identifiable {
    public let id: String
    public let automation: AutomationDefinition
    public let reason: String
    public let at: Date

    public init(automation: AutomationDefinition, reason: String, at: Date) {
        self.id = automation.id
        self.automation = automation
        self.reason = reason
        self.at = at
    }
}

/// 5 段 cron 解析与匹配(分 时 日 月 周);周 0/7 都表示周日。
/// 只支持标准数值/范围/列表/步进,不支持名称与宏。按传入 Calendar 时区匹配。
public struct CronExpression: Sendable, Equatable {
    let minutes: Set<Int>
    let hours: Set<Int>
    let days: Set<Int>
    let months: Set<Int>
    let weekdays: Set<Int>

    public init?(_ raw: String) {
        let fields = raw.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard fields.count == 5 else { return nil }
        guard let minutes = Self.parse(fields[0], range: 0...59),
              let hours = Self.parse(fields[1], range: 0...23),
              let days = Self.parse(fields[2], range: 1...31),
              let months = Self.parse(fields[3], range: 1...12),
              let weekdaysRaw = Self.parse(fields[4], range: 0...7)
        else { return nil }
        self.minutes = minutes
        self.hours = hours
        self.days = days
        self.months = months
        self.weekdays = Set(weekdaysRaw.map { $0 == 7 ? 0 : $0 })
    }

    public func matches(_ date: Date, calendar: Calendar = .current) -> Bool {
        let parts = calendar.dateComponents([.minute, .hour, .day, .month, .weekday], from: date)
        guard let minute = parts.minute, let hour = parts.hour,
              let day = parts.day, let month = parts.month,
              let weekday = parts.weekday
        else { return false }
        // Calendar.weekday: 1=Sun...7=Sat → cron 0=Sun...6=Sat
        let cronWeekday = weekday - 1
        return minutes.contains(minute) && hours.contains(hour) && days.contains(day)
            && months.contains(month) && weekdays.contains(cronWeekday)
    }

    private static func parse(_ field: String, range: ClosedRange<Int>) -> Set<Int>? {
        guard !field.isEmpty else { return nil }
        var result = Set<Int>()
        for part in field.split(separator: ",", omittingEmptySubsequences: false) {
            guard !part.isEmpty else { return nil }
            let pieces = part.split(separator: "/", omittingEmptySubsequences: false)
            guard pieces.count <= 2 else { return nil }
            let base = String(pieces[0])
            let step = pieces.count == 2 ? Int(pieces[1]) : 1
            guard let step, step > 0 else { return nil }
            let bounds: [Int]
            if base == "*" {
                bounds = Array(range)
            } else if base.contains("-") {
                let pair = base.split(separator: "-", omittingEmptySubsequences: false)
                guard pair.count == 2, let lo = Int(pair[0]), let hi = Int(pair[1]),
                      range.contains(lo), range.contains(hi), lo <= hi else { return nil }
                bounds = Array(lo...hi)
            } else {
                guard let value = Int(base), range.contains(value) else { return nil }
                bounds = [value]
            }
            var index = 0
            for value in bounds {
                if index % step == 0 { result.insert(value) }
                index += 1
            }
        }
        return result.isEmpty ? nil : result
    }
}

/// 本地 Automations 调度器:读取配置/状态,按 tick 检查 cron/文件/Git HEAD 变化。
/// 不启动线程、不调用模型;AppState 负责周期调用并把触发的 automation 交给 AgentLoop。
public struct AutomationScheduler: Sendable {
    public let workspace: URL
    public let stateURL: URL
    public let auditURL: URL
    public let calendar: Calendar
    public private(set) var state: AutomationRuntimeState

    public init(
        workspace: URL,
        stateURL: URL? = nil,
        calendar: Calendar = .current
    ) {
        self.workspace = workspace
        let resolvedState = stateURL ?? Self.defaultStateURL(workspace: workspace)
        self.stateURL = resolvedState
        self.auditURL = resolvedState.deletingLastPathComponent().appendingPathComponent("audit.jsonl")
        self.calendar = calendar
        self.state = Self.loadState(stateURL: resolvedState)
    }

    public static func defaultStateURL(workspace: URL) -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let digest = SHA256.hash(data: Data(workspace.path.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return base.appendingPathComponent("HiveHarness/automations/state-\(digest).json")
    }

    public func loadConfiguration() throws -> AutomationConfiguration {
        let file = workspace.appendingPathComponent(AutomationConfiguration.relativePath)
        guard FileManager.default.fileExists(atPath: file.path) else { return .disabled }
        let data: Data
        do { data = try Data(contentsOf: file) } catch {
            throw AutomationError.invalid("无法读取 .hive/automations.json: \(error.localizedDescription)")
        }
        let config: AutomationConfiguration
        do { config = try JSONDecoder().decode(AutomationConfiguration.self, from: data) } catch {
            throw AutomationError.invalid("JSON 解析失败: \(error.localizedDescription)")
        }
        try Self.validate(config)
        return config
    }

    static func validate(_ config: AutomationConfiguration) throws {
        guard config.version == 1 else { throw AutomationError.invalid("仅支持 version=1") }
        guard config.automations.count <= 16 else { throw AutomationError.invalid("automations 最多 16 条") }
        var ids = Set<String>()
        for item in config.automations {
            let id = item.id.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !id.isEmpty, id.count <= 64,
                  id.range(of: #"^[A-Za-z0-9._-]+$"#, options: .regularExpression) != nil,
                  ids.insert(id).inserted
            else { throw AutomationError.invalid("automation id 无效或重复: \(item.id)") }
            let prompt = item.prompt.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !prompt.isEmpty, prompt.count <= 8_000 else {
                throw AutomationError.invalid("automation \(id) 的 prompt 为空或超过 8000 字符")
            }
            switch item.trigger {
            case "schedule":
                guard let cron = item.cron, CronExpression(cron) != nil else {
                    throw AutomationError.invalid("automation \(id) 的 cron 无效(需 5 段标准 cron)")
                }
            case "file":
                guard let path = item.path, !path.isEmpty, !path.hasPrefix("/"),
                      !path.split(separator: "/", omittingEmptySubsequences: false).contains(".."),
                      path.count <= 300
                else { throw AutomationError.invalid("automation \(id) 的 file path 无效(需工作区相对 glob)") }
            case "gitHook":
                let event = item.event ?? "post-commit"
                guard event == "post-commit" else {
                    throw AutomationError.invalid("automation \(id) 仅支持 gitHook event=post-commit(通过监听 HEAD 变化)")
                }
            default:
                throw AutomationError.invalid("automation \(id) 的 trigger 无效(可用 schedule/file/gitHook)")
            }
            if let persona = item.persona, persona.count > 100 {
                throw AutomationError.invalid("automation \(id) 的 persona 过长")
            }
        }
    }

    /// 检查当前时刻应触发的 automations,并更新/持久化状态。
    /// 首次运行时文件/Git 触发器只建立基线,不立即触发;之后变化才触发。
    public mutating func tick(now: Date = Date(), globallyEnabled: Bool) throws -> [AutomationTrigger] {
        guard globallyEnabled else { return [] }
        let config = try loadConfiguration()
        guard config.enabled else { return [] }
        var triggers: [AutomationTrigger] = []
        var stateChanged = false
        let slotKey = Self.slotKey(now, calendar: calendar)

        for item in config.automations where item.enabled {
            switch item.trigger {
            case "schedule":
                guard let cron = item.cron.flatMap(CronExpression.init) else { continue }
                guard cron.matches(now, calendar: calendar) else { continue }
                if state.lastScheduledSlots[item.id] != slotKey {
                    state.lastScheduledSlots[item.id] = slotKey
                    stateChanged = true
                    triggers.append(AutomationTrigger(automation: item, reason: "cron \(item.cron ?? "")", at: now))
                }
            case "file":
                guard let pattern = item.path else { continue }
                let snapshot = Self.fileSnapshot(workspace: workspace, pattern: pattern)
                if let previous = state.fileSnapshots[item.id] {
                    if previous != snapshot {
                        state.fileSnapshots[item.id] = snapshot
                        stateChanged = true
                        triggers.append(AutomationTrigger(automation: item, reason: "file \(pattern)", at: now))
                    }
                } else {
                    state.fileSnapshots[item.id] = snapshot
                    stateChanged = true
                }
            case "gitHook":
                guard let head = Self.gitHead(workspace: workspace) else { continue }
                if let previous = state.gitHeads[item.id] {
                    if previous != head {
                        state.gitHeads[item.id] = head
                        stateChanged = true
                        triggers.append(AutomationTrigger(automation: item, reason: "git post-commit \(head.prefix(8))", at: now))
                    }
                } else {
                    state.gitHeads[item.id] = head
                    stateChanged = true
                }
            default:
                continue
            }
        }
        if stateChanged { try? saveState() }
        return triggers
    }

    /// 记录一次实际执行(供 AppState 写入运行结果与审计)。
    public mutating func recordRun(_ record: AutomationRunRecord) {
        state.lastRuns[record.automationID] = record
        try? saveState()
        try? appendAudit(record)
    }

    private mutating func saveState() throws {
        try FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(state).write(to: stateURL, options: .atomic)
    }

    private func appendAudit(_ record: AutomationRunRecord) throws {
        try FileManager.default.createDirectory(at: auditURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var data = try encoder.encode(record)
        data.append(0x0A)
        if !FileManager.default.fileExists(atPath: auditURL.path) {
            FileManager.default.createFile(atPath: auditURL.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: auditURL)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }

    private static func loadState(stateURL: URL) -> AutomationRuntimeState {
        guard let data = try? Data(contentsOf: stateURL),
              let state = try? JSONDecoder().decode(AutomationRuntimeState.self, from: data)
        else { return .empty }
        return state
    }

    static func slotKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(format: "%04d-%02d-%02d-%02d-%02d",
                      parts.year ?? 0, parts.month ?? 0, parts.day ?? 0, parts.hour ?? 0, parts.minute ?? 0)
    }

    static func fileSnapshot(workspace: URL, pattern: String) -> String {
        let root = URL(fileURLWithPath: WorkspaceCheckpointStore.realPath(workspace.path))
        let ignored: Set<String> = [
            ".git", ".build", ".swiftpm", "node_modules", "vendor", "dist", "build",
            "target", "Pods", "DerivedData", ".venv", "venv", ".next", ".gradle",
            "coverage", ".idea", "out",
        ]
        var entries: [String] = []
        func walk(_ dir: URL, depth: Int) {
            guard depth <= 12, entries.count < 2_000 else { return }
            guard let children = try? FileManager.default.contentsOfDirectory(
                at: dir, includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey],
                options: []
            ) else { return }
            for child in children.sorted(by: { $0.path < $1.path }) {
                let name = child.lastPathComponent
                if name.hasPrefix(".") { continue }
                let vals = try? child.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey])
                if vals?.isSymbolicLink == true { continue }
                if vals?.isDirectory == true {
                    if ignored.contains(name) { continue }
                    walk(child, depth: depth + 1)
                } else if vals?.isRegularFile == true {
                    let real = WorkspaceCheckpointStore.realPath(child.path)
                    guard real.hasPrefix(root.path + "/") else { continue }
                    let relative = String(real.dropFirst(root.path.count + 1))
                    guard HookEngine.glob(pattern, matches: relative) else { continue }
                    guard let data = try? Data(contentsOf: child) else { continue }
                    let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
                    entries.append(relative + ":" + digest)
                    if entries.count >= 2_000 { return }
                }
            }
        }
        walk(root, depth: 0)
        let joined = entries.sorted().joined(separator: "\n")
        return SHA256.hash(data: Data(joined.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    static func gitHead(workspace: URL) -> String? {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
        process.arguments = ["-C", workspace.path, "rev-parse", "--verify", "HEAD"]
        let out = Pipe()
        process.standardOutput = out
        process.standardError = Pipe()
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        let head = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return head.isEmpty ? nil : head
    }
}
