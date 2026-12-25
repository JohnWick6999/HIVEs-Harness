import AppKit
import SwiftUI
import HiveHarnessCore

/// 技能管理:内置技能 + 用户 SKILL.md,可启停、查看指令、打开目录。
struct SkillsSettingsView: View {
    @Environment(AppState.self) private var state
    @State private var selected: Skill?
    @State private var selectedProposal: SkillProposal?
    @State private var updateStatuses: [String: MarketplaceUpdateStatus] = [:]
    @State private var checkingUpdates = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(L10n.t("技能", "Skills")).font(.headline)
                Text("\(state.skills.count)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle(
                    L10n.t("自动提炼", "Auto-distill"),
                    isOn: Binding(
                        get: { state.config.agent.autoEvolveSkills },
                        set: {
                            state.config.agent.autoEvolveSkills = $0
                            state.saveConfig()
                        }
                    )
                )
                .toggleStyle(.switch)
                .font(.caption)
                .help(L10n.t("成功且有多次工具调用的任务会在后台反思生成技能提案,批准后才启用", "Successful tasks with multiple tool calls generate skill proposals in the background; proposals only take effect after approval"))
                Spacer()
                Button(L10n.t("打开目录", "Open folder")) {
                    NSWorkspace.shared.open(state.skillsDirectory)
                }
                Button(checkingUpdates ? L10n.t("检查中…", "Checking…") : L10n.t("检查更新", "Check for updates")) {
                    Task {
                        checkingUpdates = true
                        updateStatuses = await state.checkAllSkillUpdates()
                        checkingUpdates = false
                    }
                }
                .disabled(checkingUpdates)
                Menu(L10n.t("维护", "Maintenance")) {
                    Button(L10n.t("归档 30 天未用技能", "Archive skills unused for 30 days")) {
                        state.archiveStaleSkills()
                    }
                    Button(L10n.t("重新载入", "Reload")) {
                        state.reloadSkills()
                    }
                }
            }
            .padding(12)
            Divider()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 8) {
                    if !state.skillProposals.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack(spacing: 6) {
                                Text(L10n.t("待审技能提案", "Skill proposals awaiting review"))
                                    .font(.caption.weight(.semibold))
                                Text("\(state.skillProposals.count)")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            ForEach(state.skillProposals) { proposal in
                                proposalRow(proposal)
                            }
                        }
                        .padding(.bottom, 6)
                        Divider()
                    }
                    if state.skills.isEmpty {
                        Text(L10n.t("暂无技能。可把含 SKILL.md 的目录放入技能目录。", "No skills yet. Place a directory containing SKILL.md in the skills folder."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.top, 8)
                    }
                    ForEach(state.skills) { skill in
                        skillRow(skill)
                    }
                }
                .padding(12)
            }
        }
        .sheet(item: $selected) { skill in
            SkillDetailView(skill: skill)
        }
        .sheet(item: $selectedProposal) { proposal in
            SkillProposalDetailView(proposal: proposal)
                .environment(state)
        }
    }

    private func proposalRow(_ proposal: SkillProposal) -> some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "sparkles")
                .foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(proposal.name)
                    .font(.callout.weight(.medium))
                Text(proposal.description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text((proposal.action ?? "create") == "patch" ? L10n.t("更新现有技能", "Update existing skill") : L10n.t("新建技能", "New skill"))
                        .font(.caption2)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(.orange.opacity(0.15), in: Capsule())
                    if let target = proposal.targetID {
                        Text(target).font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if !proposal.reason.isEmpty {
                    Text(L10n.t("理由: \(proposal.reason)", "Reason: \(proposal.reason)"))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(2)
                }
                if let warnings = proposal.warnings, !warnings.isEmpty {
                    Text(warnings.joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(.orange)
                        .lineLimit(2)
                }
            }
            Spacer()
            Button(L10n.t("查看", "View")) { selectedProposal = proposal }
            Button(L10n.t("批准", "Approve")) { state.approveSkillProposal(proposal) }
            Button(L10n.t("拒绝", "Reject")) { state.rejectSkillProposal(proposal) }
        }
        .padding(8)
        .background(.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 6))
    }

    private func skillRow(_ skill: Skill) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Button {
                selected = skill
            } label: {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(L10n.builtinDisplayText(skill.name))
                            .font(.callout.weight(.medium))
                        if skill.isBuiltin {
                            Text(L10n.t("内置", "Built-in"))
                                .font(.caption2)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(.blue.opacity(0.12), in: Capsule())
                        }
                        if skill.marketplace != nil {
                            Text(L10n.t("市场", "Marketplace"))
                                .font(.caption2)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(.green.opacity(0.12), in: Capsule())
                        }
                        if updateStatuses[skill.id]?.isUpdateAvailable == true {
                            Text(L10n.t("可更新", "Update available"))
                                .font(.caption2)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(.orange.opacity(0.15), in: Capsule())
                        }
                        if skill.hasHandler {
                            Text(L10n.t("含 handler", "Has handler"))
                                .font(.caption2)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 1)
                                .background(.orange.opacity(0.12), in: Capsule())
                        }
                    }
                    Text(L10n.builtinDisplayText(skill.description))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    if !skill.tags.isEmpty {
                        Text(skill.tags.map { "#\($0)" }.joined(separator: " "))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    HStack(spacing: 6) {
                        if skill.useCount > 0 {
                            Text(L10n.t("使用 \(skill.useCount) 次", "Used \(skill.useCount)×"))
                        }
                        if skill.isStale {
                            Text(L10n.t("14 天未用", "Unused for 14 days")).foregroundStyle(.orange)
                        }
                    }
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Spacer()

            Toggle(
                "",
                isOn: Binding(
                    get: { skill.enabled },
                    set: { state.setSkillEnabled(skill.id, enabled: $0) }
                )
            )
            .labelsHidden()

            if !skill.isBuiltin {
                Button(role: .destructive) {
                    try? state.skillStore.remove(id: skill.id)
                    state.reloadSkills()
                } label: {
                    Image(systemName: "trash")
                }
                .help(L10n.t("删除用户技能", "Delete user skill"))
            }
        }
        .padding(10)
        .background(.quaternary.opacity(0.2), in: RoundedRectangle(cornerRadius: 6))
    }
}

private struct SkillProposalDetailView: View {
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    let proposal: SkillProposal

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(proposal.name)
                        .font(.title3.weight(.semibold))
                    Text((proposal.action ?? "create") == "patch"
                         ? L10n.t("更新现有技能 \(proposal.targetID ?? "")", "Update existing skill \(proposal.targetID ?? "")")
                         : L10n.t("新建技能", "New skill"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.t("关闭", "Close")) { dismiss() }
            }
            Text(proposal.description)
                .font(.callout)
            if !proposal.reason.isEmpty {
                Text(L10n.t("理由: \(proposal.reason)", "Reason: \(proposal.reason)"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let warnings = proposal.warnings, !warnings.isEmpty {
                ForEach(warnings, id: \.self) { warning in
                    Label(warning, systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            if (proposal.action ?? "create") == "patch",
               let target = proposal.targetID,
               let old = state.skills.first(where: { $0.id == target }) {
                DisclosureGroup(L10n.t("将覆盖的现有技能: \(old.name)", "Existing skill to be overwritten: \(old.name)")) {
                    ScrollView {
                        Text(L10n.builtinDisplayText(old.body))
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .frame(maxHeight: 120)
                }
                .font(.caption)
            }
            Divider()
            Text(L10n.t("提案正文", "Proposal body")).font(.caption.weight(.semibold))
            ScrollView {
                Text(proposal.body)
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button(L10n.t("拒绝", "Reject")) {
                    state.rejectSkillProposal(proposal)
                    dismiss()
                }
                Button(L10n.t("批准并启用", "Approve and enable")) {
                    state.approveSkillProposal(proposal)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(18)
        .frame(width: 700, height: 560)
    }
}

private struct SkillDetailView: View {
    let skill: Skill
    @Environment(AppState.self) private var state
    @Environment(\.dismiss) private var dismiss
    @State private var versions: [SkillVersion] = []
    @State private var updateStatus: MarketplaceUpdateStatus?
    @State private var checkingUpdate = false
    @State private var updateError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(L10n.builtinDisplayText(skill.name))
                        .font(.title3)
                        .fontWeight(.semibold)
                    Text("\(skill.id) · v\(skill.version)\(skill.author.isEmpty ? "" : " · \(skill.author)")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(L10n.t("关闭", "Close")) { dismiss() }
            }
            Text(L10n.builtinDisplayText(skill.description))
                .font(.callout)
            if let market = skill.marketplace {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 8) {
                        Label(L10n.t("市场安装", "Marketplace install"), systemImage: "shippingbox")
                        Text(market.source)
                        Text("ref \(market.ref)")
                        Text("sha256 \(market.sha256.prefix(12))…")
                    }
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    if let url = URL(string: market.installURL) {
                        Link(L10n.t("打开来源", "Open source"), destination: url)
                            .font(.caption2)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.green.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
            }
            Divider()
            ScrollView {
                Text(L10n.builtinDisplayText(skill.body))
                    .font(.system(.body, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if skill.marketplace != nil {
                Divider()
                HStack(spacing: 8) {
                    Text(L10n.t("市场更新", "Marketplace update"))
                        .font(.caption.weight(.semibold))
                    Spacer()
                    Button(checkingUpdate ? L10n.t("检查中…", "Checking…") : L10n.t("检查更新", "Check for updates")) {
                        Task { await checkUpdate() }
                    }
                    .disabled(checkingUpdate)
                    if case .available = updateStatus {
                        Button(L10n.t("更新到最新", "Update to latest")) {
                            Task { await updateSkill() }
                        }
                    }
                }
                switch updateStatus {
                case .upToDate:
                    Text(L10n.t("已是最新版本。", "Already up to date.")).font(.caption2).foregroundStyle(.green)
                case let .available(current, latest):
                    Text(L10n.t("有新版本：\(current.prefix(8))… → \(latest.prefix(8))…", "New version available: \(current.prefix(8))… → \(latest.prefix(8))…"))
                        .font(.caption2)
                        .foregroundStyle(.orange)
                case .unknown:
                    Text(L10n.t("无法检查更新(缺少来源或远端条目)。", "Unable to check for updates (missing source or remote entry)."))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                case nil:
                    EmptyView()
                }
                if let updateError {
                    Text(L10n.coreMessage(updateError)).font(.caption2).foregroundStyle(.red)
                }
            }

            if !skill.isBuiltin {
                Divider()
                HStack {
                    Text(L10n.t("版本历史", "Version history"))
                        .font(.caption.weight(.semibold))
                    Text("\(versions.count)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L10n.t("备份当前", "Back up current")) {
                        state.backupSkill(skill.id)
                        versions = state.skillVersions(skill.id)
                    }
                }
                if versions.isEmpty {
                    Text(L10n.t("暂无历史版本;覆盖安装前会自动备份。", "No previous versions yet; overwriting an install creates a backup automatically."))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 3) {
                            ForEach(versions.prefix(5)) { version in
                                HStack(spacing: 8) {
                                    Text(version.version)
                                        .font(.caption2.monospaced())
                                    Text(version.createdAt.hiveFormatted(date: .numeric, time: .shortened))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                    Spacer()
                                    Button(L10n.t("回滚", "Roll back")) {
                                        state.rollbackSkill(skill.id, version: version.version)
                                        dismiss()
                                    }
                                }
                            }
                        }
                    }
                    .frame(maxHeight: 90)
                }
            }
        }
        .padding(18)
        .frame(width: 680, height: 580)
        .task {
            versions = state.skillVersions(skill.id)
        }
    }

    private func checkUpdate() async {
        checkingUpdate = true
        updateError = nil
        do {
            updateStatus = try await state.checkSkillUpdate(skill)
        } catch {
            updateStatus = .unknown
            updateError = L10n.coreMessage(error.localizedDescription)
        }
        checkingUpdate = false
    }

    private func updateSkill() async {
        checkingUpdate = true
        updateError = nil
        do {
            _ = try await state.updateSkill(skill)
            dismiss()
        } catch {
            updateError = L10n.coreMessage(error.localizedDescription)
        }
        checkingUpdate = false
    }
}
