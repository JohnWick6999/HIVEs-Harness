import Foundation
import SQLite3

public enum StorageError: Error, Sendable, Equatable {
    case openFailed(String)
    case sqlite(String)
    case encode(String)
}

/// 绑定到 SQLite 语句的值类型
enum SQLiteValue {
    case integer(Int64)
    case real(Double)
    case text(String)
    case null
}

/// SQLite 存储层:零外部依赖,直接封装系统 libsqlite3。
/// 四张表对齐原版(SQLite/MySQL/PG 多驱动精简为 SQLite——Apple 平台单机场景)。
///
/// 线程安全:内部 NSLock 串行化(对应原版 threading.RLock 的设计),
/// 通过 @unchecked Sendable 跨 actor 传递(所有可变状态均在锁内访问)。
public final class SQLiteStore: @unchecked Sendable {
    private let lock = NSLock()
    private var db: OpaquePointer?
    public let path: String

    // MARK: - 生命周期

    public init(path: String) throws {
        self.path = path
        let dir = (path as NSString).deletingLastPathComponent
        try FileManager.default.createDirectory(
            atPath: dir, withIntermediateDirectories: true
        )

        var handle: OpaquePointer?
        let rc = sqlite3_open(path, &handle)
        guard rc == SQLITE_OK, let handle else {
            let message = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "无法打开数据库"
            throw StorageError.openFailed(message)
        }
        db = handle
        lock.lock()
        defer { lock.unlock() }
        try execLocked("PRAGMA journal_mode=WAL")
        try execLocked("PRAGMA foreign_keys=ON")
        try migrateLocked()
    }

    deinit {
        // 应用生命周期内单例持有;进程退出时系统回收
        if let db {
            sqlite3_close(db)
        }
    }

    // MARK: - Schema

    private func migrateLocked() throws {
        try execLocked("""
            CREATE TABLE IF NOT EXISTS chat_records (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                persona TEXT NOT NULL,
                role TEXT NOT NULL,
                content TEXT NOT NULL,
                created_at TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS memories (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                persona TEXT NOT NULL,
                kind TEXT NOT NULL,
                content TEXT NOT NULL,
                metadata TEXT,
                embedding TEXT,
                created_at TEXT NOT NULL,
                source_thread TEXT,
                source_kind TEXT NOT NULL DEFAULT 'manual',
                confidence REAL NOT NULL DEFAULT 0.6,
                use_count INTEGER NOT NULL DEFAULT 0,
                last_used_at TEXT,
                status TEXT NOT NULL DEFAULT 'active'
            );
            CREATE TABLE IF NOT EXISTS checkpoints (
                thread_id TEXT NOT NULL,
                persona TEXT NOT NULL,
                state_json TEXT NOT NULL,
                updated_at TEXT NOT NULL,
                PRIMARY KEY (thread_id, persona)
            );
            CREATE TABLE IF NOT EXISTS kv_store (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL,
                updated_at TEXT NOT NULL
            );
            CREATE TABLE IF NOT EXISTS task_plans (
                thread_id TEXT NOT NULL,
                persona TEXT NOT NULL,
                plan_json TEXT NOT NULL,
                updated_at TEXT NOT NULL,
                PRIMARY KEY (thread_id, persona)
            );
            CREATE TABLE IF NOT EXISTS session_context (
                thread_id TEXT NOT NULL,
                persona TEXT NOT NULL,
                state_json TEXT NOT NULL,
                updated_at TEXT NOT NULL,
                PRIMARY KEY (thread_id, persona)
            );
            CREATE TABLE IF NOT EXISTS sessions (
                id TEXT NOT NULL,
                persona TEXT NOT NULL,
                title TEXT NOT NULL,
                preview TEXT NOT NULL DEFAULT '',
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL,
                archived INTEGER NOT NULL DEFAULT 0,
                PRIMARY KEY (id, persona)
            );
            CREATE TABLE IF NOT EXISTS runs (
                id TEXT PRIMARY KEY,
                thread_id TEXT NOT NULL,
                persona TEXT NOT NULL,
                status TEXT NOT NULL,
                model TEXT NOT NULL,
                started_at TEXT NOT NULL,
                finished_at TEXT,
                record_json TEXT NOT NULL
            );
            """)

        // 旧库没有 thread_id:补列以便按会话清理聊天记录
        let columns = try queryLocked("PRAGMA table_info(chat_records)")
        if !columns.contains(where: { textValue($0["name"] ?? "") == "thread_id" }) {
            try execLocked("ALTER TABLE chat_records ADD COLUMN thread_id TEXT")
        }

        // 旧库补齐会话归档字段
        let sessionColumns = try queryLocked("PRAGMA table_info(sessions)")
        if !sessionColumns.contains(where: { textValue($0["name"] ?? "") == "archived" }) {
            try execLocked("ALTER TABLE sessions ADD COLUMN archived INTEGER NOT NULL DEFAULT 0")
        }

        // 旧库补齐记忆溯源字段
        let memoryColumns = try queryLocked("PRAGMA table_info(memories)")
        let memoryNames = Set(memoryColumns.map { textValue($0["name"] ?? "") })
        let additions: [(String, String)] = [
            ("source_thread", "TEXT"),
            ("source_kind", "TEXT NOT NULL DEFAULT 'manual'"),
            ("confidence", "REAL NOT NULL DEFAULT 0.6"),
            ("use_count", "INTEGER NOT NULL DEFAULT 0"),
            ("last_used_at", "TEXT"),
            ("status", "TEXT NOT NULL DEFAULT 'active'"),
        ]
        for (name, definition) in additions where !memoryNames.contains(name) {
            try execLocked("ALTER TABLE memories ADD COLUMN \(name) \(definition)")
        }
        try migrateMemoryFTSLocked()
        try archiveExpiredPendingMemoriesLocked()
    }

    /// 未复核的自动捕获记忆超过 30 天未处理则归档(不删除,可恢复),避免收件箱无限增长。
    private func archiveExpiredPendingMemoriesLocked(olderThanDays: Int = 30) throws {
        let cutoff = ISO8601DateFormatter().string(
            from: Date().addingTimeInterval(-Double(max(1, olderThanDays)) * 86_400)
        )
        _ = try executeLocked(
            "UPDATE memories SET status = 'archived' WHERE status = 'pending' AND source_kind = 'auto' AND created_at < ?",
            [.text(cutoff)]
        )
    }

    /// FTS5 trigram 索引与触发器;旧库启动时回填。失败时检索回退字符向量。
    private func migrateMemoryFTSLocked() throws {
        try execLocked("""
        CREATE VIRTUAL TABLE IF NOT EXISTS memories_fts USING fts5(content, tokenize='trigram');
        CREATE TRIGGER IF NOT EXISTS memories_fts_ai AFTER INSERT ON memories BEGIN
            INSERT INTO memories_fts(rowid, content) VALUES (new.id, new.content);
        END;
        CREATE TRIGGER IF NOT EXISTS memories_fts_ad AFTER DELETE ON memories BEGIN
            DELETE FROM memories_fts WHERE rowid = old.id;
        END;
        CREATE TRIGGER IF NOT EXISTS memories_fts_au AFTER UPDATE OF content ON memories BEGIN
            DELETE FROM memories_fts WHERE rowid = old.id;
            INSERT INTO memories_fts(rowid, content) VALUES (new.id, new.content);
        END;
        """)
        _ = try executeLocked(
            "INSERT INTO memories_fts(rowid, content) SELECT id, content FROM memories WHERE id NOT IN (SELECT rowid FROM memories_fts)",
            []
        )
    }

    // MARK: - 底层执行

    private func now() -> String {
        ISO8601DateFormatter().string(from: Date())
    }

    private func lastErrorMessage() -> String {
        db.map { String(cString: sqlite3_errmsg($0)) } ?? "unknown"
    }

    private func execLocked(_ sql: String) throws {
        var errorMessage: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(db, sql, nil, nil, &errorMessage)
        guard rc == SQLITE_OK else {
            let message = errorMessage.map { String(cString: $0) } ?? lastErrorMessage()
            sqlite3_free(errorMessage)
            throw StorageError.sqlite(message)
        }
    }

    private func bind(_ statement: OpaquePointer, _ values: [SQLiteValue]) throws {
        for (i, value) in values.enumerated() {
            let index = Int32(i + 1)
            switch value {
            case .integer(let n): sqlite3_bind_int64(statement, index, n)
            case .real(let d): sqlite3_bind_double(statement, index, d)
            case .text(let s):
                sqlite3_bind_text(statement, index, s, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            case .null: sqlite3_bind_null(statement, index)
            }
        }
    }

    private func step(_ statement: OpaquePointer) throws -> Bool {
        let rc = sqlite3_step(statement)
        switch rc {
        case SQLITE_ROW: return true
        case SQLITE_DONE: return false
        default: throw StorageError.sqlite(lastErrorMessage())
        }
    }

    /// 执行查询,返回列名 -> 值(Int64/Double/String)
    private func queryLocked(_ sql: String, _ values: [SQLiteValue] = []) throws -> [[String: Any]] {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw StorageError.sqlite(lastErrorMessage())
        }
        defer { sqlite3_finalize(statement) }
        try bind(statement, values)

        var rows: [[String: Any]] = []
        while try step(statement) {
            var row: [String: Any] = [:]
            let count = sqlite3_column_count(statement)
            for i in 0..<count {
                let name = String(cString: sqlite3_column_name(statement, i))
                switch sqlite3_column_type(statement, i) {
                case SQLITE_INTEGER:
                    row[name] = sqlite3_column_int64(statement, i)
                case SQLITE_FLOAT:
                    row[name] = sqlite3_column_double(statement, i)
                case SQLITE_TEXT:
                    row[name] = String(cString: sqlite3_column_text(statement, i))
                default:
                    row[name] = NSNull()
                }
            }
            rows.append(row)
        }
        return rows
    }

    private func executeLocked(_ sql: String, _ values: [SQLiteValue] = []) throws -> Int64 {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, let statement else {
            throw StorageError.sqlite(lastErrorMessage())
        }
        defer { sqlite3_finalize(statement) }
        try bind(statement, values)
        _ = try step(statement)
        return sqlite3_last_insert_rowid(db)
    }

    private func intValue(_ value: Any) -> Int64 {
        (value as? Int64) ?? 0
    }

    private func textValue(_ value: Any) -> String {
        (value as? String) ?? ""
    }

    // MARK: - 聊天记录

    public func addChatRecord(
        persona: String,
        role: String,
        content: String,
        threadID: String? = nil
    ) throws -> Int64 {
        lock.lock()
        defer { lock.unlock() }
        return try executeLocked(
            "INSERT INTO chat_records(persona, role, content, created_at, thread_id) VALUES (?, ?, ?, ?, ?)",
            [.text(persona), .text(role), .text(content), .text(now()), .text(threadID ?? "")]
        )
    }

    public func listChatRecords(limit: Int = 200, offset: Int = 0) throws -> [ChatRecord] {
        lock.lock()
        defer { lock.unlock() }
        let rows = try queryLocked(
            "SELECT id, persona, role, content, created_at FROM chat_records ORDER BY id DESC LIMIT ? OFFSET ?",
            [.integer(Int64(limit)), .integer(Int64(offset))]
        )
        return rows.map { row in
            ChatRecord(
                id: intValue(row["id"] ?? 0),
                persona: textValue(row["persona"] ?? ""),
                role: textValue(row["role"] ?? ""),
                content: textValue(row["content"] ?? ""),
                createdAt: textValue(row["created_at"] ?? "")
            )
        }
    }

    /// 按会话读取聊天记录(用于会话删除校验/记录页)。
    public func listChatRecords(
        threadID: String,
        persona: String? = nil,
        limit: Int = 200
    ) throws -> [ChatRecord] {
        lock.lock()
        defer { lock.unlock() }
        var sql = "SELECT id, persona, role, content, created_at FROM chat_records WHERE thread_id = ?"
        var values: [SQLiteValue] = [.text(threadID)]
        if let persona {
            sql += " AND persona = ?"
            values.append(.text(persona))
        }
        sql += " ORDER BY id DESC LIMIT ?"
        values.append(.integer(Int64(limit)))
        let rows = try queryLocked(sql, values)
        return rows.map { row in
            ChatRecord(
                id: intValue(row["id"] ?? 0),
                persona: textValue(row["persona"] ?? ""),
                role: textValue(row["role"] ?? ""),
                content: textValue(row["content"] ?? ""),
                createdAt: textValue(row["created_at"] ?? "")
            )
        }
    }

    @discardableResult
    public func deleteChatRecord(id: Int64) throws -> Bool {
        lock.lock()
        defer { lock.unlock() }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "DELETE FROM chat_records WHERE id = ?", -1, &statement, nil) == SQLITE_OK,
              let statement
        else {
            throw StorageError.sqlite(lastErrorMessage())
        }
        defer { sqlite3_finalize(statement) }
        try bind(statement, [.integer(id)])
        _ = try step(statement)
        return sqlite3_changes(db) > 0
    }

    public func clearChatRecords() throws {
        lock.lock()
        defer { lock.unlock() }
        try execLocked("DELETE FROM chat_records")
    }

    public func deleteFirstN(_ n: Int) throws -> Int {
        let records = try listChatRecords(limit: n, offset: 0)
        var deleted = 0
        for record in records where try deleteChatRecord(id: record.id) {
            deleted += 1
        }
        return deleted
    }

    // MARK: - 记忆

    /// 规范化记忆正文用于去重(大小写/空白折叠)。
    static func normalizeMemory(_ text: String) -> String {
        text.lowercased()
            .split(whereSeparator: { $0.isWhitespace || $0.isNewline })
            .joined(separator: " ")
    }

    /// 写入记忆。自动捕获传 status=.pending,进入复核收件箱;active 才参与检索。
    /// 同 persona/kind 的规范化正文去重:重复写入返回已有 id;手动 active 可提升 pending。
    public func addMemory(
        persona: String,
        content: String,
        kind: String = "long_term",
        metadata: [String: AnyCodable]? = nil,
        sourceThread: String? = nil,
        sourceKind: String = "manual",
        confidence: Double = 0.6,
        status: MemoryStatus = .active,
        createdAt: Date? = nil
    ) throws -> Int64 {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return 0 }
        let normalized = Self.normalizeMemory(trimmed)
        let embedding = TextEmbedding.hashVector(trimmed)
        let embeddingJSON = try encodeJSON(embedding)
        let metadataJSON = try encodeJSON(metadata ?? [:])
        let createdTimestamp = createdAt.map { ISO8601DateFormatter().string(from: $0) } ?? now()
        lock.lock()
        defer { lock.unlock() }
        let existing = try queryLocked(
            "SELECT id, content, status, confidence FROM memories WHERE persona = ? AND kind = ? AND status IN ('active','pending')",
            [.text(persona), .text(kind)]
        )
        for row in existing where Self.normalizeMemory(textValue(row["content"] ?? "")) == normalized {
            let existingID = intValue(row["id"] ?? 0)
            if status == .active, textValue(row["status"] ?? "") == MemoryStatus.pending.rawValue {
                _ = try executeLocked(
                    "UPDATE memories SET status = 'active', confidence = MAX(confidence, ?), source_thread = CASE WHEN source_thread IS NULL OR source_thread = '' THEN ? ELSE source_thread END WHERE id = ?",
                    [.real(confidence), .text(sourceThread ?? ""), .integer(existingID)]
                )
            }
            return existingID
        }
        return try executeLocked(
            """
            INSERT INTO memories(
                persona, kind, content, metadata, embedding, created_at,
                source_thread, source_kind, confidence, use_count, last_used_at, status
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, 0, NULL, ?)
            """,
            [
                .text(persona),
                .text(kind),
                .text(trimmed),
                .text(metadataJSON),
                .text(embeddingJSON),
                .text(createdTimestamp),
                .text(sourceThread ?? ""),
                .text(sourceKind),
                .real(confidence),
                .text(status.rawValue),
            ]
        )
    }

    public func listMemories(
        persona: String? = nil,
        kind: String? = nil,
        status: MemoryStatus? = nil,
        limit: Int = 50
    ) throws -> [MemoryItem] {
        lock.lock()
        defer { lock.unlock() }
        var sql = "SELECT id, persona, kind, content, metadata, created_at, source_thread, source_kind, confidence, use_count, last_used_at, status FROM memories"
        var values: [SQLiteValue] = []
        var conditions: [String] = []
        if let persona {
            conditions.append("persona = ?")
            values.append(.text(persona))
        }
        if let kind {
            conditions.append("kind = ?")
            values.append(.text(kind))
        }
        if let status {
            conditions.append("status = ?")
            values.append(.text(status.rawValue))
        }
        if !conditions.isEmpty {
            sql += " WHERE " + conditions.joined(separator: " AND ")
        }
        sql += " ORDER BY id DESC LIMIT ?"
        values.append(.integer(Int64(limit)))

        let rows = try queryLocked(sql, values)
        return rows.map { row in
            MemoryItem(
                id: intValue(row["id"] ?? 0),
                persona: textValue(row["persona"] ?? ""),
                kind: textValue(row["kind"] ?? ""),
                content: textValue(row["content"] ?? ""),
                metadata: decodeJSONDict(textValue(row["metadata"] ?? "{}")),
                createdAt: textValue(row["created_at"] ?? ""),
                sourceThread: textValue(row["source_thread"] ?? "").isEmpty ? nil : textValue(row["source_thread"] ?? ""),
                sourceKind: textValue(row["source_kind"] ?? "manual"),
                confidence: (row["confidence"] as? Double) ?? 0.6,
                useCount: Int(intValue(row["use_count"] ?? 0)),
                lastUsedAt: textValue(row["last_used_at"] ?? "").isEmpty ? nil : textValue(row["last_used_at"] ?? ""),
                status: MemoryStatus(rawValue: textValue(row["status"] ?? "active")) ?? .active
            )
        }
    }

    /// 复核收件箱:采纳(pending→active,提高置信度)或忽略(删除)。
    @discardableResult
    public func approveMemory(id: Int64, minimumConfidence: Double = 0.65) throws -> Bool {
        lock.lock()
        defer { lock.unlock() }
        _ = try executeLocked(
            "UPDATE memories SET status = 'active', confidence = MAX(confidence, ?) WHERE id = ?",
            [.real(minimumConfidence), .integer(id)]
        )
        return sqlite3_changes(db) > 0
    }

    @discardableResult
    public func setMemoryStatus(id: Int64, status: MemoryStatus) throws -> Bool {
        lock.lock()
        defer { lock.unlock() }
        _ = try executeLocked(
            "UPDATE memories SET status = ? WHERE id = ?",
            [.text(status.rawValue), .integer(id)]
        )
        return sqlite3_changes(db) > 0
    }

    /// 更新记忆正文与置信度;正文变化时重算嵌入。
    @discardableResult
    public func updateMemory(id: Int64, content: String, confidence: Double) throws -> Bool {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let embeddingJSON = try encodeJSON(TextEmbedding.hashVector(trimmed))
        let clamped = min(1, max(0, confidence))
        lock.lock()
        defer { lock.unlock() }
        _ = try executeLocked(
            "UPDATE memories SET content = ?, embedding = ?, confidence = ? WHERE id = ?",
            [.text(trimmed), .text(embeddingJSON), .real(clamped), .integer(id)]
        )
        return sqlite3_changes(db) > 0
    }

    /// 删除单条记忆(记忆管理页用)
    @discardableResult
    public func deleteMemory(id: Int64) throws -> Bool {
        lock.lock()
        defer { lock.unlock() }
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, "DELETE FROM memories WHERE id = ?", -1, &statement, nil) == SQLITE_OK,
              let statement
        else {
            throw StorageError.sqlite(lastErrorMessage())
        }
        defer { sqlite3_finalize(statement) }
        try bind(statement, [.integer(id)])
        _ = try step(statement)
        return sqlite3_changes(db) > 0
    }

    /// 混合检索:FTS5 trigram 词法命中 + 字符向量余弦 + 置信度微加权。
    /// 只读取 active;pending/已忽略不参与。FTS 不可用或短查询时自动回退向量。
    public func searchMemories(query: String, persona: String? = nil, topK: Int = 5, offset: Int = 0) throws -> [MemoryItem] {
        let trimmedQuery = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let queryVector = TextEmbedding.hashVector(trimmedQuery)
        lock.lock()
        defer { lock.unlock() }
        var ftsIDs = Set<Int64>()
        if trimmedQuery.count >= 3 {
            let phrase = "\"" + trimmedQuery.replacingOccurrences(of: "\"", with: "\"\"") + "\""
            if let ftsRows = try? queryLocked(
                "SELECT rowid FROM memories_fts WHERE memories_fts MATCH ?",
                [.text(phrase)]
            ) {
                ftsIDs = Set(ftsRows.map { intValue($0["rowid"] ?? 0) })
            }
        }
        var sql = "SELECT id, persona, kind, content, metadata, embedding, created_at, source_thread, source_kind, confidence, use_count, last_used_at, status FROM memories WHERE status = 'active'"
        var values: [SQLiteValue] = []
        if let persona {
            sql += " AND persona = ?"
            values.append(.text(persona))
        }
        let rows = try queryLocked(sql, values)
        let scored = rows.compactMap { row -> MemoryItem? in
            let content = textValue(row["content"] ?? "")
            let id = intValue(row["id"] ?? 0)
            let lexicalMatch = ftsIDs.contains(id)
            // 共享字符过滤:无 FTS 命中且无任何重叠字符视为不相关。
            guard lexicalMatch || TextEmbedding.hasSharedCharacters(trimmedQuery, content) else { return nil }
            let raw = textValue(row["embedding"] ?? "")
            let stored = decodeJSONArray(raw) ?? []
            let cosine = stored.isEmpty ? 0 : TextEmbedding.cosine(queryVector, stored)
            let confidence = (row["confidence"] as? Double) ?? 0.6
            let created = textValue(row["created_at"] ?? "")
            let lastUsed = textValue(row["last_used_at"] ?? "")
            let useCount = Int(intValue(row["use_count"] ?? 0))
            // 词法命中 + 置信度 + 时间衰减(30 天半衰期)+ 使用次数微加权;分数用于排序,不代表概率。
            let recency = Self.recencyWeight(createdAt: created, lastUsedAt: lastUsed.isEmpty ? nil : lastUsed)
            let usageBoost = min(0.08, log1p(Double(useCount)) * 0.03)
            let score = cosine + (lexicalMatch ? 0.35 : 0) + max(0, confidence - 0.5) * 0.1 + recency * 0.12 + usageBoost
            return MemoryItem(
                id: intValue(row["id"] ?? 0),
                persona: textValue(row["persona"] ?? ""),
                kind: textValue(row["kind"] ?? ""),
                content: textValue(row["content"] ?? ""),
                metadata: decodeJSONDict(textValue(row["metadata"] ?? "{}")),
                score: score,
                createdAt: textValue(row["created_at"] ?? ""),
                sourceThread: textValue(row["source_thread"] ?? "").isEmpty ? nil : textValue(row["source_thread"] ?? ""),
                sourceKind: textValue(row["source_kind"] ?? "manual"),
                confidence: confidence,
                useCount: Int(intValue(row["use_count"] ?? 0)),
                lastUsedAt: textValue(row["last_used_at"] ?? "").isEmpty ? nil : textValue(row["last_used_at"] ?? ""),
                status: MemoryStatus(rawValue: textValue(row["status"] ?? "active")) ?? .active
            )
        }
        let sorted = scored.sorted { ($0.score ?? 0) > ($1.score ?? 0) }
        let result = Array(sorted.dropFirst(max(0, offset)).prefix(max(0, topK)))
        let timestamp = now()
        for item in result {
            _ = try? executeLocked(
                "UPDATE memories SET use_count = use_count + 1, last_used_at = ? WHERE id = ?",
                [.text(timestamp), .integer(item.id)]
            )
        }
        return result
    }

    /// 记忆新鲜度:最近使用优先,否则按创建时间;30 天半衰期。
    static func recencyWeight(createdAt: String, lastUsedAt: String?) -> Double {
        let formatter = ISO8601DateFormatter()
        guard let date = formatter.date(from: lastUsedAt ?? createdAt) else { return 0.5 }
        let ageDays = max(0, Date().timeIntervalSince(date) / 86_400)
        return pow(0.5, ageDays / 30.0)
    }

    /// 归档记忆(不删除,不参与检索);恢复时回到 active。
    @discardableResult
    public func archiveMemory(id: Int64) throws -> Bool {
        try setMemoryStatus(id: id, status: .archived)
    }

    @discardableResult
    public func restoreMemory(id: Int64) throws -> Bool {
        try setMemoryStatus(id: id, status: .active)
    }

    // MARK: - 检查点

    public func saveCheckpoint(threadID: String, persona: String, state: [String: AnyCodable]) throws {
        let json = try encodeJSON(state)
        lock.lock()
        defer { lock.unlock() }
        _ = try executeLocked(
            """
            INSERT INTO checkpoints(thread_id, persona, state_json, updated_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(thread_id, persona) DO UPDATE SET
                state_json=excluded.state_json,
                updated_at=excluded.updated_at
            """,
            [.text(threadID), .text(persona), .text(json), .text(now())]
        )
    }

    public func loadCheckpoint(threadID: String, persona: String) throws -> [String: AnyCodable]? {
        lock.lock()
        defer { lock.unlock() }
        let rows = try queryLocked(
            "SELECT state_json FROM checkpoints WHERE thread_id = ? AND persona = ?",
            [.text(threadID), .text(persona)]
        )
        guard let row = rows.first else { return nil }
        return decodeJSONDict(textValue(row["state_json"] ?? "{}"))
    }

    /// 保存会话消息历史(对话检查点,对齐原版 checkpoint 最近 40 条)
    public func saveMessages(threadID: String, persona: String, messages: [ChatMessage]) throws {
        let data = try JSONEncoder().encode(messages)
        guard let json = String(data: data, encoding: .utf8) else {
            throw StorageError.encode("消息编码失败")
        }
        lock.lock()
        defer { lock.unlock() }
        _ = try executeLocked(
            """
            INSERT INTO checkpoints(thread_id, persona, state_json, updated_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(thread_id, persona) DO UPDATE SET
                state_json=excluded.state_json,
                updated_at=excluded.updated_at
            """,
            [.text(threadID), .text(persona), .text(json), .text(now())]
        )
    }

    public func loadMessages(threadID: String, persona: String) throws -> [ChatMessage]? {
        lock.lock()
        defer { lock.unlock() }
        let rows = try queryLocked(
            "SELECT state_json FROM checkpoints WHERE thread_id = ? AND persona = ?",
            [.text(threadID), .text(persona)]
        )
        guard let row = rows.first,
              let data = textValue(row["state_json"] ?? "").data(using: .utf8)
        else { return nil }
        return try? JSONDecoder().decode([ChatMessage].self, from: data)
    }

    // MARK: - KV

    public func setKV(key: String, value: AnyCodable) throws {
        let json = try encodeJSON(value)
        lock.lock()
        defer { lock.unlock() }
        _ = try executeLocked(
            """
            INSERT INTO kv_store(key, value, updated_at)
            VALUES (?, ?, ?)
            ON CONFLICT(key) DO UPDATE SET value=excluded.value, updated_at=excluded.updated_at
            """,
            [.text(key), .text(json), .text(now())]
        )
    }

    public func getKV(key: String) throws -> AnyCodable? {
        lock.lock()
        defer { lock.unlock() }
        let rows = try queryLocked("SELECT value FROM kv_store WHERE key = ?", [.text(key)])
        guard let row = rows.first else { return nil }
        let raw = textValue(row["value"] ?? "")
        guard let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(AnyCodable.self, from: data)
    }

    // MARK: - 持久后台任务

    private static let backgroundTasksKey = "background_tasks.v1"

    /// 保存后台任务台账。任务量很小，使用 KV 中的 JSON 数组，避免额外的数据库迁移。
    public func saveBackgroundTasks(_ tasks: [AgentBackgroundTask]) throws {
        let data = try JSONEncoder().encode(tasks)
        guard let json = String(data: data, encoding: .utf8) else {
            throw StorageError.encode("background_tasks")
        }
        try setKV(key: Self.backgroundTasksKey, value: AnyCodable(json))
    }

    /// 读取后台任务台账；不存在时返回空数组。
    public func loadBackgroundTasks() throws -> [AgentBackgroundTask] {
        guard let raw = try getKV(key: Self.backgroundTasksKey)?.value as? String,
              let data = raw.data(using: .utf8)
        else { return [] }
        return try JSONDecoder().decode([AgentBackgroundTask].self, from: data)
    }

    // MARK: - 任务计划

    public func saveTaskPlan(_ plan: TaskPlan, threadID: String, persona: String) throws {
        let json = try encodeJSON(plan)
        lock.lock()
        defer { lock.unlock() }
        _ = try executeLocked(
            """
            INSERT INTO task_plans(thread_id, persona, plan_json, updated_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(thread_id, persona) DO UPDATE SET
                plan_json=excluded.plan_json,
                updated_at=excluded.updated_at
            """,
            [.text(threadID), .text(persona), .text(json), .text(now())]
        )
    }

    /// 在单个数据库锁内读取 → 校验 revision → 修改 → 校验计划 → 写回。
    /// 用户与 agent 都通过这里写计划,避免 load/save 之间的丢更新。
    @discardableResult
    public func updateTaskPlan(
        threadID: String,
        persona: String,
        expectedRevision: Int? = nil,
        transform: (inout TaskPlan) throws -> Void
    ) throws -> TaskPlan {
        lock.lock()
        defer { lock.unlock() }
        let rows = try queryLocked(
            "SELECT plan_json FROM task_plans WHERE thread_id = ? AND persona = ?",
            [.text(threadID), .text(persona)]
        )
        var plan: TaskPlan
        if let row = rows.first,
           let data = textValue(row["plan_json"] ?? "").data(using: .utf8),
           let decoded = try? JSONDecoder().decode(TaskPlan.self, from: data) {
            plan = decoded
        } else {
            plan = .empty
        }
        if let expected = expectedRevision, expected != plan.revision {
            throw TaskPlanError.revisionConflict(plan.revision)
        }
        try transform(&plan)
        try plan.validated()
        plan.revision += 1
        let json = try encodeJSON(plan)
        _ = try executeLocked(
            """
            INSERT INTO task_plans(thread_id, persona, plan_json, updated_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(thread_id, persona) DO UPDATE SET
                plan_json=excluded.plan_json,
                updated_at=excluded.updated_at
            """,
            [.text(threadID), .text(persona), .text(json), .text(now())]
        )
        return plan
    }

    /// 读取任务计划;不存在时返回空计划(不创建行)。
    public func loadTaskPlan(threadID: String, persona: String) throws -> TaskPlan {
        lock.lock()
        defer { lock.unlock() }
        let rows = try queryLocked(
            "SELECT plan_json FROM task_plans WHERE thread_id = ? AND persona = ?",
            [.text(threadID), .text(persona)]
        )
        guard let row = rows.first,
              let data = textValue(row["plan_json"] ?? "").data(using: .utf8),
              let plan = try? JSONDecoder().decode(TaskPlan.self, from: data)
        else { return .empty }
        return plan
    }

    public func deleteTaskPlan(threadID: String, persona: String) throws {
        lock.lock()
        defer { lock.unlock() }
        _ = try executeLocked(
            "DELETE FROM task_plans WHERE thread_id = ? AND persona = ?",
            [.text(threadID), .text(persona)]
        )
    }

    // MARK: - 上下文状态

    public func saveContextState(
        _ state: SessionContextState,
        threadID: String,
        persona: String
    ) throws {
        let json = try encodeJSON(state)
        lock.lock()
        defer { lock.unlock() }
        _ = try executeLocked(
            """
            INSERT INTO session_context(thread_id, persona, state_json, updated_at)
            VALUES (?, ?, ?, ?)
            ON CONFLICT(thread_id, persona) DO UPDATE SET
                state_json=excluded.state_json,
                updated_at=excluded.updated_at
            """,
            [.text(threadID), .text(persona), .text(json), .text(now())]
        )
    }

    public func loadContextState(threadID: String, persona: String) throws -> SessionContextState {
        lock.lock()
        defer { lock.unlock() }
        let rows = try queryLocked(
            "SELECT state_json FROM session_context WHERE thread_id = ? AND persona = ?",
            [.text(threadID), .text(persona)]
        )
        guard let row = rows.first,
              let data = textValue(row["state_json"] ?? "").data(using: .utf8),
              let state = try? JSONDecoder().decode(SessionContextState.self, from: data)
        else { return .empty }
        return state
    }

    public func deleteContextState(threadID: String, persona: String) throws {
        lock.lock()
        defer { lock.unlock() }
        _ = try executeLocked(
            "DELETE FROM session_context WHERE thread_id = ? AND persona = ?",
            [.text(threadID), .text(persona)]
        )
    }

    // MARK: - 会话索引

    public func upsertSession(_ session: SessionRecord) throws {
        let created = ISO8601DateFormatter().string(from: session.createdAt)
        let updated = ISO8601DateFormatter().string(from: session.updatedAt)
        lock.lock()
        defer { lock.unlock() }
        _ = try executeLocked(
            """
            INSERT INTO sessions(id, persona, title, preview, created_at, updated_at, archived)
            VALUES (?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id, persona) DO UPDATE SET
                title=excluded.title,
                preview=excluded.preview,
                updated_at=excluded.updated_at,
                archived=excluded.archived
            """,
            [
                .text(session.id),
                .text(session.persona),
                .text(session.title),
                .text(session.preview),
                .text(created),
                .text(updated),
                .integer(session.isArchived ? 1 : 0),
            ]
        )
    }

    public func listSessions(persona: String) throws -> [SessionRecord] {
        lock.lock()
        defer { lock.unlock() }
        let rows = try queryLocked(
            """
            SELECT id, persona, title, preview, created_at, updated_at, archived
            FROM sessions WHERE persona = ? AND archived = 0 ORDER BY updated_at DESC
            """,
            [.text(persona)]
        )
        let formatter = ISO8601DateFormatter()
        return rows.map { row in
            SessionRecord(
                id: textValue(row["id"] ?? ""),
                persona: textValue(row["persona"] ?? ""),
                title: textValue(row["title"] ?? ""),
                preview: textValue(row["preview"] ?? ""),
                createdAt: formatter.date(from: textValue(row["created_at"] ?? "")) ?? Date(),
                updatedAt: formatter.date(from: textValue(row["updated_at"] ?? "")) ?? Date(),
                isArchived: textValue(row["archived"] ?? "") == "1"
            )
        }
    }

    public func listArchivedSessions(persona: String) throws -> [SessionRecord] {
        lock.lock()
        defer { lock.unlock() }
        let rows = try queryLocked(
            """
            SELECT id, persona, title, preview, created_at, updated_at, archived
            FROM sessions WHERE persona = ? AND archived = 1 ORDER BY updated_at DESC
            """,
            [.text(persona)]
        )
        let formatter = ISO8601DateFormatter()
        return rows.map { row in
            SessionRecord(
                id: textValue(row["id"] ?? ""),
                persona: textValue(row["persona"] ?? ""),
                title: textValue(row["title"] ?? ""),
                preview: textValue(row["preview"] ?? ""),
                createdAt: formatter.date(from: textValue(row["created_at"] ?? "")) ?? Date(),
                updatedAt: formatter.date(from: textValue(row["updated_at"] ?? "")) ?? Date(),
                isArchived: true
            )
        }
    }

    public func setSessionArchived(
        threadID: String,
        persona: String,
        archived: Bool
    ) throws {
        lock.lock()
        defer { lock.unlock() }
        _ = try executeLocked(
            "UPDATE sessions SET archived = ?, updated_at = ? WHERE id = ? AND persona = ?",
            [.integer(archived ? 1 : 0), .text(now()), .text(threadID), .text(persona)]
        )
    }

    /// 删除会话及其 checkpoint、任务计划、上下文状态与聊天记录。
    public func deleteSession(threadID: String, persona: String) throws {
        lock.lock()
        defer { lock.unlock() }
        _ = try executeLocked(
            "DELETE FROM sessions WHERE id = ? AND persona = ?",
            [.text(threadID), .text(persona)]
        )
        _ = try executeLocked(
            "DELETE FROM checkpoints WHERE thread_id = ? AND persona = ?",
            [.text(threadID), .text(persona)]
        )
        _ = try executeLocked(
            "DELETE FROM task_plans WHERE thread_id = ? AND persona = ?",
            [.text(threadID), .text(persona)]
        )
        _ = try executeLocked(
            "DELETE FROM session_context WHERE thread_id = ? AND persona = ?",
            [.text(threadID), .text(persona)]
        )
        _ = try executeLocked(
            "DELETE FROM chat_records WHERE thread_id = ? AND persona = ?",
            [.text(threadID), .text(persona)]
        )
        _ = try executeLocked(
            "DELETE FROM runs WHERE thread_id = ? AND persona = ?",
            [.text(threadID), .text(persona)]
        )
        // 会话删除的记忆策略:未复核的自动捕获随会话清理;已启用/手动/归档记忆保留,
        // 但解除 source_thread,避免留下指向已删除会话的孤儿来源。
        _ = try executeLocked(
            "DELETE FROM memories WHERE persona = ? AND source_thread = ? AND source_kind = 'auto' AND status = 'pending'",
            [.text(persona), .text(threadID)]
        )
        _ = try executeLocked(
            "UPDATE memories SET source_thread = NULL WHERE persona = ? AND source_thread = ?",
            [.text(persona), .text(threadID)]
        )
    }

    // MARK: - 运行日志

    public func saveRun(_ run: RunRecord) throws {
        let json = try encodeJSON(run)
        let formatter = ISO8601DateFormatter()
        let started = formatter.string(from: run.startedAt)
        let finished = run.finishedAt.map { formatter.string(from: $0) }
        lock.lock()
        defer { lock.unlock() }
        _ = try executeLocked(
            """
            INSERT INTO runs(id, thread_id, persona, status, model, started_at, finished_at, record_json)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
                status=excluded.status,
                finished_at=excluded.finished_at,
                record_json=excluded.record_json
            """,
            [
                .text(run.id),
                .text(run.threadID),
                .text(run.persona),
                .text(run.status.rawValue),
                .text(run.model),
                .text(started),
                finished.map { SQLiteValue.text($0) } ?? .null,
                .text(json),
            ]
        )
    }

    public func listRuns(persona: String, limit: Int = 50) throws -> [RunRecord] {
        try listRuns(
            query: "SELECT record_json FROM runs WHERE persona = ? ORDER BY started_at DESC LIMIT ?",
            values: [.text(persona), .integer(Int64(limit))]
        )
    }

    public func listRuns(threadID: String, persona: String, limit: Int = 50) throws -> [RunRecord] {
        try listRuns(
            query: """
            SELECT record_json FROM runs
            WHERE thread_id = ? AND persona = ?
            ORDER BY started_at DESC LIMIT ?
            """,
            values: [.text(threadID), .text(persona), .integer(Int64(limit))]
        )
    }

    private func listRuns(query: String, values: [SQLiteValue]) throws -> [RunRecord] {
        lock.lock()
        defer { lock.unlock() }
        let rows = try queryLocked(query, values)
        let decoder = JSONDecoder()
        return rows.compactMap { row in
            guard let data = textValue(row["record_json"] ?? "").data(using: .utf8) else {
                return nil
            }
            return try? decoder.decode(RunRecord.self, from: data)
        }
    }

    public func loadRun(id: String) throws -> RunRecord? {
        lock.lock()
        defer { lock.unlock() }
        let rows = try queryLocked(
            "SELECT record_json FROM runs WHERE id = ?",
            [.text(id)]
        )
        guard let row = rows.first,
              let data = textValue(row["record_json"] ?? "").data(using: .utf8)
        else { return nil }
        return try? JSONDecoder().decode(RunRecord.self, from: data)
    }

    /// 上次进程遗留的 running 运行在启动时标记为 interrupted。
    /// 不删除任何事件;补充一条"运行中断"错误事件以便运行日志回看。
    @discardableResult
    public func recoverInterruptedRuns() throws -> [RunRecord] {
        lock.lock()
        defer { lock.unlock() }
        let rows = try queryLocked(
            "SELECT record_json FROM runs WHERE status = ?",
            [.text(RunStatus.running.rawValue)]
        )
        var recovered: [RunRecord] = []
        let formatter = ISO8601DateFormatter()
        let finished = Date()
        for row in rows {
            guard let data = textValue(row["record_json"] ?? "").data(using: .utf8),
                  var run = try? JSONDecoder().decode(RunRecord.self, from: data)
            else { continue }
            run.status = .interrupted
            run.finishedAt = finished
            let nextSeq = (run.events.map(\.seq).max() ?? 0) + 1
            run.events.append(RunEvent(
                seq: nextSeq,
                kind: .error,
                title: "运行中断",
                detail: "应用退出时运行尚未完成;已保留运行记录与可恢复的用户/部分输出。",
                ok: false
            ))
            let json = try encodeJSON(run)
            _ = try executeLocked(
                "UPDATE runs SET status = ?, finished_at = ?, record_json = ? WHERE id = ?",
                [
                    .text(run.status.rawValue),
                    .text(formatter.string(from: finished)),
                    .text(json),
                    .text(run.id),
                ]
            )
            recovered.append(run)
        }
        return recovered
    }

    public func deleteRun(id: String) throws {
        lock.lock()
        defer { lock.unlock() }
        _ = try executeLocked("DELETE FROM runs WHERE id = ?", [.text(id)])
    }

    // MARK: - 状态

    public func status() -> [String: String] {
        ["driver": "sqlite", "path": path]
    }

    // MARK: - JSON 辅助

    private func encodeJSON<T: Encodable>(_ value: T) throws -> String {
        let data = try JSONEncoder().encode(value)
        guard let string = String(data: data, encoding: .utf8) else {
            throw StorageError.encode("JSON 编码失败")
        }
        return string
    }

    private func decodeJSONArray(_ raw: String) -> [Double]? {
        guard let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode([Double].self, from: data)
    }

    private func decodeJSONDict(_ raw: String) -> [String: AnyCodable]? {
        guard let data = raw.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode([String: AnyCodable].self, from: data)
    }
}
