import CryptoKit
import Darwin
import Foundation

public struct WorkspaceCheckpointEntry: Codable, Sendable, Equatable, Identifiable {
    public let relativePath: String
    /// added / modified / deleted
    public let changeKind: String
    public let beforeHash: String?
    public let afterHash: String?
    public let beforeSize: Int?
    public let afterSize: Int?

    public var id: String { relativePath }
    public var isAdded: Bool { changeKind == "added" }
    public var isDeleted: Bool { changeKind == "deleted" }
    public var isModified: Bool { changeKind == "modified" }
}

public struct WorkspaceCheckpoint: Codable, Sendable, Equatable, Identifiable {
    public let id: String
    public let runID: String
    public let threadID: String
    public let persona: String
    public let workspacePath: String
    public let createdAt: Date
    public let completedAt: Date
    public let status: String
    public let entries: [WorkspaceCheckpointEntry]
    public let manifestFileCount: Int
    /// 快照因文件数量/大小/二进制限制而不完整时为 true。
    public let truncated: Bool
    public let snapshotCharacters: Int

    public init(
        runID: String,
        threadID: String,
        persona: String,
        workspacePath: String,
        createdAt: Date,
        completedAt: Date,
        status: String,
        entries: [WorkspaceCheckpointEntry],
        manifestFileCount: Int,
        truncated: Bool,
        snapshotCharacters: Int
    ) {
        self.id = runID
        self.runID = runID
        self.threadID = threadID
        self.persona = persona
        self.workspacePath = workspacePath
        self.createdAt = createdAt
        self.completedAt = completedAt
        self.status = status
        self.entries = entries
        self.manifestFileCount = manifestFileCount
        self.truncated = truncated
        self.snapshotCharacters = snapshotCharacters
    }
}

public struct WorkspaceRestoreReport: Sendable, Equatable {
    public let runID: String
    /// 被写回此前内容(修改/删除)的文件。
    public let restored: [String]
    /// 新建文件被删除。
    public let deleted: [String]
    public let forced: Bool

    public var total: Int { restored.count + deleted.count }
}

public enum WorkspaceCheckpointError: Error, LocalizedError, Equatable {
    case invalidPath(String)
    case entryNotFound(String)
    case blobMissing(String)
    case restoreConflict([String])
    case invalidCheckpoint(String)

    public var errorDescription: String? {
        switch self {
        case .invalidPath(let path):
            return "检查点路径不安全或越界: \(path)"
        case .entryNotFound(let path):
            return "检查点中没有该文件: \(path)"
        case .blobMissing(let hash):
            return "检查点内容缺失: \(hash)"
        case .restoreConflict(let paths):
            return "以下文件在本轮之后又被修改,已拒绝恢复以避免覆盖你的改动: \(paths.joined(separator: ", "))。确认要覆盖时可使用强制恢复。"
        case .invalidCheckpoint(let detail):
            return "检查点损坏: \(detail)"
        }
    }
}

/// 工作区文件级 Checkpoint / Rewind(N3)。
///
/// - 每次 run 开始时快照工作区文本文件(内容寻址 blob),结束时 diff 出 added/modified/deleted
/// - 非 Git 工作区可用;跳过隐藏文件、构建/依赖目录、symlink、二进制与超大文件
/// - 恢复前校验当前文件 hash == 本轮结束 hash,防止覆盖用户本轮之后的修改;`force` 可覆盖
/// - manifest 按 runID 保存,保留最近 `retentionLimit` 轮并 GC 无引用 blob
public struct WorkspaceCheckpointStore: Sendable {
    public let directory: URL
    public let retentionLimit: Int

    public static let maxFileBytes = 1_000_000
    public static let maxFiles = 3_000
    public static let maxTotalCharacters = 8_000_000
    public static let maxDepth = 12

    public init(directory: URL? = nil, retentionLimit: Int = 100) {
        self.directory = directory ?? Self.defaultDirectory
        self.retentionLimit = max(1, retentionLimit)
    }

    public static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("HiveHarness/checkpoints", isDirectory: true)
    }

    // MARK: - begin / finalize

    public func begin(
        runID: String,
        threadID: String,
        persona: String,
        workspace: URL
    ) throws -> WorkspaceCheckpointRecorder {
        try ensureDirectories()
        let scan = try scanWorkspace(workspace)
        return WorkspaceCheckpointRecorder(
            store: self,
            runID: runID,
            threadID: threadID,
            persona: persona,
            workspace: workspace,
            createdAt: Date(),
            before: scan.files,
            truncatedBefore: scan.truncated,
            beforeCharacters: scan.characters
        )
    }

    // MARK: - load / prune

    public func loadCheckpoint(runID: String) throws -> WorkspaceCheckpoint? {
        let file = checkpointFile(runID)
        guard FileManager.default.fileExists(atPath: file.path) else { return nil }
        let data = try Data(contentsOf: file)
        do {
            return try JSONDecoder().decode(WorkspaceCheckpoint.self, from: data)
        } catch {
            throw WorkspaceCheckpointError.invalidCheckpoint(error.localizedDescription)
        }
    }

    public func listCheckpoints(threadID: String? = nil, persona: String? = nil, limit: Int = 50) throws -> [WorkspaceCheckpoint] {
        let dir = directory.appendingPathComponent("manifests", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else {
            return []
        }
        var result: [WorkspaceCheckpoint] = []
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let checkpoint = try? JSONDecoder().decode(WorkspaceCheckpoint.self, from: data)
            else { continue }
            if let threadID, checkpoint.threadID != threadID { continue }
            if let persona, checkpoint.persona != persona { continue }
            result.append(checkpoint)
        }
        result.sort { $0.createdAt > $1.createdAt }
        return Array(result.prefix(max(1, limit)))
    }

    /// 保留最近 `keeping` 个 manifest,删除其余 manifest 与不再被引用的 blob。
    @discardableResult
    public func prune(keeping: Int? = nil) throws -> Int {
        let keep = max(1, keeping ?? retentionLimit)
        let manifestsURL = directory.appendingPathComponent("manifests", isDirectory: true)
        guard let files = try? FileManager.default.contentsOfDirectory(at: manifestsURL, includingPropertiesForKeys: nil) else {
            return 0
        }
        var all: [(url: URL, createdAt: Date)] = []
        for file in files where file.pathExtension == "json" {
            guard let data = try? Data(contentsOf: file),
                  let cp = try? JSONDecoder().decode(WorkspaceCheckpoint.self, from: data)
            else { continue }
            all.append((file, cp.createdAt))
        }
        all.sort { $0.createdAt > $1.createdAt }
        var removed = 0
        for item in all.dropFirst(keep) {
            try? FileManager.default.removeItem(at: item.url)
            removed += 1
        }
        let remaining = Array(all.prefix(keep))
        var referenced = Set<String>()
        for item in remaining {
            guard let data = try? Data(contentsOf: item.url),
                  let cp = try? JSONDecoder().decode(WorkspaceCheckpoint.self, from: data)
            else { continue }
            for entry in cp.entries {
                if let before = entry.beforeHash { referenced.insert(before) }
                if let after = entry.afterHash { referenced.insert(after) }
            }
        }
        let blobs = directory.appendingPathComponent("blobs", isDirectory: true)
        if let blobFiles = try? FileManager.default.contentsOfDirectory(at: blobs, includingPropertiesForKeys: nil) {
            for blob in blobFiles where !referenced.contains(blob.lastPathComponent) {
                try? FileManager.default.removeItem(at: blob)
            }
        }
        return removed
    }

    // MARK: - restore

    public func restoreFile(runID: String, relativePath: String, force: Bool = false) throws -> WorkspaceRestoreReport {
        let checkpoint = try requireCheckpoint(runID)
        guard let entry = checkpoint.entries.first(where: { $0.relativePath == relativePath }) else {
            throw WorkspaceCheckpointError.entryNotFound(relativePath)
        }
        let target = try safeTarget(workspacePath: checkpoint.workspacePath, relativePath: relativePath)
        let current = try currentHash(at: target)
        if !force, current != entry.afterHash {
            throw WorkspaceCheckpointError.restoreConflict([relativePath])
        }
        let beforeData = try loadBeforeData(entry)
        if let beforeData {
            try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
            try beforeData.write(to: target, options: .atomic)
            return WorkspaceRestoreReport(runID: runID, restored: [relativePath], deleted: [], forced: force)
        } else {
            if FileManager.default.fileExists(atPath: target.path) {
                try FileManager.default.removeItem(at: target)
            }
            return WorkspaceRestoreReport(runID: runID, restored: [], deleted: [relativePath], forced: force)
        }
    }

    public func restoreTurn(runID: String, force: Bool = false) throws -> WorkspaceRestoreReport {
        let checkpoint = try requireCheckpoint(runID)
        var conflicts: [String] = []
        var targets: [(entry: WorkspaceCheckpointEntry, target: URL, beforeData: Data?)] = []
        for entry in checkpoint.entries {
            let target = try safeTarget(workspacePath: checkpoint.workspacePath, relativePath: entry.relativePath)
            let current = try currentHash(at: target)
            if !force, current != entry.afterHash {
                conflicts.append(entry.relativePath)
                continue
            }
            let beforeData = try loadBeforeData(entry)
            targets.append((entry, target, beforeData))
        }
        guard conflicts.isEmpty else {
            // 预检失败:不写入任何文件。
            throw WorkspaceCheckpointError.restoreConflict(conflicts.sorted())
        }
        var restored: [String] = []
        var deleted: [String] = []
        for item in targets {
            if let beforeData = item.beforeData {
                try FileManager.default.createDirectory(at: item.target.deletingLastPathComponent(), withIntermediateDirectories: true)
                try beforeData.write(to: item.target, options: .atomic)
                restored.append(item.entry.relativePath)
            } else {
                if FileManager.default.fileExists(atPath: item.target.path) {
                    try FileManager.default.removeItem(at: item.target)
                }
                deleted.append(item.entry.relativePath)
            }
        }
        return WorkspaceRestoreReport(runID: runID, restored: restored, deleted: deleted, forced: force)
    }

    /// 读取 blob 文本(供 UI diff);不存在/hash 为 nil 时返回 nil。
    public func content(hash: String?) -> String? {
        guard let hash, !hash.isEmpty else { return nil }
        let url = blobURL(hash)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - internal save

    func save(_ checkpoint: WorkspaceCheckpoint) throws {
        try ensureDirectories()
        let data = try JSONEncoder().encode(checkpoint)
        try data.write(to: checkpointFile(checkpoint.runID), options: .atomic)
        try? prune()
    }

    private func requireCheckpoint(_ runID: String) throws -> WorkspaceCheckpoint {
        guard let checkpoint = try loadCheckpoint(runID: runID) else {
            throw WorkspaceCheckpointError.invalidCheckpoint("找不到运行 \(runID) 的检查点")
        }
        return checkpoint
    }

    private func loadBeforeData(_ entry: WorkspaceCheckpointEntry) throws -> Data? {
        guard let beforeHash = entry.beforeHash else { return nil }
        let data = try? Data(contentsOf: blobURL(beforeHash))
        guard let data else { throw WorkspaceCheckpointError.blobMissing(beforeHash) }
        return data
    }

    private func checkpointFile(_ runID: String) -> URL {
        let safe = runID.map { character -> Character in
            character.isLetter || character.isNumber || character == "-" || character == "_" ? character : "_"
        }
        return directory.appendingPathComponent("manifests", isDirectory: true)
            .appendingPathComponent(String(safe) + ".json")
    }

    private func blobURL(_ hash: String) -> URL {
        directory.appendingPathComponent("blobs", isDirectory: true).appendingPathComponent(hash)
    }

    private func ensureDirectories() throws {
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("manifests", isDirectory: true), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("blobs", isDirectory: true), withIntermediateDirectories: true)
    }

    // MARK: - snapshot

    struct SnapshotFile {
        let hash: String
        let size: Int
        let characters: Int
    }

    struct SnapshotScan {
        var files: [String: SnapshotFile] = [:]
        var truncated = false
        var characters = 0
    }

    private static let ignoredDirectories: Set<String> = [
        ".git", ".build", ".swiftpm", "node_modules", "vendor", "dist", "build",
        "target", "Pods", "DerivedData", ".venv", "venv", ".next", ".gradle",
        "coverage", ".idea", "out",
    ]

    func scanWorkspace(_ workspace: URL) throws -> SnapshotScan {
        var scan = SnapshotScan()
        let root = URL(fileURLWithPath: Self.realPath(workspace.path))
        guard FileManager.default.fileExists(atPath: root.path) else { return scan }
        func scanDirectory(_ directory: URL, depth: Int) {
            guard depth <= Self.maxDepth, !scan.truncated else { return }
            guard let children = try? FileManager.default.contentsOfDirectory(
                at: directory,
                includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey],
                options: []
            ) else { return }
            for child in children.sorted(by: { $0.path < $1.path }) {
                if scan.truncated { return }
                let name = child.lastPathComponent
                if name.hasPrefix(".") { continue }
                let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey])
                if values?.isSymbolicLink == true { continue }
                let real = Self.realPath(child.path)
                guard real == root.path || real.hasPrefix(root.path + "/") else { continue }
                if values?.isDirectory == true {
                    if Self.ignoredDirectories.contains(name) { continue }
                    scanDirectory(child, depth: depth + 1)
                } else if values?.isRegularFile == true {
                    guard scan.files.count < Self.maxFiles,
                          let attributes = try? FileManager.default.attributesOfItem(atPath: child.path),
                          let fileSize = attributes[.size] as? NSNumber,
                          fileSize.intValue <= Self.maxFileBytes
                    else {
                        if scan.files.count >= Self.maxFiles { scan.truncated = true }
                        continue
                    }
                    guard let data = try? Data(contentsOf: child),
                          let text = String(data: data, encoding: .utf8)
                    else { continue }
                    let hash = Self.sha256(data)
                    if !FileManager.default.fileExists(atPath: blobURL(hash).path) {
                        try? data.write(to: blobURL(hash), options: .atomic)
                    }
                    let relative = String(real.dropFirst(root.path.count + 1))
                    scan.files[relative] = SnapshotFile(hash: hash, size: data.count, characters: text.count)
                    scan.characters += text.count
                    if scan.characters > Self.maxTotalCharacters {
                        scan.truncated = true
                        return
                    }
                }
            }
        }
        scanDirectory(root, depth: 0)
        return scan
    }

    static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    private func currentHash(at url: URL) throws -> String? {
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return Self.sha256(data)
    }

    // MARK: - path safety

    func safeTarget(workspacePath: String, relativePath: String) throws -> URL {
        guard !relativePath.isEmpty, !relativePath.hasPrefix("/") else {
            throw WorkspaceCheckpointError.invalidPath(relativePath)
        }
        let parts = relativePath.split(separator: "/", omittingEmptySubsequences: false)
        guard !parts.contains(where: { $0 == ".." || $0.isEmpty || $0 == "." }) else {
            throw WorkspaceCheckpointError.invalidPath(relativePath)
        }
        let root = URL(fileURLWithPath: Self.realPath(workspacePath))
        // 注意:standardizedFileURL 会把 /private/var 折回 /var,与 realpath(root) 不一致;
        // 相对路径已拒绝 .. 和绝对路径,直接拼接即可。
        let target = URL(fileURLWithPath: root.path + "/" + relativePath)
        guard target.path.hasPrefix(root.path + "/") else {
            throw WorkspaceCheckpointError.invalidPath(relativePath)
        }
        // 最近已存在的祖先目录必须仍在工作区内,防止通过 symlink 目录逃逸。
        var ancestor = target.deletingLastPathComponent()
        while !FileManager.default.fileExists(atPath: ancestor.path) {
            let parent = ancestor.deletingLastPathComponent()
            if parent.path == ancestor.path { break }
            ancestor = parent
        }
        let realAncestor = Self.realPath(ancestor.path)
        guard realAncestor == root.path || realAncestor.hasPrefix(root.path + "/") else {
            throw WorkspaceCheckpointError.invalidPath(relativePath)
        }
        if let values = try? target.resourceValues(forKeys: [.isSymbolicLinkKey]), values.isSymbolicLink == true {
            throw WorkspaceCheckpointError.invalidPath(relativePath)
        }
        return target
    }

    static func realPath(_ path: String) -> String {
        path.withCString { pointer in
            guard let resolved = Darwin.realpath(pointer, nil) else {
                return URL(fileURLWithPath: path).standardizedFileURL.path
            }
            defer { free(resolved) }
            return String(cString: resolved)
        }
    }
}

/// 单轮 checkpoint 记录器:begin 时已快照 before;finalize 时比较 after 并落盘 manifest。
public final class WorkspaceCheckpointRecorder: @unchecked Sendable {
    private let store: WorkspaceCheckpointStore
    private let runID: String
    private let threadID: String
    private let persona: String
    private let workspace: URL
    private let createdAt: Date
    private let before: [String: WorkspaceCheckpointStore.SnapshotFile]
    private let truncatedBefore: Bool
    private let beforeCharacters: Int
    private let lock = NSLock()
    private var finalized = false

    init(
        store: WorkspaceCheckpointStore,
        runID: String,
        threadID: String,
        persona: String,
        workspace: URL,
        createdAt: Date,
        before: [String: WorkspaceCheckpointStore.SnapshotFile],
        truncatedBefore: Bool,
        beforeCharacters: Int
    ) {
        self.store = store
        self.runID = runID
        self.threadID = threadID
        self.persona = persona
        self.workspace = workspace
        self.createdAt = createdAt
        self.before = before
        self.truncatedBefore = truncatedBefore
        self.beforeCharacters = beforeCharacters
    }

    @discardableResult
    public func finalize(status: String = "completed") throws -> WorkspaceCheckpoint {
        lock.lock()
        guard !finalized else {
            lock.unlock()
            return try store.loadCheckpoint(runID: runID) ?? WorkspaceCheckpoint(
                runID: runID, threadID: threadID, persona: persona,
                workspacePath: workspace.path, createdAt: createdAt, completedAt: Date(),
                status: status, entries: [], manifestFileCount: 0, truncated: false, snapshotCharacters: 0
            )
        }
        finalized = true
        lock.unlock()

        let after = try store.scanWorkspace(workspace)
        let keys = Set(before.keys).union(after.files.keys).sorted()
        var entries: [WorkspaceCheckpointEntry] = []
        for path in keys {
            let old = before[path]
            let new = after.files[path]
            guard old?.hash != new?.hash else { continue }
            let kind: String
            if old == nil { kind = "added" }
            else if new == nil { kind = "deleted" }
            else { kind = "modified" }
            entries.append(WorkspaceCheckpointEntry(
                relativePath: path,
                changeKind: kind,
                beforeHash: old?.hash,
                afterHash: new?.hash,
                beforeSize: old?.size,
                afterSize: new?.size
            ))
        }
        let checkpoint = WorkspaceCheckpoint(
            runID: runID,
            threadID: threadID,
            persona: persona,
            workspacePath: workspace.path,
            createdAt: createdAt,
            completedAt: Date(),
            status: status,
            entries: entries,
            manifestFileCount: after.files.count,
            truncated: truncatedBefore || after.truncated,
            snapshotCharacters: beforeCharacters + after.characters
        )
        try store.save(checkpoint)
        return checkpoint
    }
}
