import SwiftUI
import HiveHarnessCore

/// N11b: 插件/技能供应链安全审计、权限清单、隔离与恢复。
struct SupplyChainView: View {
    @Environment(AppState.self) private var state

    private var report: SupplyChainAuditReport {
        state.supplyChainReport ?? SupplyChainAuditReport(generatedAt: Date(), items: [])
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("供应链安全", "Supply chain security"))
                            .font(.title2.weight(.bold))
                        Text(L10n.t("技能/插件的权限清单、内容哈希、Ed25519 签名信任、篡改检测与隔离恢复。HIVE 只执行声明式 SKILL/MCP。", "Permission manifests, content hashes, Ed25519 signature trust, tamper detection, and quarantine/restore for skills and plugins. HIVE only runs declarative SKILL/MCP."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { state.refreshSupplyChain() } label: { Label(L10n.t("重新审计", "Re-audit"), systemImage: "arrow.clockwise") }
                }

                if let message = state.supplyChainMessage {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }

                HStack(spacing: 12) {
                    stat(L10n.t("全部", "All"), report.items.count, .secondary)
                    stat(L10n.t("有效签名", "Valid signature"), report.validCount, .green)
                    stat(L10n.t("未签名", "Unsigned"), report.unsignedCount, .orange)
                    stat(L10n.t("未盖章", "Unstamped"), report.unstampedCount, .secondary)
                    stat(L10n.t("被篡改", "Tampered"), report.tamperedCount, .red)
                    stat(L10n.t("未信任签名", "Untrusted signature"), report.untrustedCount, .orange)
                    stat(L10n.t("高风险", "High risk"), report.highRiskCount, .red)
                    Spacer()
                }
                .padding(10)
                .frame(maxWidth: .infinity, alignment: .leading)
                .hiveCard(padding: 0, corner: 10)

                if report.items.isEmpty {
                    Text(L10n.t("还没有用户安装的技能或插件。通过市场安装技能/插件工坊创建后重新审计。", "No user-installed skills or plugins yet. Install from the marketplace or create one in Plugin Studio, then re-audit."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .hiveCard(padding: 0, corner: 10)
                } else {
                    ForEach(report.items) { item in itemRow(item) }
                }

                if !state.supplyChainQuarantine.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.t("隔离区", "Quarantine")).font(.headline)
                        ForEach(state.supplyChainQuarantine) { record in
                            HStack(spacing: 8) {
                                Text(record.name).font(.caption.weight(.medium))
                                Text(record.kind?.rawValue ?? "-").font(.caption2).foregroundStyle(.secondary)
                                Text(record.quarantinedAt.hiveFormatted(date: .abbreviated, time: .shortened)).font(.caption2).foregroundStyle(.secondary)
                                Spacer()
                                Button(L10n.t("恢复", "Restore")) { state.restoreSupplyChainQuarantine(record) }
                                    .controlSize(.small)
                            }
                            Text(L10n.t("原因: \(record.reason) · 原路径: \(record.originalPath)", "Reason: \(record.reason) · Original path: \(record.originalPath)"))
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                                .lineLimit(2)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .hiveCard(padding: 0, corner: 10)
                }

                Text(L10n.t("""
                说明:
                • 盖章(`.hive-supplychain.json`)记录每个文件的 SHA-256 与权限清单;签名使用本地 Ed25519 key(Keychain `supplychain.signing_key`),信任库在 supplychain/trusted_keys.json。
                • 审计不修改文件;"隔离"会把技能/插件目录移入 supplychain/quarantine(可从本页恢复);已安装技能的版本备份/回滚仍走技能页(`_versions`)。
                • 权限清单仅用于展示:HIVE 不执行插件 TypeScript/handler/hooks/commands;MCP 服务器由 MCP 注册表单独管理,不自动启动。
                • 无签名的盖章内容只能证明"与盖章时一致",不证明来源;有效的受信任签名才标记为 valid。
                • CLI: hive supplychain audit|stamp|verify|trust|quarantine|restore|list-quarantine
                """, "\n                Notes:\n                • Stamping (`.hive-supplychain.json`) records each file's SHA-256 and permission manifest; signatures use a local Ed25519 key (Keychain `supplychain.signing_key`), with the trust store at supplychain/trusted_keys.json.\n                • Auditing does not modify files; \"Quarantine\" moves the skill/plugin directory into supplychain/quarantine (restorable from this page). Skill version backups/rollbacks still live on the Skills page (`_versions`).\n                • The permission manifest is informational only: HIVE does not execute plugin TypeScript/handlers/hooks/commands; MCP servers are managed separately by the MCP registry and are never auto-started.\n                • Unsigned stamped content only proves it matches the stamp, not its origin; only a valid, trusted signature is marked valid.\n                • CLI: hive supplychain audit|stamp|verify|trust|quarantine|restore|list-quarantine\n                "))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(4)
        }
        .onAppear { state.refreshSupplyChain() }
    }

    private func stat(_ title: String, _ count: Int, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text("\(count)").font(.title3.weight(.semibold).monospacedDigit()).foregroundStyle(color)
            Text(title).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(minWidth: 54)
    }

    private func itemRow(_ item: SupplyChainItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Image(systemName: item.kind == .skill ? "text.book.closed" : "puzzlepiece.extension")
                    .foregroundStyle(.secondary)
                Text(item.name).font(.callout.weight(.semibold)).lineLimit(1)
                Text(item.version).font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                badge(item.kind.rawValue, .blue)
                badge(item.status.rawValue, statusColor(item.status))
                badge("risk: \(item.risk)", item.risk == "high" ? .red : (item.risk == "medium" ? .orange : .green))
                Spacer()
                Button(L10n.t("隔离", "Quarantine")) { state.quarantineSupplyChainItem(item) }
                    .controlSize(.small)
                    .disabled(item.status == .tampered && false)
            }
            Text(item.directory)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .lineLimit(2)
                .textSelection(.enabled)
            HStack(spacing: 8) {
                Text("id \(item.id)")
                Text(L10n.t("来源 \(item.source)", "Source \(item.source)"))
                Text(L10n.t("\(item.fileCount) 文件", "\(item.fileCount) files"))
                Text("hash \(item.contentHash.prefix(12))…").textSelection(.enabled)
                if let key = item.signatureKeyID { Text("key \(key)") }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            if !item.permissions.notes.isEmpty {
                Text(item.permissions.notes.joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !item.issues.isEmpty {
                ForEach(Array(item.issues.enumerated()), id: \.offset) { _, issue in
                    Text("• \(issue)").font(.caption2).foregroundStyle(item.status == .tampered || item.status == .untrusted ? .red : .orange)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hiveCard(padding: 0, corner: 10)
    }

    private func badge(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(color.opacity(0.14), in: Capsule())
            .foregroundStyle(color)
    }

    private func statusColor(_ status: SupplyChainStatus) -> Color {
        switch status {
        case .valid: return .green
        case .unsigned: return .orange
        case .unstamped: return .secondary
        case .tampered, .untrusted: return .red
        }
    }
}
