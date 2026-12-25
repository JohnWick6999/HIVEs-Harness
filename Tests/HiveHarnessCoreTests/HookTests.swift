import Foundation
@testable import HiveHarnessCore
import Testing

private func writeHooks(_ json: String, in workspace: URL) throws {
    let dir = workspace.appendingPathComponent(".hive", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try json.write(to: dir.appendingPathComponent("hooks.json"), atomically: true, encoding: .utf8)
}

private func hooksJSON(_ hooks: String, enabled: Bool = true) -> String {
    """
    {"version":1,"enabled":\(enabled),"hooks":[\(hooks)]}
    """
}

private let hookStart = #"{"id":"start","event":"run.start","command":"echo start-hook"}"#
private let hookFinish = #"{"id":"finish","event":"run.finish","command":"echo finish-hook"}"#
private let hookTool = #"{"id":"tool","event":"tool.after","matcher":"write_file","command":"echo tool-hook"}"#
private let hookFile = #"{"id":"file","event":"file.write","matcher":"*.txt","command":"echo file-hook"}"#

@Suite("N6a 本地 Hooks", .serialized)
struct HookTests {
    @Test("配置加载/默认关闭/matcher glob/合法性校验")
    func configAndMatching() throws {
        let ws = FileManager.default.temporaryDirectory
            .appendingPathComponent("hive-hooks-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: ws) }
        let engine = HookEngine(workspace: ws)

        #expect(try engine.load() == .disabled)
        try writeHooks(hooksJSON([hookStart, hookTool, hookFile].joined(separator: ",")), in: ws)
        let loaded = try engine.load()
        #expect(loaded.enabled)
        #expect(loaded.hooks.count == 3)

        let disabledGlobal = try engine.matchingHooks(
            for: HookTrigger(event: .toolAfter, subjects: ["write_file"]), globallyEnabled: false
        )
        #expect(disabledGlobal.isEmpty)
        let toolHooks = try engine.matchingHooks(
            for: HookTrigger(event: .toolAfter, subjects: ["write_file"]), globallyEnabled: true
        )
        #expect(toolHooks.map(\.id) == ["tool"])
        let otherTool = try engine.matchingHooks(
            for: HookTrigger(event: .toolAfter, subjects: ["read_file"]), globallyEnabled: true
        )
        #expect(otherTool.isEmpty)
        let fileHooks = try engine.matchingHooks(
            for: HookTrigger(event: .fileWrite, subjects: ["Sources/App/Main.swift"]), globallyEnabled: true
        )
        #expect(fileHooks.isEmpty)
        let txtHooks = try engine.matchingHooks(
            for: HookTrigger(event: .fileWrite, subjects: ["notes.txt"]), globallyEnabled: true
        )
        #expect(txtHooks.map(\.id) == ["file"])

        #expect(HookEngine.glob("Sources/**/*.swift", matches: "Sources/App/Main.swift"))
        #expect(HookEngine.glob("Sources/**/*.swift", matches: "Sources/Main.swift"))
        #expect(!HookEngine.glob("Sources/**/*.swift", matches: "Tests/Main.swift"))
        #expect(HookEngine.glob("src/*.swift", matches: "src/a.swift"))
        #expect(!HookEngine.glob("src/*.swift", matches: "src/sub/a.swift"))

        // 文件 enabled=false → 不加载
        try writeHooks(hooksJSON(hookStart, enabled: false), in: ws)
        #expect(try engine.matchingHooks(for: HookTrigger(event: .runStart), globallyEnabled: true).isEmpty)

        for bad in [
            #"{"version":2,"enabled":true,"hooks":[]}"#,
            hooksJSON(#"{"id":"bad id","event":"run.start","command":"echo x"}"#),
            hooksJSON(#"{"id":"x","event":"nope","command":"echo x"}"#),
            hooksJSON(#"{"id":"x","event":"run.start","command":""}"#),
            hooksJSON([hookStart, hookStart].joined(separator: ",")),
        ] {
            try writeHooks(bad, in: ws)
            #expect(throws: HookConfigError.self) {
                _ = try engine.load()
            }
        }
    }

    @Test("AgentLoop: run.start/tool.after/file.write/run.finish hooks 执行并写台账")
    func agentLoopHooks() async throws {
        var config = AppConfig.default
        config.agent.hooksEnabled = true
        let fixture = try makeAgentFixture(
            responses: [
                LLMResponse(content: "", toolCalls: [ToolCall(name: "write_file", arguments: #"{"path":"note.txt","content":"hi"}"#)]),
                LLMResponse(content: "完成"),
            ],
            config: config
        )
        try writeHooks(hooksJSON([hookStart, hookTool, hookFile, hookFinish].joined(separator: ",")), in: fixture.workspace)
        let result = try await fixture.loop.invoke(message: "写文件")
        #expect(result.reply == "完成")

        let events = try fixture.store.listRuns(persona: "assistant", limit: 5).first?.events ?? []
        let hookEvents = events.filter { $0.kind == .hook }
        let ids = hookEvents.compactMap { $0.metadata["hook"] }
        #expect(Set(ids) == Set(["start", "tool", "file", "finish"]))
        #expect(hookEvents.allSatisfy { $0.ok == true })
        #expect(hookEvents.first { $0.metadata["hook"] == "start" }?.detail.contains("start-hook") == true)
        #expect(hookEvents.first { $0.metadata["hook"] == "tool" }?.detail.contains("tool-hook") == true)
        #expect(hookEvents.first { $0.metadata["hook"] == "file" }?.detail.contains("file-hook") == true)
        #expect(hookEvents.first { $0.metadata["hook"] == "finish" }?.detail.contains("finish-hook") == true)

        // 顺序:start 在 model 前,finish 在最后
        let firstModel = events.firstIndex { $0.kind == .model } ?? 0
        let startHook = events.firstIndex { $0.kind == .hook && $0.metadata["hook"] == "start" } ?? Int.max
        let finishHook = events.firstIndex { $0.kind == .hook && $0.metadata["hook"] == "finish" } ?? -1
        #expect(startHook < firstModel)
        #expect(finishHook > firstModel)
    }

    @Test("全局开关默认关闭时即使 hooks.json enabled 也不执行")
    func globallyDisabled() async throws {
        let fixture = try makeAgentFixture(responses: [LLMResponse(content: "完成")])
        try writeHooks(hooksJSON(hookStart), in: fixture.workspace)
        #expect(AppConfig.default.agent.hooksEnabled == false)
        _ = try await fixture.loop.invoke(message: "你好")
        let events = try fixture.store.listRuns(persona: "assistant", limit: 5).first?.events ?? []
        #expect(!events.contains { $0.kind == .hook })
    }

    @Test("Hook 命令需要审批: 写 approval 事件; 危险命令被策略拒绝且不执行")
    func hookApprovalAndPolicy() async throws {
        let approval = HookApprovalProbe(decisions: [.once])
        var config = AppConfig.default
        config.agent.hooksEnabled = true
        let fixture = try makeAgentFixture(
            responses: [
                LLMResponse(content: "", toolCalls: [ToolCall(name: "write_file", arguments: #"{"path":"note.txt","content":"hi"}"#)]),
                LLMResponse(content: "完成"),
            ],
            config: config,
            approvalHandler: approval.handler
        )
        let approveHook = #"{"id":"approve","event":"tool.after","matcher":"write_file","command":"whoami"}"#
        try writeHooks(hooksJSON(approveHook), in: fixture.workspace)
        _ = try await fixture.loop.invoke(message: "写文件")
        let events = try fixture.store.listRuns(persona: "assistant", limit: 5).first?.events ?? []
        let approvalEvent = events.first { $0.kind == .approval && $0.title == "hook:approve" }
        #expect(approvalEvent?.ok == true)
        #expect(approval.count == 1)
        #expect(events.contains { $0.kind == .hook && $0.metadata["hook"] == "approve" && $0.ok == true })

        // 危险命令(rm)被策略拒绝,hook 记 ok=false,不执行
        let denyFixture = try makeAgentFixture(
            responses: [
                LLMResponse(content: "", toolCalls: [ToolCall(name: "write_file", arguments: #"{"path":"x.txt","content":"x"}"#)]),
                LLMResponse(content: "完成"),
            ],
            config: config
        )
        let dangerHook = #"{"id":"danger","event":"file.write","matcher":"*.txt","command":"rm -rf /tmp/hive-hook-should-not-run"}"#
        try writeHooks(hooksJSON(dangerHook), in: denyFixture.workspace)
        _ = try await denyFixture.loop.invoke(message: "写文件")
        let dangerEvents = try denyFixture.store.listRuns(persona: "assistant", limit: 5).first?.events ?? []
        #expect(dangerEvents.contains { $0.kind == .hook && $0.metadata["hook"] == "danger" && $0.ok == false })
        #expect(!FileManager.default.fileExists(atPath: "/tmp/hive-hook-should-not-run"))
    }
}

private final class HookApprovalProbe: @unchecked Sendable {
    private let lock = NSLock()
    private var decisions: [ApprovalDecision]
    private var _count = 0
    init(decisions: [ApprovalDecision]) { self.decisions = decisions }
    var count: Int { lock.lock(); defer { lock.unlock() }; return _count }
    var handler: ApprovalHandler {
        { [self] request in self.next() }
    }

    private func next() -> ApprovalDecision {
        lock.lock()
        _count += 1
        let decision = decisions.isEmpty ? .reject : decisions.removeFirst()
        lock.unlock()
        return decision
    }
}
