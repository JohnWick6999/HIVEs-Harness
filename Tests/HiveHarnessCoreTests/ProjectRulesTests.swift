import Foundation
@testable import HiveHarnessCore
import Testing

private func projectRulesWorkspace() throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("hive-rules-test-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private func writeRule(_ relative: String, _ content: String, in root: URL) throws {
    let url = root.appendingPathComponent(relative)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try content.write(to: url, atomically: true, encoding: .utf8)
}

@Suite("项目规则层级（N2）")
struct ProjectRulesTests {
    @Test("加载顺序: 目录越深越优先, 同目录 .hive/rules > HIVE > AGENTS > CLAUDE")
    func precedenceOrder() throws {
        let root = try projectRulesWorkspace()
        defer { try? FileManager.default.removeItem(at: root) }
        try writeRule("CLAUDE.md", "root-claude", in: root)
        try writeRule("AGENTS.md", "root-agents", in: root)
        try writeRule("HIVE.md", "root-hive", in: root)
        try writeRule(".hive/rules/01-style.md", "root-hive-rule", in: root)
        try writeRule("Sources/App/AGENTS.md", "nested-agents", in: root)
        try writeRule("Sources/App/.hive/rules/local.md", "nested-hive-rule", in: root)
        try writeRule("node_modules/pkg/AGENTS.md", "should-be-ignored", in: root)
        try writeRule(".git/AGENTS.md", "should-be-ignored-git", in: root)

        // 指向工作区外的 symlink 规则必须跳过。
        let outside = FileManager.default.temporaryDirectory
            .appendingPathComponent("hive-rules-outside-\(UUID().uuidString).md")
        try "outside-secret-rule".write(to: outside, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: outside) }
        let symlink = root.appendingPathComponent("Sources/App/CLAUDE.md")
        try FileManager.default.createSymbolicLink(at: symlink, withDestinationURL: outside)

        let snapshot = ProjectRulesLoader.load(workspace: root)
        #expect(snapshot.documents.map(\.path) == [
            "CLAUDE.md", "AGENTS.md", "HIVE.md", ".hive/rules/01-style.md",
            "Sources/App/AGENTS.md", "Sources/App/.hive/rules/local.md",
        ])
        #expect(snapshot.documents.map(\.kind) == [
            "CLAUDE.md", "AGENTS.md", "HIVE.md", ".hive/rules", "AGENTS.md", ".hive/rules",
        ])
        #expect(snapshot.documents.map(\.scope) == [".", ".", ".", ".", "Sources/App", "Sources/App"])
        #expect(snapshot.documents.first { $0.path == ".hive/rules/01-style.md" }?.priorityRank == 3)
        #expect(!snapshot.documents.contains { $0.content.contains("should-be-ignored") })
        #expect(!snapshot.documents.contains { $0.content.contains("outside-secret-rule") })
        #expect(snapshot.omittedCount == 0)
        #expect(snapshot.truncatedDocuments == 0)

        let section = try #require(snapshot.promptSection)
        #expect(section.contains("[项目规则]"))
        #expect(section.contains("root-claude"))
        #expect(section.contains("nested-hive-rule"))
        let rootIndex = try #require(section.range(of: "root-hive")?.lowerBound)
        let nestedIndex = try #require(section.range(of: "nested-agents")?.lowerBound)
        #expect(rootIndex < nestedIndex, "deeper rules render later / higher priority")
        let nestedAgentsIndex = try #require(section.range(of: "nested-agents")?.lowerBound)
        let nestedRulesIndex = try #require(section.range(of: "nested-hive-rule")?.lowerBound)
        #expect(nestedAgentsIndex < nestedRulesIndex)
    }

    @Test("单文件超长截断与总预算保留高优先级规则")
    func budgetAndTruncation() throws {
        let root = try projectRulesWorkspace()
        defer { try? FileManager.default.removeItem(at: root) }
        let long = String(repeating: "长规则。", count: 5_000) // > maxDocumentCharacters
        try writeRule("HIVE.md", long, in: root)
        let snapshot = ProjectRulesLoader.load(workspace: root)
        let doc = try #require(snapshot.documents.first)
        #expect(doc.truncated)
        #expect(doc.content.count <= ProjectRulesLoader.maxDocumentCharacters + 2)
        #expect(doc.originalCharacters > ProjectRulesLoader.maxDocumentCharacters)
        #expect(snapshot.truncatedDocuments == 1)
        #expect(snapshot.promptSection?.contains("超过单文件上限") == true)
    }

    @Test("旧配置缺少 projectRulesEnabled 默认开启")
    func configCompatibility() throws {
        let legacy = try JSONDecoder().decode(AppConfig.Agent.self, from: Data("{}".utf8))
        #expect(legacy.projectRulesEnabled)
        let disabled = try JSONDecoder().decode(AppConfig.Agent.self, from: Data(#"{"projectRulesEnabled":false}"#.utf8))
        #expect(!disabled.projectRulesEnabled)
    }

    @Test("AgentLoop 注入规则, Context Bill 显示项目规则来源/条数")
    func agentLoopAndContextBill() async throws {
        let fixture = try makeAgentFixture(responses: [LLMResponse(content: "收到")])
        try writeRule("HIVE.md", "根规则: 回答简洁。ROOT_RULE_MARKER", in: fixture.workspace)
        try writeRule("Sources/App/AGENTS.md", "子目录规则: 先跑测试。SUB_RULE_MARKER", in: fixture.workspace)
        _ = try await fixture.loop.invoke(message: "你好")

        let request = try #require(fixture.mock.capturedMessages().first)
        let prompt = request.map(\.content.plainText).joined(separator: "\n")
        #expect(prompt.contains("[项目规则]"))
        #expect(prompt.contains("ROOT_RULE_MARKER"))
        #expect(prompt.contains("SUB_RULE_MARKER"))
        let rootIndex = try #require(prompt.range(of: "ROOT_RULE_MARKER")?.lowerBound)
        let subIndex = try #require(prompt.range(of: "SUB_RULE_MARKER")?.lowerBound)
        #expect(rootIndex < subIndex)

        let state = try fixture.store.loadContextState(threadID: "persona:assistant", persona: "assistant")
        let bill = try #require(state.bill)
        let rulesSection = try #require(bill.sections.first { $0.id == "rules" })
        #expect(rulesSection.title == "项目规则")
        #expect(rulesSection.count == 2)
        #expect(rulesSection.tokens > 0)
        #expect(bill.sections.reduce(0) { $0 + $1.tokens } == bill.totalTokens)
        #expect(bill.totalTokens == state.estimatedTokens)
    }

    @Test("关闭 projectRulesEnabled 后规则不进入请求与账单")
    func disabledRules() async throws {
        var config = AppConfig.default
        config.agent.projectRulesEnabled = false
        let fixture = try makeAgentFixture(responses: [LLMResponse(content: "收到")], config: config)
        try writeRule("HIVE.md", "DISABLED_RULE_MARKER", in: fixture.workspace)
        _ = try await fixture.loop.invoke(message: "你好")

        let request = try #require(fixture.mock.capturedMessages().first)
        let prompt = request.map(\.content.plainText).joined(separator: "\n")
        #expect(!prompt.contains("DISABLED_RULE_MARKER"))
        #expect(!prompt.contains("[项目规则]"))
        let state = try fixture.store.loadContextState(threadID: "persona:assistant", persona: "assistant")
        #expect(state.bill?.sections.contains { $0.id == "rules" } == false)
    }
}
