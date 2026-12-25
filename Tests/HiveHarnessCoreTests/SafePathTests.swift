import Foundation
@testable import HiveHarnessCore
import Testing

@Suite("Sandbox symlink 路径边界")
struct SandboxSymlinkTests {
    @Test("symlink 不能把工作区写入逃逸到外部")
    func symlinkEscape() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("hive-safe-root-\(UUID().uuidString)")
        let outside = fm.temporaryDirectory.appendingPathComponent("hive-safe-outside-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        try fm.createDirectory(at: outside, withIntermediateDirectories: true)
        defer {
            try? fm.removeItem(at: root)
            try? fm.removeItem(at: outside)
        }

        let link = root.appendingPathComponent("link")
        try fm.createSymbolicLink(at: link, withDestinationURL: outside)
        let safe = SafePath(workspace: root)
        let escaped = link.appendingPathComponent("pwn.txt")

        #expect(!safe.isInsideWorkspace(escaped))
        #expect(throws: ToolError.self) {
            _ = try safe.resolve("link/pwn.txt")
        }
    }

    @Test("普通工作区路径仍可写入")
    func normalPath() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("hive-safe-normal-\(UUID().uuidString)")
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let safe = SafePath(workspace: root)
        let url = try safe.resolve("chat/../notes/a.md")
        #expect(safe.isInsideWorkspace(url))
        #expect(url.path.hasSuffix("/notes/a.md"))
    }
}
