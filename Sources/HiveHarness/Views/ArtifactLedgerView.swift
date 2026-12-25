import AppKit
import SwiftUI
import HiveHarnessCore

/// N11a: 独立产物台账(版本/hash/来源/保留期/blob)。
struct ArtifactLedgerView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L10n.t("产物台账", "Artifact ledger"))
                            .font(.title2.weight(.bold))
                        Text(L10n.t("独立于会话/工作区文件的产物索引:版本、SHA-256、来源 run/tool、保留期与内容寻址快照。清理会话不会丢索引。", "An artifact index independent of chat sessions and workspace files: versions, SHA-256, source run/tool, retention, and content-addressed snapshots. Clearing a chat does not remove the index."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        state.refreshArtifacts()
                    } label: {
                        Label(L10n.t("刷新", "Refresh"), systemImage: "arrow.clockwise")
                    }
                    Button(role: .destructive) {
                        state.pruneArtifacts()
                    } label: {
                        Label(L10n.t("清理过期", "Purge expired"), systemImage: "trash")
                    }
                }

                if let message = state.artifactLedgerMessage {
                    Text(message).font(.caption).foregroundStyle(.secondary)
                }

                if state.artifactRecords.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L10n.t("还没有产物记录", "No artifact records yet")).font(.headline)
                        Text(L10n.t("Agent 通过工具写出/修改文件后会自动记入台账(需在 App 内运行;CLI/headless 记录在各自 --data-dir/artifacts)。也可手动调用 ArtifactLedger.record(fileURL:…)。", "Files written or changed by the Agent through tools are recorded automatically (requires running in the app; CLI/headless records go to each --data-dir/artifacts). You can also call ArtifactLedger.record(fileURL:…) manually."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Text(L10n.t("目录: ~/Library/Application Support/HiveHarness/artifacts/index.jsonl · blobs/<sha256>", "Directory: ~/Library/Application Support/HiveHarness/artifacts/index.jsonl · blobs/<sha256>"))
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .textSelection(.enabled)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .hiveCard(padding: 0, corner: 10)
                } else {
                    ForEach(state.artifactRecords) { record in
                        recordRow(record)
                    }
                }

                Text(L10n.t("""
                说明:
                • 同路径多次产出会递增 version;内容快照保存在 blobs/<sha256>(≤50MB/文件),默认保留 30 天;"清理过期"删除过期记录与无引用 blob。
                • 记录独立于 chat sessions/workspace;即使会话被清空/文件被覆盖,台账与 blob 仍可用于审计或恢复。
                • 恢复/在 Finder 中显示只操作本地文件;不会自动打开不可信文档。
                • 索引不保存文件正文;只保存路径/hash/大小/来源。
                """, "\n                Notes:\n                • Producing the same path again increments version; content snapshots are stored in blobs/<sha256> (≤50 MB per file) and kept for 30 days by default; \"Purge expired\" removes expired records and unreferenced blobs.\n                • The ledger is independent of chat sessions and the workspace: even if a chat is cleared or a file is overwritten, the ledger and blobs remain available for auditing or restore.\n                • Restore / Reveal in Finder only touch local files; untrusted documents are never opened automatically.\n                • The index does not store file contents; it stores only path/hash/size/source.\n                "))
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(4)
        }
        .onAppear { state.refreshArtifacts() }
    }

    private func recordRow(_ record: ArtifactRecord) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 7) {
                Image(systemName: icon(record.kind))
                    .foregroundStyle(.secondary)
                Text(record.name).font(.callout.weight(.semibold)).lineLimit(1)
                Text("v\(record.version)").font(.caption2.monospacedDigit()).foregroundStyle(.secondary)
                Text(record.kind).font(.caption2).foregroundStyle(.secondary)
                Spacer()
                Button(L10n.t("在 Finder 中显示", "Reveal in Finder")) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: record.path)])
                }
                .controlSize(.small)
                Button(L10n.t("恢复为…", "Restore as…")) { restore(record) }
                    .controlSize(.small)
                    .disabled(record.blob == nil)
            }
            Text(record.workspaceRelativePath ?? record.path)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .textSelection(.enabled)
            HStack(spacing: 8) {
                Text("sha256 \(record.shortHash)…").textSelection(.enabled)
                Text("\(record.size) B")
                Text(record.createdAt.hiveFormatted(date: .abbreviated, time: .shortened))
                if let run = record.runID { Text("run \(run.prefix(8))") }
                if let tool = record.tool { Text(tool) }
                if let thread = record.threadID { Text("thread \(thread.prefix(14))") }
                if let expires = record.expiresAt { Text(L10n.t("保留至 \(expires.hiveFormatted(date: .abbreviated, time: .omitted))", "Retained until \(expires.hiveFormatted(date: .abbreviated, time: .omitted))")) }
            }
            .font(.caption2)
            .foregroundStyle(.tertiary)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .hiveCard(padding: 0, corner: 10)
    }

    private func icon(_ kind: String) -> String {
        switch kind {
        case "html": return "safari"
        case "pdf": return "doc.richtext"
        case "image": return "photo"
        case "office": return "doc.text"
        case "text": return "text.alignleft"
        case "code": return "chevron.left.forwardslash.chevron.right"
        default: return "doc"
        }
    }

    private func restore(_ record: ArtifactRecord) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = record.name
        panel.canCreateDirectories = true
        panel.title = L10n.t("恢复产物到…", "Restore artifact to…")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            _ = try ArtifactLedger(directory: ArtifactLedger.defaultDirectory).restore(recordID: record.id, to: url)
            state.artifactLedgerMessage = L10n.t("已恢复 v\(record.version) → \(url.path)", "Restored v\(record.version) → \(url.path)")
        } catch {
            state.artifactLedgerMessage = L10n.t("恢复失败: \(error.localizedDescription)", "Restore failed: \(error.localizedDescription)")
        }
    }
}
