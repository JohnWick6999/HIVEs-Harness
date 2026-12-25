import AppKit
import SwiftUI
import HiveHarnessCore

/// 设置 → 本地账号（双语、精简；详细说明见 HTML 帮助）。非云账号；仅本机非敏感设置快照。
struct LocalAccountView: View {
    @Environment(AppState.self) private var state
    @AppStorage(L10n.storageKey) private var appLanguage = L10n.defaultLanguage
    @State private var newName = ""
    @State private var renameText = ""
    @State private var showDeleteAlert = false
    @State private var showRestoreAlert = false

    private func tr(_ zh: String, _ en: String) -> String { L10n.t(zh, en, language: appLanguage) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text(tr("本地账号", "Local account")).font(.title2.weight(.bold))
                    HelpHintButton(anchor: "local-account", hint: tr("了解本地账号", "About local accounts"))
                    Spacer()
                }
                Text(tr("可选 · 无密码/邮箱/手机号 · 不联网。仅保存显示名与非敏感设置快照；API Key 永远只在 Keychain。",
                        "Optional · no password/email/phone · never uploaded. Saves a display name and non-sensitive settings snapshot; API keys stay in Keychain."))
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if let notice = state.localAccountNotice { Text(notice).font(.caption).foregroundStyle(.secondary).textSelection(.enabled) }

                if let account = state.localAccount { accountCard(account); settingsActionsCard } else { noAccountCard }

                Text(tr("保存文件：\(state.localAccountStoragePath)\n不含：API Key / Gateway Token、聊天记录、记忆、工作区文件、成本账本、运行日志、产物。\n重装：保留 `~/Documents/HiveHarness/` 时，引导或本页可恢复设置。",
                        "File: \(state.localAccountStoragePath)\nExcluded: API keys / gateway token, chats, memories, workspace files, cost ledger, run logs, artifacts.\nReinstall: if `~/Documents/HiveHarness/` is kept, onboarding or this page can restore your settings."))
                    .font(.caption2).foregroundStyle(.tertiary).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
            }
            .padding(.bottom, 16)
        }
    }

    private func accountCard(_ account: LocalAccount) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            HStack(spacing: 10) {
                Image(systemName: "person.crop.circle.fill").font(.system(size: 32)).foregroundStyle(HiveTheme.amberDeep)
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.displayName).font(.title3.weight(.semibold))
                    Text("\(tr("本地账号", "Local account")) · \(account.id)").font(.caption2).foregroundStyle(.secondary).textSelection(.enabled)
                }
                Spacer()
                Text(tr("本机", "This Mac")).font(.caption2.weight(.semibold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(HiveTheme.amber.opacity(0.14), in: Capsule()).foregroundStyle(HiveTheme.amberDeep)
            }
            HStack(spacing: 14) {
                Label(tr("创建 \(account.createdAt.hiveFormatted(date: .abbreviated, time: .shortened))", "Created \(account.createdAt.hiveFormatted(date: .abbreviated, time: .shortened))"), systemImage: "calendar")
                if let profile = state.localAccountProfile {
                    Label(tr("快照 \(profile.savedAt.hiveFormatted(date: .abbreviated, time: .shortened))", "Snapshot \(profile.savedAt.hiveFormatted(date: .abbreviated, time: .shortened))"), systemImage: "clock.arrow.circlepath")
                }
            }
            .font(.caption2).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                TextField(tr("显示名", "Display name"), text: $renameText).textFieldStyle(.roundedBorder).frame(width: 200)
                Button(tr("重命名", "Rename")) {
                    if state.renameLocalAccount(renameText) { renameText = state.localAccount?.displayName ?? renameText }
                }
                .disabled(renameText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || renameText == account.displayName)
                Spacer()
                Button { revealProfileInFinder() } label: { Label(tr("在 Finder 中显示", "Reveal in Finder"), systemImage: "folder") }.controlSize(.small)
            }
            Toggle(isOn: Binding(get: { state.localAccountAutoSave }, set: { state.setLocalAccountAutoSave($0) })) {
                Text(tr("自动保存设置到本地账号（API Key 不在其中）", "Auto-save settings to local account (API keys excluded)"))
                    .font(.caption)
            }
            .toggleStyle(.switch)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).hiveCard(padding: 0, corner: 12)
        .onAppear { renameText = account.displayName }
        .onChange(of: account.displayName) { _, newValue in renameText = newValue }
    }

    private var settingsActionsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("设置快照", "Settings snapshot")).font(.headline)
            HStack(spacing: 10) {
                Button { state.saveCurrentSettingsToLocalAccount() } label: {
                    Label(tr("保存当前设置", "Save current settings"), systemImage: "square.and.arrow.down")
                }
                Button { showRestoreAlert = true } label: {
                    Label(tr("从本地账号恢复", "Restore from local account"), systemImage: "arrow.counterclockwise")
                }
                .alert(tr("从本地账号恢复设置？", "Restore settings from local account?"), isPresented: $showRestoreAlert) {
                    Button(tr("恢复", "Restore"), role: .destructive) { _ = state.restoreLocalAccountSettings() }
                    Button(tr("取消", "Cancel"), role: .cancel) {}
                } message: { Text(tr("将用快照覆盖当前模型/Agent/外观/成本等非敏感设置；API Key 不受影响。", "Non-sensitive settings (models, agent, appearance, cost…) will be overwritten by the snapshot; API keys are untouched.")) }
                Spacer()
            }
            Text(tr("API Key 不在快照中；请勿公开含私有 Base URL 的账号文件。", "API keys are never in the snapshot; do not share an account file with private base URLs."))
                .font(.caption2).foregroundStyle(.secondary)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).hiveCard(padding: 0, corner: 12)
    }

    private var noAccountCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(tr("还没有本地账号", "No local account yet")).font(.headline)
            Text(tr("创建后可保存显示名与非敏感设置快照；卸载重装后可快速恢复。不需要密码/邮箱/手机号，也不会上传。",
                    "Create one to save a display name and non-sensitive settings snapshot, restorable after reinstalling. No password/email/phone; never uploaded."))
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                TextField(tr("显示名（例如 Beta Tester）", "Display name (e.g. Beta Tester)"), text: $newName)
                    .textFieldStyle(.roundedBorder).frame(width: 260)
                Button(tr("创建本地账号", "Create local account")) {
                    if state.registerLocalAccount(displayName: newName) { newName = "" }
                }
                .disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Text(tr("完全可选；不创建也能正常使用 HIVE。", "Completely optional; HIVE works without one."))
                .font(.caption2).foregroundStyle(.tertiary)
        }
        .padding(12).frame(maxWidth: .infinity, alignment: .leading).hiveCard(padding: 0, corner: 12)
    }

    private func revealProfileInFinder() {
        let url = URL(fileURLWithPath: state.localAccountStoragePath)
        let target = FileManager.default.fileExists(atPath: url.path) ? url : url.deletingLastPathComponent()
        NSWorkspace.shared.activateFileViewerSelecting([target])
    }
}
