import CryptoKit
import Foundation

public enum ArtifactLedgerError: Error, LocalizedError, Equatable {
    case missingFile(String)
    case fileTooLarge(String)
    case invalidRecord(String)
    case missingBlob(String)

    public var errorDescription: String? {
        switch self {
        case .missingFile(let path): return "产物文件不存在: \(path)"
        case .fileTooLarge(let path): return "产物文件超过快照大小上限(50MB): \(path)"
        case .invalidRecord(let reason): return "产物记录无效: \(reason)"
        case .missingBlob(let sha): return "产物内容快照不存在: \(sha)"
        }
    }
}

/// N11a: 产物台账记录(独立于会话/工作区文件;清理会话不丢索引)。
public struct ArtifactRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    /// 原始绝对路径(记录来源)
    public var path: String
    /// 记录时相对工作区的路径(若在 workspace 内)
    public var workspaceRelativePath: String?
    public var name: String
    public var kind: String
    public var size: Int
    public var sha256: String
    public var runID: String?
    public var threadID: String?
    public var persona: String?
    public var tool: String?
    /// tool_output / manual
    public var source: String
    /// 同 path 的递增版本号(1-based)
    public var version: Int
    public var createdAt: Date
    public var expiresAt: Date?
    /// content-addressed blob 文件名(= sha256);nil 表示仅记录元数据
    public var blob: String?

    public var isExpired: Bool { expiresAt.map { $0 <= Date() } ?? false }
    public var shortHash: String { String(sha256.prefix(12)) }
}

public struct ArtifactPruneResult: Sendable, Equatable {
    public let removedRecords: Int
    public let removedBlobs: Int
}

/// JSONL 产物台账 + 内容寻址 blob 快照。
/// 目录:~/Library/Application Support/HiveHarness/artifacts/
/// - index.jsonl 每行一条 ArtifactRecord
/// - blobs/<sha256> 文件内容快照(默认保留 30 天,可 prune)
public final class ArtifactLedger: @unchecked Sendable {
    public static let maxFileBytes = 50 * 1024 * 1024

    public let directory: URL
    public let retentionDays: Int
    public let indexURL: URL
    public let blobsDirectory: URL
    private let lock = NSLock()

    public init(directory: URL? = nil, retentionDays: Int = 30) {
        let dir = directory ?? Self.defaultDirectory
        self.directory = dir
        self.retentionDays = max(1, retentionDays)
        self.indexURL = dir.appendingPathComponent("index.jsonl")
        self.blobsDirectory = dir.appendingPathComponent("blobs", isDirectory: true)
    }

    public static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("HiveHarness/artifacts", isDirectory: true)
    }

    public static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func kind(forExtension ext: String) -> String {
        switch ext.lowercased() {
        case "html", "htm", "xhtml": return "html"
        case "pdf": return "pdf"
        case "png", "jpg", "jpeg", "gif", "webp", "heic", "tiff", "bmp", "svg": return "image"
        case "doc", "docx", "xls", "xlsx", "ppt", "pptx", "pages", "numbers", "key", "rtf": return "office"
        case "md", "markdown", "txt", "json", "yaml", "yml", "csv", "log", "xml", "plist": return "text"
        case "swift", "js", "ts", "tsx", "jsx", "py", "rb", "go", "rs", "java", "kt", "c", "h", "cpp", "hpp", "css", "scss", "sh", "zsh", "sql", "toml":
            return "code"
        default: return "other"
        }
    }

    public func loadRecords() -> [ArtifactRecord] {
        lock.lock()
        defer { lock.unlock() }
        return loadRecordsLocked()
    }

    private func loadRecordsLocked() -> [ArtifactRecord] {
        guard let data = try? Data(contentsOf: indexURL),
              let text = String(data: data, encoding: .utf8)
        else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var records: [ArtifactRecord] = []
        for line in text.split(separator: "\n") {
            guard let lineData = line.data(using: .utf8),
                  let record = try? decoder.decode(ArtifactRecord.self, from: lineData)
            else { continue }
            records.append(record)
        }
        return records
    }

    /// 记录一个产物文件:计算 hash/size/kind、写内容寻址 blob、追加台账(同 path 自动递增版本)。
    @discardableResult
    public func record(
        fileURL: URL,
        runID: String? = nil,
        threadID: String? = nil,
        persona: String? = nil,
        tool: String? = nil,
        workspace: URL? = nil,
        source: String = "tool_output",
        now: Date = Date()
    ) throws -> ArtifactRecord {
        lock.lock()
        defer { lock.unlock() }
        let realPath = WorkspaceCheckpointStore.realPath(fileURL.path)
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: realPath, isDirectory: &isDir), !isDir.boolValue else {
            throw ArtifactLedgerError.missingFile(fileURL.path)
        }
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: realPath)) else {
            throw ArtifactLedgerError.missingFile(fileURL.path)
        }
        guard data.count <= Self.maxFileBytes else {
            throw ArtifactLedgerError.fileTooLarge(fileURL.path)
        }
        let sha = Self.sha256(data)
        let existing = loadRecordsLocked()
        let path = URL(fileURLWithPath: realPath).standardizedFileURL.path
        let version = (existing.filter { $0.path == path }.map(\.version).max() ?? 0) + 1
        let relative: String?
        if let workspace {
            let root = WorkspaceCheckpointStore.realPath(workspace.path)
            let rootPath = URL(fileURLWithPath: root).standardizedFileURL.resolvingSymlinksInPath().path
            if path.hasPrefix(root + "/") {
                relative = String(path.dropFirst(root.count + 1))
            } else if path.hasPrefix(rootPath + "/") {
                relative = String(path.dropFirst(rootPath.count + 1))
            } else {
                relative = nil
            }
        } else {
            relative = nil
        }
        let expires = Calendar(identifier: .gregorian).date(byAdding: .day, value: retentionDays, to: now)
        let record = ArtifactRecord(
            id: UUID().uuidString,
            path: path,
            workspaceRelativePath: relative,
            name: URL(fileURLWithPath: realPath).lastPathComponent,
            kind: Self.kind(forExtension: URL(fileURLWithPath: realPath).pathExtension),
            size: data.count,
            sha256: sha,
            runID: runID,
            threadID: threadID,
            persona: persona,
            tool: tool,
            source: source,
            version: version,
            createdAt: now,
            expiresAt: expires,
            blob: sha
        )
        try FileManager.default.createDirectory(at: blobsDirectory, withIntermediateDirectories: true)
        let blobURL = blobsDirectory.appendingPathComponent(sha)
        if !FileManager.default.fileExists(atPath: blobURL.path) {
            try data.write(to: blobURL, options: .atomic)
        }
        try appendRecordLocked(record)
        return record
    }

    private func appendRecordLocked(_ record: ArtifactRecord) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        var data = try encoder.encode(record)
        data.append(0x0A)
        if !FileManager.default.fileExists(atPath: indexURL.path) {
            FileManager.default.createFile(atPath: indexURL.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: indexURL)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }

    public func list(threadID: String? = nil, limit: Int = 200) -> [ArtifactRecord] {
        let all = loadRecords()
        let filtered = threadID.map { id in all.filter { $0.threadID == id } } ?? all
        return Array(filtered.sorted { $0.createdAt > $1.createdAt }.prefix(max(1, limit)))
    }

    /// 每个 path 的版本历史(按 version 升序)。
    public func versions(of path: String) -> [ArtifactRecord] {
        let key = URL(fileURLWithPath: WorkspaceCheckpointStore.realPath(path)).standardizedFileURL.path
        return loadRecords().filter { $0.path == key }.sorted { $0.version < $1.version }
    }

    /// 从 blob 快照恢复产物到指定位置(默认原路径);不覆盖?由调用方负责目标路径。
    @discardableResult
    public func restore(recordID: String, to destination: URL? = nil) throws -> URL {
        guard let record = loadRecords().first(where: { $0.id == recordID }) else {
            throw ArtifactLedgerError.invalidRecord("找不到产物记录 \(recordID)")
        }
        guard let blob = record.blob else {
            throw ArtifactLedgerError.missingBlob("(metadata only)")
        }
        let blobURL = blobsDirectory.appendingPathComponent(blob)
        guard FileManager.default.fileExists(atPath: blobURL.path) else {
            throw ArtifactLedgerError.missingBlob(blob)
        }
        let target = destination ?? URL(fileURLWithPath: record.path)
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try Data(contentsOf: blobURL)
        try data.write(to: target, options: .atomic)
        return target
    }

    /// 清理过期记录与无引用 blob(保留期默认 30 天)。
    @discardableResult
    public func prune(now: Date = Date()) -> ArtifactPruneResult {
        lock.lock()
        defer { lock.unlock() }
        let all = loadRecordsLocked()
        let kept = all.filter { record in
            guard let expires = record.expiresAt else { return true }
            return expires > now
        }
        let removed = all.count - kept.count
        if removed > 0 {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            let text = kept.compactMap { record -> String? in
                guard let data = try? encoder.encode(record) else { return nil }
                return String(data: data, encoding: .utf8)
            }.joined(separator: "\n")
            try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? (text.isEmpty ? "" : text + "\n").write(to: indexURL, atomically: true, encoding: .utf8)
        }
        let referenced = Set(kept.compactMap(\.blob))
        var removedBlobs = 0
        if let files = try? FileManager.default.contentsOfDirectory(at: blobsDirectory, includingPropertiesForKeys: nil) {
            for file in files where !referenced.contains(file.lastPathComponent) {
                if (try? FileManager.default.removeItem(at: file)) != nil { removedBlobs += 1 }
            }
        }
        return ArtifactPruneResult(removedRecords: removed, removedBlobs: removedBlobs)
    }
}
