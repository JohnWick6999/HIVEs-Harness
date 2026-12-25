import Foundation
@testable import HiveHarnessCore
import Testing

/// 真实本机 Ollama 冒烟:默认不运行,显式设置 HIVE_LOCAL_LLM_LIVE=1 才执行。
/// 运行: HIVE_LOCAL_LLM_LIVE=1 ./scripts/test.sh --filter LocalModelLiveTests
@Suite("本机模型 Live Smoke")
struct LocalModelLiveTests {
    @Test(
        "发现本机 Ollama 并通过 AgentLoop 完成一次真实回复",
        .enabled(if: ProcessInfo.processInfo.environment["HIVE_LOCAL_LLM_LIVE"] == "1")
    )
    func localAgentReply() async throws {
        let models = try await OllamaModelDiscovery().discover()
        #expect(!models.isEmpty, "本机 Ollama 应至少有一个模型")
        // 本机已知模型:qwen4(视觉/262144 serving)与 flint(文本/262144 serving)。
        if let qwen = models.first(where: { $0.name.lowercased().contains("qwen4") }) {
            #expect(qwen.supportsVision)
            #expect(qwen.supportsTools)
            #expect(qwen.contextWindow == 262_144)
            #expect(qwen.suggestedDisplayName.contains("Qwen4"))
        }
        let info = try #require(models.first { $0.name.lowercased().contains("flint") } ?? models.first)
        #expect(info.supportsTools)

        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hive-local-live-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let workspace = dir.appendingPathComponent("workspace", isDirectory: true)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        let store = try SQLiteStore(path: dir.appendingPathComponent("agent.db").path)
        let keychain = KeychainStore(service: "com.hiveharness.local-live.\(UUID().uuidString)")

        var config = AppConfig.default
        config.agent.workMode = .chat
        config.providers = [
            "ollama": ProviderConfig(
                id: "ollama", name: "Ollama 本地", type: "ollama",
                baseURL: "http://127.0.0.1:11434", enabled: true,
                apiFormat: .chatCompletions
            ),
        ]
        let modelID = info.suggestedModelID
        config.models = [
            modelID: ModelConfig(
                id: modelID,
                provider: "ollama",
                model: info.name,
                name: info.suggestedDisplayName,
                capabilities: info.agentCapabilities,
                enabled: true,
                auxiliaryOnly: false,
                contextWindow: info.contextWindow,
                maxOutputTokens: info.maxOutputTokens,
                temperature: 0.2,
                autoContextWindow: false
            ),
        ]
        config.modelGroups = [
            "default": ModelGroup(id: "default", name: "默认模型组", purpose: "agent", models: [modelID]),
        ]
        config.defaultModelGroup = "default"

        let loop = AgentLoop(
            store: store,
            config: config,
            keychain: keychain,
            workspace: workspace,
            toolsOverride: []
        )
        let result = try await loop.invoke(
            message: "请只回复四个字：本地接入成功。不要调用工具，不要解释。"
        )
        print("LOCAL_LIVE_ENGINE=\(result.engine) MODEL=\(result.activeModel) REPLY=\(result.reply.prefix(120))")
        #expect(result.engine != "local-fallback")
        #expect(!result.reply.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        let runs = try store.listRuns(persona: "assistant", limit: 5)
        #expect(runs.first?.status == .completed)
    }
}
