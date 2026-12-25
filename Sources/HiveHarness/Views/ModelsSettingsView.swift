import SwiftUI
import HiveHarnessCore

/// 模型管理:提供商、模型与 Agent 回退链。
struct ModelsSettingsView: View {
    @Environment(AppState.self) private var state
    @State private var draftKeys: [String: String] = [:]
    @State private var errorMessage: String?
    @State private var localModels: [OllamaModelInfo] = []
    @State private var localBaseURL = "http://127.0.0.1:11434"
    @State private var localScanning = false
    @State private var localError: String?
    @State private var localMessage: String?
    @State private var didAutoScan = false

    private var providerIDs: [String] { state.config.providers.keys.sorted() }
    private var modelIDs: [String] { state.config.models.keys.sorted() }
    private var groupID: String { state.config.defaultModelGroup }
    private var groupModels: [String] { state.config.modelGroups[groupID]?.models ?? [] }
    private var availableModelIDs: [String] { modelIDs.filter { !groupModels.contains($0) } }

    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    localSection
                    Divider()
                    groupSection
                    Divider()
                    providersSection
                    Divider()
                    modelsSection
                }
                .padding(16)
            }
            Divider()
            HStack {
                if let errorMessage {
                    Text(L10n.coreMessage(errorMessage))
                        .font(.caption2)
                        .foregroundStyle(.red)
                } else {
                    Text(L10n.t("API Key 只保存在钥匙串,不写入配置文件。模型组按顺序回退。", "API keys are stored only in the keychain, never in the config file. Model groups fall back in order."))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.t("保存", "Save")) { save() }
                    .keyboardShortcut(.defaultAction)
            }
            .padding(12)
        }
        .onAppear {
            loadKeys()
            if localBaseURL == "http://127.0.0.1:11434",
               let provider = state.config.providers.values.first(where: { $0.isOllama }) {
                localBaseURL = provider.baseURL
            }
        }
        .task {
            guard !didAutoScan else { return }
            didAutoScan = true
            await scanLocalModels()
        }
    }

    // MARK: - 本地 Ollama 接入

    private var localSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                HStack(spacing: 6) {
                    Text(L10n.t("本地模型（Ollama）", "Local models (Ollama)")).font(.headline)
                    HelpHintButton(anchor: "models")
                }
                Spacer()
                Button(localScanning ? L10n.t("扫描中…", "Scanning…") : L10n.t("扫描本机", "Scan this Mac")) {
                    Task { await scanLocalModels() }
                }
                .disabled(localScanning)
            }
            Text(L10n.t("自动发现本机 Ollama 模型,零 API Key;接入会创建/复用 Ollama 提供商并加入 Agent 回退链。", "Automatically discover local Ollama models with no API key. Importing creates or reuses an Ollama provider and adds the model to the Agent fallback chain."))
                .font(.caption)
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                Text(L10n.t("Ollama 地址", "Ollama address"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("http://127.0.0.1:11434", text: $localBaseURL)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 250)
                Text(L10n.t("默认 11434", "Default 11434")).font(.caption2).foregroundStyle(.tertiary)
            }
            if let localMessage {
                Text(localMessage).font(.caption2).foregroundStyle(.secondary)
            }
            if let localError {
                Text(L10n.coreMessage(localError))
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if localModels.isEmpty && !localScanning && localError == nil && !didAutoScan {
                Text(L10n.t("点击「扫描本机」发现 Ollama 模型。", "Click “Scan this Mac” to discover Ollama models."))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            ForEach(localModels) { model in
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.displayModelName(model.suggestedDisplayName))
                            .font(.callout.weight(.medium))
                        Text(L10n.t("\(model.name) · \(model.parameterSize) · \(model.quantization) · 上下文 \(ModelContextResolver.formatted(model.contextWindow)) · \(localizedCapabilityText(model.capabilityText))", "\(model.name) · \(model.parameterSize) · \(model.quantization) · context \(ModelContextResolver.formatted(model.contextWindow)) · \(localizedCapabilityText(model.capabilityText))"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    if isLocalModelActive(model) {
                        Label(L10n.t("当前首选", "Current preferred"), systemImage: "checkmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(.green)
                    } else {
                        Button(L10n.t("接入并设为首选", "Import and set as preferred")) { importLocalModel(model) }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                    }
                }
                .padding(8)
                .background(.quaternary.opacity(0.2), in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    @MainActor
    private func scanLocalModels() async {
        localScanning = true
        localError = nil
        localMessage = nil
        defer { localScanning = false }
        do {
            let models = try await OllamaModelDiscovery(baseURL: localBaseURL).discover()
            localModels = models
            localMessage = models.isEmpty
                ? L10n.t("Ollama 已连接,但本机还没有模型。", "Ollama is connected, but there are no local models yet.")
                : L10n.t("发现 \(models.count) 个本机模型;选择「接入并设为首选」即可使用。", "Found \(models.count) local models; choose “Import and set as preferred” to use one.")
        } catch {
            localModels = []
            localError = L10n.coreMessage(error.localizedDescription)
        }
    }

    private func isLocalModelActive(_ model: OllamaModelInfo) -> Bool {
        guard let active = state.activeModelConfig else { return false }
        return active.model == model.name && state.config.providers[active.provider]?.isOllama == true
    }

    private func importLocalModel(_ model: OllamaModelInfo) {
        localError = nil
        let base = OllamaModelDiscovery.normalizedBaseURL(localBaseURL) ?? "http://127.0.0.1:11434"
        let providerID: String
        if let existing = state.config.providers.values.first(where: { $0.isOllama }) {
            providerID = existing.id
            var provider = existing
            provider.baseURL = base
            provider.enabled = true
            state.config.providers[providerID] = provider
        } else {
            var id = "ollama"
            while state.config.providers[id] != nil { id += "-local" }
            providerID = id
            state.config.providers[id] = ProviderConfig(
                id: id,
                name: L10n.t("Ollama 本地", "Local Ollama"),
                type: "ollama",
                baseURL: base,
                enabled: true,
                apiFormat: .chatCompletions
            )
        }

        let modelID: String
        if let existingID = state.config.models.first(where: {
            $0.value.provider == providerID && $0.value.model == model.name
        })?.key {
            modelID = existingID
            if var existing = state.config.models[existingID] {
                existing.name = model.suggestedDisplayName
                existing.capabilities = model.agentCapabilities
                existing.contextWindow = model.contextWindow
                existing.maxOutputTokens = model.maxOutputTokens
                existing.autoContextWindow = false
                existing.enabled = true
                state.config.models[existingID] = existing
            }
        } else {
            var id = model.suggestedModelID
            var suffix = 2
            while state.config.models[id] != nil {
                id = "\(model.suggestedModelID)-\(suffix)"
                suffix += 1
            }
            modelID = id
            state.config.models[id] = ModelConfig(
                id: id,
                provider: providerID,
                model: model.name,
                name: model.suggestedDisplayName,
                capabilities: model.agentCapabilities,
                enabled: true,
                auxiliaryOnly: false,
                contextWindow: model.contextWindow,
                maxOutputTokens: model.maxOutputTokens,
                temperature: 0.4,
                autoContextWindow: false
            )
        }

        let groupID = state.config.defaultModelGroup
        var group = state.config.modelGroups[groupID]
            ?? ModelGroup(id: groupID, name: L10n.t("默认模型组", "Default model group"), purpose: "agent", models: [])
        group.models.removeAll { $0 == modelID }
        group.models.insert(modelID, at: 0)
        state.config.modelGroups[groupID] = group
        state.saveConfig()
        localMessage = L10n.t("已接入 \(model.suggestedDisplayName) 并设为首选(已保存)。可在 Agent 回退链或聊天模型面板切换。", "Imported \(model.suggestedDisplayName) and set it as preferred (saved). You can switch it in the Agent fallback chain or the chat model panel.")
    }

    private func loadKeys() {
        guard draftKeys.isEmpty else { return }
        for id in providerIDs {
            draftKeys[id] = state.providerKey(id)
        }
    }

    private func save() {
        let misplaced = state.config.models.filter {
            APIKeyDetector.looksLikeAPIKey($0.value.model)
        }
        guard misplaced.isEmpty else {
            errorMessage = L10n.t("模型名不能填 API Key:请把 Key 填到上方 API Key 字段,模型名填 deepseek-chat 等真实模型 id。", "The model name cannot be an API key. Put the key in the API Key field above and use a real model ID such as deepseek-chat as the model name.")
            return
        }
        errorMessage = nil
        for (id, key) in draftKeys {
            state.setProviderKey(key, providerID: id)
        }
        state.saveConfig()
    }

    // MARK: - 回退链

    private var groupSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.t("Agent 回退链", "Agent fallback chain")).font(.headline)
                Spacer()
                Menu(L10n.t("加入模型", "Add model")) {
                    ForEach(availableModelIDs, id: \.self) { id in
                        Button(L10n.displayModelName(state.config.models[id]?.name ?? id)) { addToGroup(id) }
                    }
                }
                .disabled(availableModelIDs.isEmpty)
            }
            Text(L10n.t("按顺序尝试;首个模型请求失败时自动切换下一个。", "Tried in order; if the first model request fails, the next is used automatically."))
                .font(.caption)
                .foregroundStyle(.secondary)

            if groupModels.isEmpty {
                Text(L10n.t("尚未加入模型,Agent 将使用本地回退回复。", "No models added yet; the Agent will use local fallback replies."))
                    .font(.caption)
                    .foregroundStyle(.orange)
            }
            ForEach(Array(groupModels.enumerated()), id: \.element) { index, modelID in
                HStack(spacing: 8) {
                    Text("\(index + 1).")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(L10n.displayModelName(state.config.models[modelID]?.name ?? modelID))
                            .font(.callout)
                        Text("\(state.config.models[modelID]?.provider ?? "?") / \(state.config.models[modelID]?.model ?? "?")")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { move(index, -1) } label: { Image(systemName: "arrow.up") }
                        .disabled(index == 0)
                    Button { move(index, 1) } label: { Image(systemName: "arrow.down") }
                        .disabled(index == groupModels.count - 1)
                    Button(role: .destructive) { removeFromGroup(modelID) } label: {
                        Image(systemName: "minus.circle")
                    }
                }
                .padding(7)
                .background(.quaternary.opacity(0.2), in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    // MARK: - 提供商

    private var providersSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.t("提供商", "Providers")).font(.headline)
                Spacer()
                Button(L10n.t("添加", "Add")) { addProvider() }
            }
            Text(L10n.t("“OpenAI 兼容”指端点/鉴权类型；实际响应格式由下方“API 协议”决定。", "“OpenAI compatible” refers to the endpoint/auth type; the actual response format is determined by “API protocol” below."))
                .font(.caption2)
                .foregroundStyle(.secondary)
            ForEach(providerIDs, id: \.self) { id in
                let binding = providerBinding(id)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        // 旧 config 里默认 provider 名是中文；英文界面按显示层映射，避免出现中文（不写回配置除非用户编辑）。
                        TextField(L10n.t("名称", "Name"), text: providerDisplayNameBinding(id))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 110)
                        Text(L10n.t("端点类型", "Endpoint type"))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                        Picker("", selection: binding.type) {
                            Text(L10n.t("OpenAI 兼容", "OpenAI compatible")).tag("openai_compatible")
                            Text("Ollama").tag("ollama")
                        }
                        .labelsHidden()
                        .frame(width: 130)
                        TextField("Base URL", text: binding.baseURL)
                            .textFieldStyle(.roundedBorder)
                        Toggle(L10n.t("启用", "Enabled"), isOn: binding.enabled)
                            .labelsHidden()
                        Button(role: .destructive) { removeProvider(id) } label: {
                            Image(systemName: "trash")
                        }
                    }
                    HStack {
                        Text("API Key")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        SecureField(L10n.t("未配置", "Not configured"), text: keyBinding(id))
                            .textFieldStyle(.roundedBorder)
                    }
                    HStack(spacing: 6) {
                        Text(L10n.t("API 协议", "API protocol"))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Picker("", selection: binding.apiFormat) {
                            ForEach(ProviderAPIFormat.allCases) { format in
                                Text(format.title).tag(format)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 190)
                        .disabled(binding.wrappedValue.type == "ollama")
                        .help(L10n.t("Chat Completions 是默认；Responses / Anthropic Messages 需要端点支持对应协议", "Chat Completions is the default; Responses / Anthropic Messages require an endpoint that supports the corresponding protocol"))
                        Text(formatHint(binding.wrappedValue))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                    }
                }
                .padding(8)
                .background(.quaternary.opacity(0.2), in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    // MARK: - 模型

    private var modelsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(L10n.t("模型", "Models")).font(.headline)
                Spacer()
                Button(L10n.t("添加", "Add")) { addModel() }
            }
            ForEach(modelIDs, id: \.self) { id in
                let binding = modelBinding(id)
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        TextField(L10n.t("展示名", "Display name"), text: modelDisplayNameBinding(id))
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 120)
                        TextField(L10n.t("模型名", "Model name"), text: modelNameBinding(id))
                            .textFieldStyle(.roundedBorder)
                        Picker("", selection: binding.provider) {
                            ForEach(providerIDs, id: \.self) { providerID in
                                Text(providerID).tag(providerID)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 110)
                        Toggle(L10n.t("启用", "Enabled"), isOn: binding.enabled)
                        Button(role: .destructive) { removeModel(id) } label: {
                            Image(systemName: "trash")
                        }
                    }
                    if APIKeyDetector.looksLikeAPIKey(binding.wrappedValue.model) {
                        Text(L10n.t("这看起来像 API Key,请填到上方 API Key 字段。", "This looks like an API key; put it in the API Key field above."))
                            .font(.caption2)
                            .foregroundStyle(.red)
                    }
                    HStack(spacing: 10) {
                        Toggle(L10n.t("自动上下文", "Auto context"), isOn: autoContextBinding(id))
                            .font(.caption)
                        if let detected = ModelContextResolver.contextWindow(for: binding.wrappedValue.model) {
                            Text(L10n.t("检测到 \(ModelContextResolver.formatted(detected))", "Detected \(ModelContextResolver.formatted(detected))"))
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    HStack {
                        Stepper(
                            L10n.t("窗口 \(ModelContextResolver.formatted(binding.wrappedValue.contextWindow))", "Window \(ModelContextResolver.formatted(binding.wrappedValue.contextWindow))"),
                            value: contextWindowBinding(id),
                            in: 1_024...200_000_000,
                            step: 1_048_576
                        )
                        Stepper(
                            L10n.t("输出 \(binding.wrappedValue.maxOutputTokens)", "Output \(binding.wrappedValue.maxOutputTokens)"),
                            value: binding.maxOutputTokens,
                            in: 128...131_072,
                            step: 512
                        )
                        Toggle(L10n.t("工具", "Tools"), isOn: capabilityBinding(binding, "tools"))
                        Toggle(L10n.t("视觉", "Vision"), isOn: capabilityBinding(binding, "vision"))
                        Toggle(L10n.t("仅辅助", "Auxiliary only"), isOn: binding.auxiliaryOnly)
                    }
                    .font(.caption)
                }
                .padding(8)
                .background(.quaternary.opacity(0.2), in: RoundedRectangle(cornerRadius: 6))
            }
        }
    }

    // MARK: - Bindings

    private func modelNameBinding(_ id: String) -> Binding<String> {
        Binding(
            get: { state.config.models[id]?.model ?? "" },
            set: { newValue in
                guard var model = state.config.models[id] else { return }
                let old = model.model
                model.model = newValue
                if model.name.isEmpty || model.name == old {
                    model.name = newValue
                }
                if model.autoContextWindow,
                   let detected = ModelContextResolver.contextWindow(for: newValue) {
                    model.contextWindow = detected
                }
                state.config.models[id] = model
            }
        )
    }

    private func autoContextBinding(_ id: String) -> Binding<Bool> {
        Binding(
            get: { state.config.models[id]?.autoContextWindow ?? true },
            set: { enabled in
                guard var model = state.config.models[id] else { return }
                model.autoContextWindow = enabled
                if enabled, let detected = ModelContextResolver.contextWindow(for: model.model) {
                    model.contextWindow = detected
                }
                state.config.models[id] = model
            }
        )
    }

    private func contextWindowBinding(_ id: String) -> Binding<Int> {
        Binding(
            get: { state.config.models[id]?.contextWindow ?? 32_768 },
            set: { value in
                guard var model = state.config.models[id] else { return }
                model.contextWindow = max(1_024, value)
                // 手动调窗口意味着接管自动检测。
                model.autoContextWindow = false
                state.config.models[id] = model
            }
        )
    }

    private func formatHint(_ provider: ProviderConfig) -> String {
        if provider.type == "ollama" { return L10n.t("Ollama 仅支持 Chat Completions", "Ollama supports Chat Completions only") }
        return provider.apiFormat.uiDetail
    }


    /// Core 的 Ollama 能力摘要为中文固定文案；英文界面在这里映射展示（不改 Core 模型/测试）。
    private func localizedCapabilityText(_ raw: String) -> String {
        guard L10n.isEnglish else { return raw }
        return raw
            .replacingOccurrences(of: "工具", with: "Tools")
            .replacingOccurrences(of: "视觉", with: "Vision")
            .replacingOccurrences(of: "思考", with: "Thinking")
            .replacingOccurrences(of: "对话", with: "Chat")
    }

    private func providerDisplayNameBinding(_ id: String) -> Binding<String> {
        Binding(
            get: { L10n.displayProviderName(state.config.providers[id]?.name ?? id) },
            set: { newValue in
                guard var provider = state.config.providers[id] else { return }
                provider.name = newValue
                state.config.providers[id] = provider
            }
        )
    }

    private func modelDisplayNameBinding(_ id: String) -> Binding<String> {
        Binding(
            get: { L10n.displayModelName(state.config.models[id]?.name ?? "") },
            set: { newValue in
                guard var model = state.config.models[id] else { return }
                model.name = newValue
                state.config.models[id] = model
            }
        )
    }

    private func providerBinding(_ id: String) -> Binding<ProviderConfig> {
        Binding(
            get: { state.config.providers[id] ?? ProviderConfig(id: id, name: id) },
            set: { state.config.providers[id] = $0 }
        )
    }

    private func modelBinding(_ id: String) -> Binding<ModelConfig> {
        Binding(
            get: {
                state.config.models[id]
                    ?? ModelConfig(id: id, provider: providerIDs.first ?? "default", model: id)
            },
            set: { state.config.models[id] = $0 }
        )
    }

    private func keyBinding(_ id: String) -> Binding<String> {
        Binding(
            get: { draftKeys[id] ?? "" },
            set: { draftKeys[id] = $0 }
        )
    }

    private func capabilityBinding(_ binding: Binding<ModelConfig>, _ capability: String) -> Binding<Bool> {
        Binding(
            get: { binding.wrappedValue.capabilities.contains(capability) },
            set: { enabled in
                var capabilities = binding.wrappedValue.capabilities
                if enabled {
                    if !capabilities.contains(capability) { capabilities.append(capability) }
                } else {
                    capabilities.removeAll { $0 == capability }
                }
                binding.wrappedValue.capabilities = capabilities
            }
        )
    }

    // MARK: - 操作

    private func addProvider() {
        var index = 1
        while state.config.providers["provider-\(index)"] != nil { index += 1 }
        let id = "provider-\(index)"
        state.config.providers[id] = ProviderConfig(id: id, name: L10n.t("提供商 \(index)", "Provider \(index)"))
        draftKeys[id] = ""
    }

    private func removeProvider(_ id: String) {
        state.config.providers.removeValue(forKey: id)
        for modelID in state.config.models.filter({ $0.value.provider == id }).map(\.key) {
            removeModel(modelID)
        }
        draftKeys.removeValue(forKey: id)
    }

    private func addModel() {
        if providerIDs.isEmpty { addProvider() }
        var index = 1
        while state.config.models["model-\(index)"] != nil { index += 1 }
        let id = "model-\(index)"
        state.config.models[id] = ModelConfig(
            id: id,
            provider: providerIDs.first ?? "default",
            model: "gpt-4o-mini",
            name: L10n.t("模型 \(index)", "Model \(index)")
        )
        addToGroup(id)
    }

    private func removeModel(_ id: String) {
        state.config.models.removeValue(forKey: id)
        removeFromGroup(id)
    }

    private func addToGroup(_ id: String) {
        guard !groupModels.contains(id) else { return }
        state.config.modelGroups[groupID]?.models.append(id)
    }

    private func removeFromGroup(_ id: String) {
        state.config.modelGroups[groupID]?.models.removeAll { $0 == id }
    }

    private func move(_ index: Int, _ offset: Int) {
        var models = groupModels
        let target = index + offset
        guard models.indices.contains(index), models.indices.contains(target) else { return }
        models.swapAt(index, target)
        state.config.modelGroups[groupID]?.models = models
    }
}
