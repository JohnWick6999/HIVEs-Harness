import Foundation
@testable import HiveHarnessCore
import Testing

private let mockLSPSource = """
#!/usr/bin/env python3
import sys, json
def recv():
    headers = {}
    while True:
        line = sys.stdin.buffer.readline()
        if not line:
            return None
        if line in (b"\\r\\n", b"\\n"):
            break
        k, _, v = line.decode().partition(":")
        headers[k.lower()] = v.strip()
    n = int(headers.get("content-length", "0"))
    return json.loads(sys.stdin.buffer.read(n)) if n else None
def send(obj):
    data = json.dumps(obj).encode()
    sys.stdout.buffer.write(b"Content-Length: %d\\r\\n\\r\\n" % len(data) + data)
    sys.stdout.buffer.flush()
while True:
    m = recv()
    if m is None:
        break
    method = m.get("method")
    if method == "initialize":
        send({"jsonrpc": "2.0", "id": m["id"], "result": {"capabilities": {}}})
    elif method == "textDocument/didOpen":
        uri = m["params"]["textDocument"]["uri"]
        send({"jsonrpc": "2.0", "method": "textDocument/publishDiagnostics", "params": {"uri": uri, "diagnostics": [
            {"range": {"start": {"line": 0, "character": 4}, "end": {"line": 0, "character": 9}}, "severity": 1, "source": "mock-lsp", "message": "mock error here"},
            {"range": {"start": {"line": 1, "character": 2}, "end": {"line": 1, "character": 3}}, "severity": 2, "source": "mock-lsp", "message": "mock warning here"}
        ]}})
    elif method == "shutdown":
        send({"jsonrpc": "2.0", "id": m["id"], "result": None})
    elif method == "exit":
        break
"""

private func makeMockLSP() throws -> (dir: URL, script: URL) {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("hive-mock-lsp-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let script = dir.appendingPathComponent("mock-lsp.py")
    try mockLSPSource.write(to: script, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    return (dir, script)
}

private func makeDiagWorkspace() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("hive-diag-ws-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try "struct Bad { let x: Int = \"oops\" }\n".write(
        to: dir.appendingPathComponent("Bad.swift"), atomically: true, encoding: .utf8
    )
    return dir
}

@Suite("N7b 诊断 / SourceKit-LSP", .serialized)
struct DiagnosticsTests {
    @Test("LSP JSON-RPC: initialize/didOpen/publishDiagnostics 映射")
    func mockLSPMapping() async throws {
        let mock = try makeMockLSP()
        defer { try? FileManager.default.removeItem(at: mock.dir) }
        let ws = try makeDiagWorkspace()
        defer { try? FileManager.default.removeItem(at: ws) }
        let file = ws.appendingPathComponent("Bad.swift")

        let client = LSPDiagnosticsClient(executablePath: mock.script.path)
        let items = try client.diagnose(workspace: ws, files: [file], timeout: 8)
        #expect(items.count == 2)
        let first = try #require(items.first)
        #expect(first.path == "Bad.swift")
        #expect(first.line == 1)
        #expect(first.column == 5)
        #expect(first.severity == .error)
        #expect(first.message == "mock error here")
        #expect(first.source == "mock-lsp")
        #expect(items.last?.severity == .warning)
        #expect(items.last?.line == 2)
        #expect(items.last?.column == 3)

        let service = DiagnosticsService(executablePath: mock.script.path)
        let report = await service.diagnose(workspace: ws, files: [file], timeout: 8)
        #expect(report.error == nil)
        #expect(report.provider == "mock-lsp.py")
        #expect(report.filesChecked == 1)
        #expect(report.errorCount == 1)
        #expect(report.warningCount == 1)
        #expect(report.text().contains("1 errors, 1 warnings"))
        #expect(report.text().contains("Bad.swift:1:5: error: mock error here"))
        #expect(report.modelFeedback()?.contains("[自动诊断]") == true)
        #expect(report.modelFeedback()?.contains("mock warning here") == true)
    }

    @Test("诊断服务不可用/无 Swift 文件时返回可解释报告")
    func unavailableAndEmpty() async throws {
        let ws = try makeDiagWorkspace()
        defer { try? FileManager.default.removeItem(at: ws) }
        let file = ws.appendingPathComponent("Bad.swift")
        let missing = DiagnosticsService(executablePath: "/definitely/not/sourcekit-lsp")
        let missingReport = await missing.diagnose(workspace: ws, files: [file])
        #expect(missingReport.provider == "unavailable")
        #expect(missingReport.error != nil)
        #expect(missingReport.modelFeedback() == nil)

        let txt = ws.appendingPathComponent("note.txt")
        try "hello".write(to: txt, atomically: true, encoding: .utf8)
        let service = DiagnosticsService()
        let empty = await service.diagnose(workspace: ws, files: [txt])
        #expect(empty.provider == "none")
        #expect(empty.items.isEmpty)
        #expect(empty.error == nil)
    }

    @Test("diagnostics 工具: 路径约束/只读模式/输出")
    func diagnosticsTool() async throws {
        let mock = try makeMockLSP()
        defer { try? FileManager.default.removeItem(at: mock.dir) }
        let ws = try makeDiagWorkspace()
        defer { try? FileManager.default.removeItem(at: ws) }
        let tool = DiagnosticsTool(workspace: ws, service: DiagnosticsService(executablePath: mock.script.path))
        let result = try await tool.run(arguments: ["paths": AnyCodable(["Bad.swift"])])
        #expect(!result.isError)
        #expect(result.text.contains("1 errors, 1 warnings"))
        #expect(result.text.contains("Bad.swift:1:5: error"))

        await #expect(throws: ToolError.self) {
            _ = try await tool.run(arguments: ["paths": AnyCodable(["../outside.swift"])])
        }
        try "let x = 1".write(to: ws.appendingPathComponent("note.txt"), atomically: true, encoding: .utf8)
        await #expect(throws: ToolError.self) {
            _ = try await tool.run(arguments: ["paths": AnyCodable(["note.txt"])])
        }
        #expect(WorkMode.chat.allows(tool: "diagnostics"))
        #expect(WorkMode.sandbox.allows(tool: "diagnostics"))
        #expect(WorkMode.full.allows(tool: "diagnostics"))
        #expect(!WorkMode.gatewayReadOnlyTools.contains("diagnostics"))
    }

    @Test("AgentLoop: 写入 Swift 后自动诊断并回填下一轮模型消息")
    func autoDiagnosticsFeedback() async throws {
        let mock = try makeMockLSP()
        defer { try? FileManager.default.removeItem(at: mock.dir) }
        var config = AppConfig.default
        config.agent.autoDiagnosticsEnabled = true
        let fixture = try makeAgentFixture(
            responses: [
                LLMResponse(content: "", toolCalls: [ToolCall(name: "write_file", arguments: #"{"path":"Sources/Bad.swift","content":"struct Bad { let x: Int = \"oops\" }"}"#)]),
                LLMResponse(content: "已检查并修复"),
            ],
            config: config,
            diagnosticsService: DiagnosticsService(executablePath: mock.script.path)
        )
        let result = try await fixture.loop.invoke(message: "创建 Swift 文件")
        #expect(result.reply == "已检查并修复")

        let requests = fixture.mock.capturedMessages()
        #expect(requests.count == 2)
        let secondPrompt = requests.last?.map(\.content.plainText).joined(separator: "\n") ?? ""
        #expect(secondPrompt.contains("[自动诊断]"))
        #expect(secondPrompt.contains("mock error here"))
        #expect(secondPrompt.contains("Sources/Bad.swift:1:5: error"))

        let events = try fixture.store.listRuns(persona: "assistant", limit: 5).first?.events ?? []
        let diag = events.first { $0.kind == .diagnostic }
        #expect(diag?.ok == false)
        #expect(diag?.metadata["errors"] == "1")
        #expect(diag?.metadata["warnings"] == "1")
        #expect(diag?.metadata["provider"] == "mock-lsp.py")
    }

    @Test("自动诊断关闭时不回填、不产生诊断事件")
    func autoDiagnosticsDisabled() async throws {
        var config = AppConfig.default
        config.agent.autoDiagnosticsEnabled = false
        let fixture = try makeAgentFixture(
            responses: [
                LLMResponse(content: "", toolCalls: [ToolCall(name: "write_file", arguments: #"{"path":"Sources/Bad.swift","content":"struct Bad {}"}"#)]),
                LLMResponse(content: "完成"),
            ],
            config: config
        )
        _ = try await fixture.loop.invoke(message: "创建 Swift 文件")
        let requests = fixture.mock.capturedMessages()
        #expect(requests.count == 2)
        let disabledPrompt = requests.last?.map(\.content.plainText).joined(separator: "\n") ?? ""
        #expect(!disabledPrompt.contains("[自动诊断]"))
        let events = try fixture.store.listRuns(persona: "assistant", limit: 5).first?.events ?? []
        #expect(!events.contains { $0.kind == .diagnostic })
    }

    @Test(
        "真实 SourceKit-LSP: 诊断 Swift 类型错误",
        .enabled(if: FileManager.default.isExecutableFile(atPath: LSPDiagnosticsClient.defaultSourceKitLSP))
    )
    func liveSourceKitDiagnostics() async throws {
        let ws = try makeDiagWorkspace()
        defer { try? FileManager.default.removeItem(at: ws) }
        let file = ws.appendingPathComponent("Bad.swift")
        let report = await DiagnosticsService().diagnose(workspace: ws, files: [file], timeout: 20)
        print("DIAGNOSTICS_LIVE_RESULT: \(report.text(maxItems: 10))")
        #expect(report.error == nil)
        #expect(report.provider == "sourcekit-lsp")
        #expect(report.filesChecked == 1)
        #expect(report.errorCount >= 1)
        #expect(report.items.contains { $0.path == "Bad.swift" && $0.message.contains("Cannot convert value of type 'String' to specified type 'Int'") })
        #expect(report.items.allSatisfy { $0.line >= 1 && $0.column >= 1 })
    }
}
