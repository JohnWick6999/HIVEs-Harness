import AppKit
import SwiftUI
import HiveHarnessCore

/// 本地 OpenAI 兼容网关设置。
struct GatewaySettingsView: View {
    @Environment(AppState.self) private var state
    @State private var tokenDraft = ""
    @State private var didLoadToken = false

    var body: some View {
        @Bindable var state = state
        Form {
            Section(L10n.t("本地网关", "Local gateway")) {
                LabeledContent(L10n.t("状态", "Status")) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(state.gatewayRunning ? .green : .secondary)
                            .frame(width: 8, height: 8)
                        Text(state.gatewayRunning ? L10n.t("运行中", "Running") : L10n.t("未启动", "Stopped"))
                        if let port = state.gatewayPort {
                            Text(L10n.t("· 端口 \(port)", "· Port \(port)"))
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                HStack {
                    Text(L10n.t("端口", "Port"))
                    TextField("8788", value: $state.config.gateway.port, format: .number)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 100)
                        .disabled(state.gatewayRunning)
                    Text(L10n.t("仅监听 127.0.0.1", "Listening on 127.0.0.1 only")).font(.caption).foregroundStyle(.secondary)
                }
                SecureField(L10n.t("Bearer Token(必填;保存在 Keychain)", "Bearer token (required; stored in Keychain)"), text: $tokenDraft)
                    .textFieldStyle(.roundedBorder)
                if tokenDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(L10n.t("启动前必须设置 Bearer Token;空 Token 不再开放网关。Token 存入 Keychain,不写入 config.json。", "A bearer token is required before starting; an empty token no longer opens the gateway. The token is stored in Keychain, never in config.json."))
                        .font(.caption2)
                        .foregroundStyle(.orange)
                }
                Picker(L10n.t("默认人格", "Default persona"), selection: $state.config.gateway.defaultPersona) {
                    ForEach(state.availablePersonas) { persona in
                        Text("\(persona.meta.name) (\(persona.id))").tag(persona.id)
                    }
                }
                HStack {
                    if state.gatewayRunning {
                        Button(L10n.t("停止网关", "Stop gateway")) {
                            Task { await state.stopGateway() }
                        }
                    } else {
                        Button(L10n.t("启动网关", "Start gateway")) {
                            state.setGatewayToken(tokenDraft)
                            Task { await state.startGateway() }
                        }
                        .keyboardShortcut(.defaultAction)
                    }
                    Button(L10n.t("保存配置", "Save configuration")) {
                        state.setGatewayToken(tokenDraft)
                        state.saveConfig()
                    }
                    Spacer()
                }
            }

            Section(L10n.t("接入方式", "Connection")) {
                if state.gatewayRunning {
                    HStack {
                        Text(state.gatewayBaseURL)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                        Spacer()
                        Button(L10n.t("复制 Base URL", "Copy base URL")) {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(state.gatewayBaseURL, forType: .string)
                        }
                    }
                }
                Text(
                    L10n.t("""
                    curl \(state.gatewayBaseURL)/chat/completions \\
                      -H "Content-Type: application/json" \\
                      -H "Authorization: Bearer <token>" \\
                      -d '{"model":"任意","messages":[{"role":"user","content":"你好"}]}'
                    """, "\n                    curl \(state.gatewayBaseURL)/chat/completions \\\\\n                      -H \"Content-Type: application/json\" \\\\\n                      -H \"Authorization: Bearer <token>\" \\\\\n                      -d '{\"model\":\"any\",\"messages\":[{\"role\":\"user\",\"content\":\"Hello\"}]}'\n                    ")
                )
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)

                Text(L10n.t("支持非流式与 SSE 流式(stream=true)。网关使用独立只读工具集与独立会话前缀,不继承写文件、记忆、任务面板写入、子代理或 MCP 工具;需要这些能力请在主窗口操作。", "Supports non-streaming and SSE streaming (stream=true). The gateway uses a separate read-only toolset and its own session prefix and does not inherit file writes, memory, task-panel writes, subagents, or MCP tools; use the main window for those capabilities."))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }

            if let error = state.gatewayError {
                Section {
                    Text(L10n.coreMessage(error))
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        }
        .padding()
        .onAppear {
            state.migrateGatewayTokenIfNeeded()
            if !didLoadToken {
                tokenDraft = state.gatewayToken
                didLoadToken = true
            }
        }
        .onDisappear {
            if didLoadToken { state.setGatewayToken(tokenDraft) }
        }
    }
}
