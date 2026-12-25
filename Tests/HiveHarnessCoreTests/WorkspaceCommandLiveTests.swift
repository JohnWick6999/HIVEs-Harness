import Foundation
@testable import HiveHarnessCore
import Testing

/// 真实 Seatbelt live smoke:默认跳过,显式设置 HIVE_SANDBOX_LIVE=1 才执行。
/// 运行: HIVE_SANDBOX_LIVE=1 ./scripts/test.sh --filter WorkspaceCommandLiveTests
@Suite("工作区命令沙箱 Live Smoke")
struct WorkspaceCommandLiveTests {
    @Test(
        "sandbox 模式用默认策略跑通 swift test",
        .enabled(if: ProcessInfo.processInfo.environment["HIVE_SANDBOX_LIVE"] == "1")
    )
    func swiftTestInSandbox() async throws {
        let root = URL(fileURLWithPath: "/Users/Shared", isDirectory: true)
            .appendingPathComponent("hive-sandbox-smoke-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let sources = root.appendingPathComponent("Sources/SandboxSmoke", isDirectory: true)
        let tests = root.appendingPathComponent("Tests/SandboxSmokeTests", isDirectory: true)
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: tests, withIntermediateDirectories: true)
        try """
        // swift-tools-version: 6.0
        import PackageDescription

        let package = Package(
            name: "SandboxSmoke",
            targets: [
                .target(name: "SandboxSmoke"),
                .testTarget(name: "SandboxSmokeTests", dependencies: ["SandboxSmoke"]),
            ]
        )
        """.write(to: root.appendingPathComponent("Package.swift"), atomically: true, encoding: .utf8)
        try """
        public func sandboxHello() -> String { "sandbox" }
        """.write(to: sources.appendingPathComponent("SandboxSmoke.swift"), atomically: true, encoding: .utf8)
        try """
        import XCTest
        @testable import SandboxSmoke

        final class SandboxSmokeTests: XCTestCase {
            func testHello() {
                XCTAssertEqual(sandboxHello(), "sandbox")
            }
        }
        """.write(to: tests.appendingPathComponent("SandboxSmokeTests.swift"), atomically: true, encoding: .utf8)

        let tool = RunCommandTool(workspace: root)
        let result = try await tool.run(arguments: [
            "command": AnyCodable("swift test"),
            "timeout_seconds": AnyCodable(120),
        ])
        print("SANDBOX_SWIFT_TEST_RESULT:\n\(String(result.text.prefix(3000)))")
        #expect(!result.isError, "swift test should pass inside default Seatbelt policy")
        #expect(result.text.contains("sandbox: seatbelt"))
        #expect(result.text.contains("network: denied"))
        #expect(result.text.lowercased().contains("passed") || result.text.lowercased().contains("executed"))
    }
}
