import Foundation
@testable import HiveHarnessCore
import Testing

private func automationUTC() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(secondsFromGMT: 0)!
    return calendar
}

private func automationDate(_ year: Int, _ month: Int, _ day: Int, _ hour: Int, _ minute: Int) -> Date {
    automationUTC().date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
}

private func writeAutomations(_ json: String, in workspace: URL) throws {
    let dir = workspace.appendingPathComponent(".hive", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try json.write(to: dir.appendingPathComponent("automations.json"), atomically: true, encoding: .utf8)
}

private func runAutomationGit(_ root: URL, _ args: [String]) throws -> Int32 {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/git")
    process.arguments = ["-C", root.path] + args
    process.standardOutput = Pipe()
    process.standardError = Pipe()
    try process.run()
    process.waitUntilExit()
    return process.terminationStatus
}

private struct AutomationFixture {
    let root: URL
    let workspace: URL
    let stateURL: URL

    init() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("hive-automation-test-\(UUID().uuidString)", isDirectory: true)
        workspace = root.appendingPathComponent("workspace", isDirectory: true)
        stateURL = root.appendingPathComponent("state/state.json")
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
    }

    func scheduler() -> AutomationScheduler {
        AutomationScheduler(workspace: workspace, stateURL: stateURL, calendar: automationUTC())
    }

    func write(_ relative: String, _ content: String) throws {
        let url = workspace.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try content.write(to: url, atomically: true, encoding: .utf8)
    }

    func cleanup() { try? FileManager.default.removeItem(at: root) }
}

@Suite("N6b 本地 Automations", .serialized)
struct AutomationTests {
    @Test("Cron 5 段解析: 工作日 9 点/步进/列表/周日映射/非法拒绝")
    func cronParsing() throws {
        let weekday9 = try #require(CronExpression("0 9 * * 1-5"))
        let monday = automationDate(2026, 12, 28, 9, 0) // Monday
        let sunday = automationDate(2026, 12, 27, 9, 0)
        #expect(weekday9.matches(monday, calendar: automationUTC()))
        #expect(!weekday9.matches(sunday, calendar: automationUTC()))
        #expect(!weekday9.matches(automationDate(2026, 12, 28, 9, 1), calendar: automationUTC()))
        #expect(!weekday9.matches(automationDate(2026, 12, 28, 10, 0), calendar: automationUTC()))

        let step = try #require(CronExpression("*/15 * * * *"))
        #expect(step.matches(automationDate(2026, 12, 28, 0, 45), calendar: automationUTC()))
        #expect(!step.matches(automationDate(2026, 12, 28, 0, 46), calendar: automationUTC()))
        let list = try #require(CronExpression("5,10 8,20 * * *"))
        #expect(list.matches(automationDate(2026, 12, 28, 20, 10), calendar: automationUTC()))
        #expect(!list.matches(automationDate(2026, 12, 28, 20, 15), calendar: automationUTC()))
        let sunday7 = try #require(CronExpression("0 9 * * 7"))
        #expect(sunday7.matches(sunday, calendar: automationUTC()))

        for bad in ["", "* * * *", "60 * * * *", "* 24 * * *", "0 0 0 * *", "0 0 * 13 *", "* * * * 8", "a b c d e", "*/0 * * * *"] {
            #expect(CronExpression(bad) == nil, "should reject cron: \(bad)")
        }
    }

    @Test("配置校验: 三种 trigger/必填字段/非法拒绝")
    func configurationValidation() throws {
        let fixture = try AutomationFixture()
        defer { fixture.cleanup() }
        try writeAutomations("""
        {"version":1,"enabled":true,"automations":[
          {"id":"daily","trigger":"schedule","cron":"0 9 * * 1-5","prompt":"总结仓库状态"},
          {"id":"watch","trigger":"file","path":"Sources/**/*.swift","prompt":"检查风险"},
          {"id":"commit","trigger":"gitHook","event":"post-commit","prompt":"提交后检查"}
        ]}
        """, in: fixture.workspace)
        let config = try fixture.scheduler().loadConfiguration()
        #expect(config.enabled)
        #expect(config.automations.map(\.id) == ["daily", "watch", "commit"])

        for bad in [
            #"{"version":2,"enabled":true,"automations":[]}"#,
            #"{"version":1,"enabled":true,"automations":[{"id":"x","trigger":"schedule","prompt":"p"}]}"#,
            #"{"version":1,"enabled":true,"automations":[{"id":"x","trigger":"file","path":"../a","prompt":"p"}]}"#,
            #"{"version":1,"enabled":true,"automations":[{"id":"x","trigger":"gitHook","event":"pre-push","prompt":"p"}]}"#,
            #"{"version":1,"enabled":true,"automations":[{"id":"x","trigger":"nope","prompt":"p"}]}"#,
            #"{"version":1,"enabled":true,"automations":[{"id":"x","trigger":"schedule","cron":"0 9 * * *","prompt":"p"},{"id":"x","trigger":"schedule","cron":"0 9 * * *","prompt":"p"}]}"#,
        ] {
            try writeAutomations(bad, in: fixture.workspace)
            #expect(throws: AutomationError.self) {
                _ = try fixture.scheduler().loadConfiguration()
            }
        }
    }

    @Test("schedule tick: 同一分钟去重、跨日再次触发、全局/文件开关关闭不触发、状态持久化")
    func scheduleTick() throws {
        let fixture = try AutomationFixture()
        defer { fixture.cleanup() }
        try writeAutomations("""
        {"version":1,"enabled":true,"automations":[
          {"id":"daily","trigger":"schedule","cron":"0 9 * * 1-5","prompt":"总结"}
        ]}
        """, in: fixture.workspace)
        var scheduler = fixture.scheduler()
        let monday = automationDate(2026, 12, 28, 9, 0)
        #expect(try scheduler.tick(now: monday, globallyEnabled: false).isEmpty)
        let first = try scheduler.tick(now: monday, globallyEnabled: true)
        #expect(first.map(\.automation.id) == ["daily"])
        #expect(first.first?.reason.hasPrefix("cron ") == true)
        #expect(try scheduler.tick(now: monday.addingTimeInterval(30), globallyEnabled: true).isEmpty)
        #expect(try scheduler.tick(now: automationDate(2026, 12, 28, 9, 1), globallyEnabled: true).isEmpty)
        // 重新创建 scheduler 从状态文件恢复:同一分钟仍去重
        var reloaded = fixture.scheduler()
        #expect(try reloaded.tick(now: monday.addingTimeInterval(10), globallyEnabled: true).isEmpty)
        let tuesday = try reloaded.tick(now: automationDate(2026, 12, 29, 9, 0), globallyEnabled: true)
        #expect(tuesday.map(\.automation.id) == ["daily"])

        try writeAutomations("""
        {"version":1,"enabled":false,"automations":[
          {"id":"daily","trigger":"schedule","cron":"0 9 * * 1-5","prompt":"总结"}
        ]}
        """, in: fixture.workspace)
        #expect(try scheduler.tick(now: automationDate(2026, 12, 30, 9, 0), globallyEnabled: true).isEmpty)
    }

    @Test("file 触发: 首轮基线不触发; 匹配文件变更才触发; 非匹配忽略")
    func fileTick() throws {
        let fixture = try AutomationFixture()
        defer { fixture.cleanup() }
        try fixture.write("Sources/A.swift", "let a = 1")
        try fixture.write("README.md", "readme")
        try writeAutomations("""
        {"version":1,"enabled":true,"automations":[
          {"id":"watch","trigger":"file","path":"Sources/**/*.swift","prompt":"检查 Swift"}
        ]}
        """, in: fixture.workspace)
        var scheduler = fixture.scheduler()
        #expect(try scheduler.tick(now: Date(), globallyEnabled: true).isEmpty, "first tick establishes baseline")
        // AppState 每次 tick 都新建 scheduler:基线必须持久化,不能用同一实例的内存状态。
        var persisted = fixture.scheduler()
        #expect(try persisted.tick(now: Date(), globallyEnabled: true).isEmpty)
        try fixture.write("Sources/A.swift", "let a = 2")
        let changed = try persisted.tick(now: Date(), globallyEnabled: true)
        scheduler = persisted
        #expect(changed.map(\.automation.id) == ["watch"])
        #expect(try scheduler.tick(now: Date(), globallyEnabled: true).isEmpty)
        try fixture.write("README.md", "changed non-matching")
        #expect(try scheduler.tick(now: Date(), globallyEnabled: true).isEmpty)
        try fixture.write("Sources/New.swift", "let b = 3")
        #expect(try scheduler.tick(now: Date(), globallyEnabled: true).map(\.automation.id) == ["watch"])
    }

    @Test("gitHook 触发: 基线后 HEAD 变化触发; 无仓库不触发")
    func gitTick() throws {
        let fixture = try AutomationFixture()
        defer { fixture.cleanup() }
        try writeAutomations("""
        {"version":1,"enabled":true,"automations":[
          {"id":"after-commit","trigger":"gitHook","event":"post-commit","prompt":"检查提交"}
        ]}
        """, in: fixture.workspace)
        var scheduler = fixture.scheduler()
        // 非 git 仓库: 不触发
        #expect(try scheduler.tick(now: Date(), globallyEnabled: true).isEmpty)

        _ = try runAutomationGit(fixture.workspace, ["init", "-q"])
        _ = try runAutomationGit(fixture.workspace, ["config", "user.email", "hive-test@example.invalid"])
        _ = try runAutomationGit(fixture.workspace, ["config", "user.name", "HIVE Test"])
        try fixture.write("a.txt", "one")
        _ = try runAutomationGit(fixture.workspace, ["add", "a.txt"])
        _ = try runAutomationGit(fixture.workspace, ["commit", "-q", "-m", "one"])
        #expect(try scheduler.tick(now: Date(), globallyEnabled: true).isEmpty, "baseline commit should not trigger")
        // 新实例从状态文件恢复基线
        var persisted = fixture.scheduler()
        try fixture.write("a.txt", "two")
        _ = try runAutomationGit(fixture.workspace, ["add", "a.txt"])
        _ = try runAutomationGit(fixture.workspace, ["commit", "-q", "-m", "two"])
        let triggers = try persisted.tick(now: Date(), globallyEnabled: true)
        scheduler = persisted
        #expect(triggers.map(\.automation.id) == ["after-commit"])
        #expect(try scheduler.tick(now: Date(), globallyEnabled: true).isEmpty)
    }

    @Test("recordRun: 持久化 lastRun + audit.jsonl 追加")
    func auditRecord() throws {
        let fixture = try AutomationFixture()
        defer { fixture.cleanup() }
        var scheduler = fixture.scheduler()
        let record = AutomationRunRecord(
            automationID: "daily", trigger: "cron", startedAt: Date(timeIntervalSince1970: 1_800_000_000),
            durationMs: 123, status: "completed", detail: "done", runID: "run-abc"
        )
        scheduler.recordRun(record)
        let reloaded = fixture.scheduler()
        #expect(reloaded.state.lastRuns["daily"] == record)
        let auditURL = fixture.stateURL.deletingLastPathComponent().appendingPathComponent("audit.jsonl")
        let text = try String(contentsOf: auditURL, encoding: .utf8)
        #expect(text.contains("\"automationID\":\"daily\""))
        #expect(text.contains("\"runID\":\"run-abcd\"") == false)
        #expect(text.contains("run-abc"))
        let second = AutomationRunRecord(
            automationID: "daily", trigger: "manual", startedAt: Date(), durationMs: 1, status: "completed", detail: "2"
        )
        scheduler.recordRun(second)
        let lines = try String(contentsOf: auditURL, encoding: .utf8).split(separator: "\n")
        #expect(lines.count == 2)
    }

    @Test("旧配置缺少 automationsEnabled 默认关闭")
    func configDefaultOff() throws {
        let legacy = try JSONDecoder().decode(AppConfig.Agent.self, from: Data("{}".utf8))
        #expect(legacy.automationsEnabled == false)
    }
}
