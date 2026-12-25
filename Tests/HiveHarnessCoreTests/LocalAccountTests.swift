import Foundation
@testable import HiveHarnessCore
import Testing

@Suite("本地账号与设置快照")
struct LocalAccountTests {
    private func tempWorkspace() throws -> URL {
        let ws = FileManager.default.temporaryDirectory.appendingPathComponent("hive-account-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: ws, withIntermediateDirectories: true)
        return ws
    }

    @Test("注册/加载/重命名/保存配置快照；文件位于 workspace/.hive/local-account")
    func registerSaveLoad() throws {
        let ws = try tempWorkspace()
        defer { try? FileManager.default.removeItem(at: ws) }
        let store = LocalAccountStore(workspace: ws)
        #expect(store.loadProfile() == nil)
        var config = AppConfig.default
        config.agent.defaultPersona = "reviewer"
        config.agent.workMode = .sandbox
        let profile = try store.register(displayName: "  Beta Tester  ", config: config, uiPreferences: ["appearanceTheme": AnyCodable("dark"), "sidebarWidth": AnyCodable(260.0)])
        #expect(profile.account.displayName == "Beta Tester")
        #expect(profile.schema == LocalAccountStore.schema)
        #expect(profile.secretsExcluded)
        #expect(FileManager.default.fileExists(atPath: store.profileURL.path))
        #expect(store.profileURL.path.hasSuffix("/.hive/local-account/account.json"))
        let loaded = try #require(store.loadProfile())
        #expect(loaded.account.id == profile.account.id)
        #expect(loaded.config.agent.defaultPersona == "reviewer")
        #expect(loaded.config.agent.workMode == .sandbox)
        #expect(loaded.uiPreferences["appearanceTheme"]?.value as? String == "dark")

        var updated = loaded.config
        updated.agent.workMode = .full
        let saved = try #require(try store.save(config: updated, uiPreferences: ["appearanceTheme": AnyCodable("light")]))
        #expect(saved.account.id == profile.account.id)
        #expect(saved.account.updatedAt >= profile.account.updatedAt)
        #expect(try #require(store.loadProfile()).config.agent.workMode == .full)
        #expect(try #require(store.loadProfile()).uiPreferences["appearanceTheme"]?.value as? String == "light")

        let renamed = try #require(try store.rename("HIVE Dev"))
        #expect(renamed.account.displayName == "HIVE Dev")
        #expect(try #require(store.loadProfile()).account.displayName == "HIVE Dev")
    }

    @Test("密钥不进入本地账号 profile：Gateway Token 被清空，序列化文件不含明文 secret")
    func secretsExcluded() throws {
        let ws = try tempWorkspace()
        defer { try? FileManager.default.removeItem(at: ws) }
        var config = AppConfig.default
        config.gateway.token = "gw-secret-should-not-leak-123456"
        config.llm.model = "demo-model"
        let store = LocalAccountStore(workspace: ws)
        let profile = try store.register(displayName: "Tester", config: config, uiPreferences: [:])
        #expect(profile.config.gateway.token.isEmpty)
        #expect(profile.config.llm.model == "demo-model")
        let raw = try String(contentsOf: store.profileURL, encoding: .utf8)
        #expect(!raw.contains("gw-secret-should-not-leak-123456"))
        #expect(raw.contains("\"secretsExcluded\" : true"))
        #expect(!raw.lowercased().contains("apikey"))
        // 保存时同样清洗
        config.gateway.token = "another-secret-999"
        _ = try store.save(config: config, uiPreferences: [:])
        #expect(try String(contentsOf: store.profileURL, encoding: .utf8).contains("another-secret-999") == false)
    }

    @Test("空显示名拒绝；无账号 save 返回 nil；删除后可重新注册")
    func edgeCases() throws {
        let ws = try tempWorkspace()
        defer { try? FileManager.default.removeItem(at: ws) }
        let store = LocalAccountStore(workspace: ws)
        #expect(throws: LocalAccountError.emptyDisplayName) {
            try store.register(displayName: "   ", config: .default, uiPreferences: [:])
        }
        #expect(try store.save(config: .default, uiPreferences: [:]) == nil)
        _ = try store.register(displayName: "Tester", config: .default, uiPreferences: [:])
        try store.delete()
        #expect(store.loadProfile() == nil)
        try store.delete() // 幂等
        let again = try store.register(displayName: "Tester 2", config: .default, uiPreferences: [:])
        #expect(again.account.displayName == "Tester 2")
    }
}
