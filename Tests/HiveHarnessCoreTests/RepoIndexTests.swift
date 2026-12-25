import Foundation
@testable import HiveHarnessCore
import Testing

private func repoWorkspace() throws -> URL {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("hive-repo-index-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    return root
}

private func writeRepoFile(_ root: URL, _ relative: String, _ content: String) throws {
    let url = root.appendingPathComponent(relative)
    try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    try content.write(to: url, atomically: true, encoding: .utf8)
}

@Suite("N7a 仓库地图与符号索引", .serialized)
struct RepoIndexTests {
    @Test("提取 Swift/Python/TS 符号并忽略构建/依赖/隐藏/symlink")
    func snapshotAndExtraction() throws {
        let root = try repoWorkspace()
        defer { try? FileManager.default.removeItem(at: root) }
        try writeRepoFile(root, "Sources/App/Main.swift", """
        // func fakeComment() should be ignored
        final class AppController {
            func start() {}
        }
        struct Config {
            let retries: Int
        }
        enum Mode { case fast }
        """)
        try writeRepoFile(root, "Sources/App/Util.swift", """
        func helper() -> Int { 1 }
        extension AppController {}
        """)
        try writeRepoFile(root, "scripts/tool.py", """
        class Runner:
            def run(self):
                pass
        """)
        try writeRepoFile(root, "web/index.ts", """
        export interface Props { name: string }
        export class Store {}
        export function render() {}
        """)
        try writeRepoFile(root, "node_modules/pkg/ignored.swift", "class Ignored {}")
        try writeRepoFile(root, ".hidden/Secret.swift", "class Hidden {}")
        let outside = root.deletingLastPathComponent().appendingPathComponent("outside-\(UUID().uuidString).swift")
        try "class Outside {}".write(to: outside, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: outside) }
        try FileManager.default.createSymbolicLink(
            at: root.appendingPathComponent("Sources/Link.swift"),
            withDestinationURL: outside
        )

        let snapshot = RepoIndexService.shared.snapshot(workspace: root)
        #expect(snapshot.files.map(\.path) == ["Sources/App/Main.swift", "Sources/App/Util.swift", "scripts/tool.py", "web/index.ts"])
        #expect(snapshot.fileCount == 4)
        #expect(snapshot.parsedFileCount == 4)
        #expect(snapshot.reusedFileCount == 0)
        #expect(!snapshot.symbols.contains { $0.name == "Ignored" || $0.name == "Hidden" || $0.name == "Outside" })
        #expect(!snapshot.symbols.contains { $0.name == "fakeComment" })

        let controller = try #require(snapshot.symbols.first { $0.name == "AppController" })
        #expect(controller.kind == "class")
        #expect(controller.path == "Sources/App/Main.swift")
        #expect(controller.line == 2)
        #expect(controller.language == "swift")
        #expect(snapshot.symbols.contains { $0.name == "start" && $0.kind == "func" })
        #expect(snapshot.symbols.contains { $0.name == "Config" && $0.kind == "struct" })
        #expect(snapshot.symbols.contains { $0.name == "Mode" && $0.kind == "enum" })
        #expect(snapshot.symbols.contains { $0.name == "helper" && $0.kind == "func" })
        #expect(snapshot.symbols.contains { $0.name == "AppController" && $0.kind == "extension" })
        #expect(snapshot.symbols.contains { $0.name == "Runner" && $0.kind == "class" && $0.language == "python" })
        #expect(snapshot.symbols.contains { $0.name == "Props" && $0.kind == "interface" })
        #expect(snapshot.symbols.contains { $0.name == "Store" && $0.kind == "class" })
        #expect(snapshot.symbols.contains { $0.name == "render" && $0.kind == "func" })

        let map = snapshot.renderMap(maxChars: 4_000, maxSymbols: 60)
        #expect(map.hasPrefix("[仓库地图]"))
        #expect(map.contains("文件 4"))
        #expect(map.contains("Sources/App"))
        #expect(map.contains("Sources/App/Main.swift:2 class AppController"))
        #expect(map.contains("主要目录:"))
        // 预算截断
        let small = snapshot.renderMap(maxChars: 220, maxSymbols: 60)
        #expect(small.count <= 320)
        #expect(small.contains("截断") || small.count < map.count)
    }

    @Test("增量索引: 未变更文件复用缓存, 修改文件重新解析并更新符号")
    func incremental() throws {
        let root = try repoWorkspace()
        defer { try? FileManager.default.removeItem(at: root) }
        try writeRepoFile(root, "a.swift", "struct A {}\nfunc alpha() {}")
        try writeRepoFile(root, "b.swift", "class B {}")
        let first = RepoIndexService.shared.snapshot(workspace: root)
        #expect(first.parsedFileCount == 2)
        #expect(first.reusedFileCount == 0)

        let second = RepoIndexService.shared.snapshot(workspace: root)
        #expect(second.parsedFileCount == 0)
        #expect(second.reusedFileCount == 2)
        #expect(second.symbols.count == first.symbols.count)

        try writeRepoFile(root, "a.swift", "struct A {}\nfunc alpha() {}\nfunc beta() {}")
        let third = RepoIndexService.shared.snapshot(workspace: root)
        #expect(third.parsedFileCount == 1)
        #expect(third.reusedFileCount == 1)
        #expect(third.symbols.contains { $0.name == "beta" && $0.path == "a.swift" })
        #expect(third.files.first { $0.path == "a.swift" }?.symbolCount == 3)
    }

    @Test("repo_map / symbol_search 工具只读且可查定义")
    func tools() async throws {
        let root = try repoWorkspace()
        defer { try? FileManager.default.removeItem(at: root) }
        try writeRepoFile(root, "Sources/Core.swift", """
        struct Widget { }
        func buildWidget() {}
        """)
        try writeRepoFile(root, "Sources/Other.swift", "func helper() {}")

        let mapTool = RepoMapTool(workspace: root)
        let map = try await mapTool.run(arguments: [:])
        #expect(map.text.contains("[仓库地图]"))
        #expect(map.text.contains("Widget"))
        #expect(map.text.contains("buildWidget"))

        let search = SymbolSearchTool(workspace: root)
        let widget = try await search.run(arguments: ["query": AnyCodable("widget")])
        #expect(widget.text.contains("Sources/Core.swift:1 struct Widget"))
        #expect(widget.text.contains("buildWidget"))
        let helper = try await search.run(arguments: ["query": AnyCodable("helper"), "kind": AnyCodable("func")])
        #expect(helper.text.contains("Sources/Other.swift:1 func helper"))
        let none = try await search.run(arguments: ["query": AnyCodable("zzz-not-found")])
        #expect(none.text.contains("未找到"))
        await #expect(throws: ToolError.self) {
            _ = try await search.run(arguments: ["query": AnyCodable("  ")])
        }

        #expect(WorkMode.chat.allows(tool: "repo_map"))
        #expect(WorkMode.chat.allows(tool: "symbol_search"))
        #expect(WorkMode.sandbox.allows(tool: "repo_map"))
        #expect(WorkMode.gatewayReadOnlyTools.contains("repo_map"))
        #expect(WorkMode.gatewayReadOnlyTools.contains("symbol_search"))
    }

    @Test("AgentLoop 注入仓库地图, Context Bill 显示 repoMap 分项")
    func agentLoopAndBill() async throws {
        let fixture = try makeAgentFixture(responses: [LLMResponse(content: "收到")])
        try writeRepoFile(fixture.workspace, "Sources/Widget.swift", "struct Widget {}\nfunc runWidget() {}")
        _ = try await fixture.loop.invoke(message: "你好")
        let request = try #require(fixture.mock.capturedMessages().first)
        let prompt = request.map(\.content.plainText).joined(separator: "\n")
        #expect(prompt.contains("[仓库地图]"))
        #expect(prompt.contains("Widget.swift"))
        #expect(prompt.contains("Widget"))

        let state = try fixture.store.loadContextState(threadID: "persona:assistant", persona: "assistant")
        let bill = try #require(state.bill)
        let section = try #require(bill.sections.first { $0.id == "repoMap" })
        #expect(section.title == "仓库地图")
        #expect(section.tokens > 0)
        #expect(section.count == 1)
        #expect(bill.sections.reduce(0) { $0 + $1.tokens } == bill.totalTokens)
        #expect(bill.totalTokens == state.estimatedTokens)
    }
}
