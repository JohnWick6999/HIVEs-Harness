import CryptoKit
import Foundation
@testable import HiveHarnessCore
import Testing

private func scTempDir() throws -> URL {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("hive-supplychain-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private func makeSkillDir(_ root: URL, _ id: String, extraHandler: Bool = false) throws -> URL {
    let dir = root.appendingPathComponent("skills/\(id)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    try """
    ---
    id: \(id)
    name: \(id.capitalized) Skill
    version: 1.2.0
    ---
    Workflow: be helpful.
    """.write(to: dir.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
    if extraHandler {
        try "#!/bin/sh\necho hi\n".write(to: dir.appendingPathComponent("handler.sh"), atomically: true, encoding: .utf8)
    }
    return dir
}

private func makePluginDir(_ root: URL, _ id: String, highRisk: Bool = false) throws -> URL {
    let dir = root.appendingPathComponent("plugin-studio/\(id)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let mcp = highRisk ? """
        "mcpServers":[{"id":"remote","name":"remote","command":"/bin/echo","args":["hi"]}],
        "hooks":["onStart.sh"],"commands":["run.sh"],
        "policy":{"allowed_commands":["echo"],"allowed_domains":["example.com"]},
        """ : ""
    let json = """
    {"schema":"hive.plugin/v1","id":"\(id)","name":"\(id) Plugin","version":"0.3.1","description":"test","skills":["skills/\(id)/SKILL.md"],\(mcp)"author":"tester"}
    """
    try json.write(to: dir.appendingPathComponent("plugin.json"), atomically: true, encoding: .utf8)
    let skillDir = dir.appendingPathComponent("skills/\(id)", isDirectory: true)
    try FileManager.default.createDirectory(at: skillDir, withIntermediateDirectories: true)
    try "---\nid: \(id)-skill\nname: Test\nversion: 1.0.0\n---\nDo it.\n".write(to: skillDir.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
    return dir
}

@Suite("N11b 供应链安全", .serialized)
struct SupplyChainTests {
    @Test("清单/权限: 技能只读声明式; 插件 MCP/hooks 高风险但不执行; 篡改检测")
    func manifestAndTamper() throws {
        let root = try scTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let service = SupplyChainService(dataDirectory: root.appendingPathComponent("data", isDirectory: true))
        let skillDir = try makeSkillDir(root, "writer", extraHandler: true)
        let skillManifest = try service.buildManifest(directory: skillDir, kind: .skill)
        #expect(skillManifest.kind == .skill)
        #expect(skillManifest.id == "writer")
        #expect(skillManifest.name == "Writer Skill")
        #expect(skillManifest.version == "1.2.0")
        #expect(skillManifest.files.map(\.path) == ["SKILL.md", "handler.sh"])
        #expect(skillManifest.permissions.filesystem == "read_only")
        #expect(!skillManifest.permissions.executesCode)
        #expect(!skillManifest.permissions.autoExecute)
        #expect(!skillManifest.permissions.network)
        #expect(skillManifest.permissions.notes.contains { $0.contains("handler") && $0.contains("不执行") })
        #expect(skillManifest.signature == nil)

        let pluginDir = try makePluginDir(root, "risky", highRisk: true)
        let pluginManifest = try service.buildManifest(directory: pluginDir, kind: .plugin)
        #expect(pluginManifest.id == "risky")
        #expect(pluginManifest.permissions.risk == "high")
        #expect(pluginManifest.permissions.network)
        #expect(pluginManifest.permissions.mcpServers == ["remote"])
        #expect(pluginManifest.permissions.hooks == ["onStart.sh"])
        #expect(pluginManifest.permissions.commands == ["run.sh"])
        #expect(pluginManifest.permissions.allowedCommands == ["echo"])
        #expect(!pluginManifest.permissions.executesCode)
        #expect(!pluginManifest.permissions.autoExecute)
        #expect(pluginManifest.permissions.notes.contains { $0.contains("不执行 hooks") })

        // 未盖章 → unstamped
        let unstamped = service.verify(directory: skillDir, kind: .skill)
        #expect(unstamped.status == .unstamped)
        #expect(unstamped.signatureKeyID == nil)
        // 盖章未签名 → unsigned;hash 匹配
        let stamped = try service.stamp(directory: skillDir, kind: .skill)
        #expect(stamped.signature == nil)
        let unsigned = service.verify(directory: skillDir, kind: .skill)
        #expect(unsigned.status == .unsigned)
        #expect(unsigned.contentHash == stamped.contentHash)
        #expect(unsigned.permissions.risk == "low")
        #expect(FileManager.default.fileExists(atPath: skillDir.appendingPathComponent(SupplyChainManifest.sidecarName).path))
        // 修改文件 → tampered,指出文件
        try "---\nid: writer\nname: Writer Skill\nversion: 1.2.0\n---\nTAMPERED\n".write(to: skillDir.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
        let tampered = service.verify(directory: skillDir, kind: .skill)
        #expect(tampered.status == .tampered)
        #expect(tampered.issues.contains { $0.contains("SKILL.md") })
        // 删除文件 → tampered,指出缺失
        try FileManager.default.removeItem(at: skillDir.appendingPathComponent("handler.sh"))
        let missing = service.verify(directory: skillDir, kind: .skill)
        #expect(missing.status == .tampered)
        #expect(missing.issues.contains { $0.contains("文件缺失: handler.sh") })
    }

    @Test("Ed25519 签名/信任: 未信任→untrusted; 信任→valid; 改内容/签名→tampered/untrusted")
    func signatures() throws {
        let root = try scTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let service = SupplyChainService(dataDirectory: root.appendingPathComponent("data", isDirectory: true))
        let dir = try makeSkillDir(root, "signed")
        let signer = SupplyChainSigner.generate()
        let manifest = try service.stamp(directory: dir, kind: .skill, signer: signer, trustSelf: false)
        #expect(manifest.signature?.keyID == signer.keyID)
        #expect(manifest.signature?.algorithm == "ed25519")
        #expect(!SupplyChainSigner.verifySignature(manifest: manifest, signature: SupplyChainSignature(algorithm: "ed25519", keyID: signer.keyID, publicKey: signer.publicKeyBase64, signature: "AAAA", signedAt: Date())))
        #expect(SupplyChainSigner.verifySignature(manifest: manifest, signature: try #require(manifest.signature)))

        let untrusted = service.verify(directory: dir, kind: .skill)
        #expect(untrusted.status == .untrusted)
        #expect(untrusted.issues.contains { $0.contains("未受信任") })
        let keyID = try service.trustStore.trust(publicKeyBase64: signer.publicKeyBase64)
        #expect(keyID == signer.keyID)
        let valid = service.verify(directory: dir, kind: .skill)
        #expect(valid.status == .valid)
        #expect(valid.signatureKeyID == signer.keyID)
        #expect(valid.issues.isEmpty)

        // 修改被签名内容 → tampered
        try "changed".write(to: dir.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
        #expect(service.verify(directory: dir, kind: .skill).status == .tampered)

        // 新目录:篡改签名(base64 有效但错误) → untrusted
        let dir2 = try makeSkillDir(root, "badsig")
        _ = try service.stamp(directory: dir2, kind: .skill, signer: signer, trustSelf: false)
        #expect(service.verify(directory: dir2, kind: .skill).status == .valid)
        var tamperedManifest = try #require(service.readStampedManifest(directory: dir2))
        tamperedManifest.signature?.signature = Data("not-a-valid-signature-bytes".utf8).base64EncodedString()
        try service.writeManifest(tamperedManifest, to: dir2)
        let badSig = service.verify(directory: dir2, kind: .skill)
        #expect(badSig.status == .untrusted)
        #expect(badSig.issues.contains { $0.contains("签名校验失败") })
    }

    @Test("审计: valid/unsigned/unstamped/tampered/high-risk 分类与 strict 判定")
    func auditReport() throws {
        let root = try scTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let dataDir = root.appendingPathComponent("data", isDirectory: true)
        let service = SupplyChainService(dataDirectory: dataDir)
        let skillsRoot = root.appendingPathComponent("skills", isDirectory: true)
        let pluginsRoot = root.appendingPathComponent("plugin-studio", isDirectory: true)
        let signer = SupplyChainSigner.generate()
        _ = try service.trustStore.trust(publicKeyBase64: signer.publicKeyBase64)

        let validDir = try makeSkillDir(root, "valid-skill")
        _ = try service.stamp(directory: validDir, kind: .skill, signer: signer, trustSelf: false)
        let unsignedDir = try makeSkillDir(root, "unsigned-skill")
        _ = try service.stamp(directory: unsignedDir, kind: .skill)
        let unstampedDir = try makeSkillDir(root, "unstamped-skill")
        _ = try service.stamp(directory: unstampedDir, kind: .skill)
        try FileManager.default.removeItem(at: unstampedDir.appendingPathComponent(SupplyChainManifest.sidecarName))
        let tamperedDir = try makeSkillDir(root, "tampered-skill")
        _ = try service.stamp(directory: tamperedDir, kind: .skill)
        try "evil".write(to: tamperedDir.appendingPathComponent("SKILL.md"), atomically: true, encoding: .utf8)
        _ = try makePluginDir(root, "risky-plugin", highRisk: true)

        let report = service.audit(skillsDirectory: skillsRoot, pluginsDirectory: pluginsRoot)
        #expect(report.items.count == 5)
        #expect(report.validCount == 1)
        #expect(report.unsignedCount == 1)
        #expect(report.unstampedCount == 2, "skill + risky plugin")
        #expect(report.tamperedCount == 1)
        #expect(report.highRiskCount == 1)
        #expect(report.summary.contains("tampered 1"))
        let high = try #require(report.items.first { $0.id == "risky-plugin" })
        #expect(high.kind == .plugin)
        #expect(high.risk == "high")
        #expect(high.permissions.executesCode == false)
    }

    @Test("隔离/恢复: 移出原目录→记录→恢复; 原路径冲突需 force; 隔离期间审计不到")
    func quarantineRestore() throws {
        let root = try scTempDir()
        defer { try? FileManager.default.removeItem(at: root) }
        let service = SupplyChainService(dataDirectory: root.appendingPathComponent("data", isDirectory: true))
        let skillsRoot = root.appendingPathComponent("skills", isDirectory: true)
        let skillDir = try makeSkillDir(root, "quarantine-me")
        _ = try service.stamp(directory: skillDir, kind: .skill)
        let originalPath = skillDir.path
        let record = try service.quarantine(directory: skillDir, reason: "test quarantine", kind: .skill)
        #expect(!FileManager.default.fileExists(atPath: originalPath))
        #expect(FileManager.default.fileExists(atPath: record.quarantinedPath))
        #expect(service.quarantineRecords().map(\.id) == [record.id])
        let report = service.audit(skillsDirectory: skillsRoot, pluginsDirectory: nil)
        #expect(report.items.isEmpty)

        // 原路径被占 → 拒绝覆盖
        try FileManager.default.createDirectory(atPath: originalPath, withIntermediateDirectories: true)
        #expect(throws: SupplyChainError.self) {
            _ = try service.restoreQuarantine(recordID: record.id)
        }
        #expect(service.quarantineRecords().count == 1)
        // force:把现有内容另移隔离,再恢复
        let restored = try service.restoreQuarantine(recordID: record.id, force: true)
        #expect(restored.path == URL(fileURLWithPath: originalPath).standardizedFileURL.resolvingSymlinksInPath().path)
        #expect(FileManager.default.fileExists(atPath: restored.appendingPathComponent("SKILL.md").path))
        #expect(try String(contentsOf: restored.appendingPathComponent("SKILL.md"), encoding: .utf8).contains("Workflow"))
        #expect(service.quarantineRecords().isEmpty)
        #expect(throws: SupplyChainError.self) {
            _ = try service.restoreQuarantine(recordID: "missing")
        }
    }
}
