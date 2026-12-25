import Foundation
@testable import HiveHarnessCore
import Testing

private func makeMemoryV2Store() throws -> SQLiteStore {
    let dir = FileManager.default.temporaryDirectory
        .appendingPathComponent("hive-memory-v2-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return try SQLiteStore(path: dir.appendingPathComponent("agent.db").path)
}

@Suite("记忆 v2 复核与去重")
struct MemoryV2Tests {
    @Test("自动记忆待复核且不参与检索;采纳后才生效")
    func pendingReviewFlow() throws {
        let store = try makeMemoryV2Store()
        let id = try store.addMemory(
            persona: "p",
            content: "用户喜欢冰美式咖啡每天一杯",
            sourceThread: "thread-1",
            sourceKind: "auto",
            confidence: 0.5,
            status: .pending
        )
        let pending = try store.listMemories(persona: "p", status: .pending)
        #expect(pending.count == 1)
        #expect(pending.first?.status == .pending)
        #expect(try store.searchMemories(query: "冰美式", persona: "p").isEmpty)

        #expect(try store.approveMemory(id: id))
        let active = try store.listMemories(persona: "p", status: .active)
        #expect(active.count == 1)
        #expect(active.first?.status == .active)
        #expect((active.first?.confidence ?? 0) >= 0.65)
        #expect(try store.searchMemories(query: "冰美式", persona: "p").contains { $0.id == id })
        #expect(try store.listMemories(persona: "p", status: .pending).isEmpty)
    }

    @Test("同内容自动记忆去重; 手动 active 提升 pending")
    func dedupeAndPromote() throws {
        let store = try makeMemoryV2Store()
        let first = try store.addMemory(
            persona: "p",
            content: "用户喜欢冰美式咖啡",
            sourceKind: "auto",
            confidence: 0.5,
            status: .pending
        )
        let second = try store.addMemory(
            persona: "p",
            content: "用户喜欢冰美式咖啡",
            sourceKind: "auto",
            confidence: 0.5,
            status: .pending
        )
        #expect(first == second)
        #expect(try store.listMemories(persona: "p", kind: "long_term").count == 1)

        // 手动添加同一事实:提升为 active,不产生第二条。
        let promoted = try store.addMemory(
            persona: "p",
            content: "用户喜欢冰美式咖啡",
            sourceKind: "manual",
            confidence: 0.9,
            status: .active
        )
        #expect(promoted == first)
        let all = try store.listMemories(persona: "p", kind: "long_term")
        #expect(all.count == 1)
        #expect(all.first?.status == .active)
        #expect((all.first?.confidence ?? 0) >= 0.65)
        #expect(try store.listMemories(persona: "p", status: .pending).isEmpty)
    }

    @Test("FTS 索引随写入/更新/删除同步, active-only 混合检索")
    func ftsLifecycle() throws {
        let store = try makeMemoryV2Store()
        let id = try store.addMemory(
            persona: "p",
            content: "用户喜欢冰美式咖啡每天一杯",
            sourceKind: "manual",
            confidence: 1.0
        )
        _ = try store.addMemory(
            persona: "p",
            content: "待复核的冰美式口味记录",
            sourceKind: "auto",
            confidence: 0.5,
            status: .pending
        )
        let first = try store.searchMemories(query: "冰美式", persona: "p", topK: 5)
        #expect(first.contains { $0.id == id })
        #expect(!first.contains { $0.content.contains("待复核") })

        // 更新正文后旧词不再命中,新词命中(FTS 触发器同步)。
        #expect(try store.updateMemory(id: id, content: "用户喜欢热拿铁每天一杯", confidence: 1.0))
        #expect(!(try store.searchMemories(query: "冰美式", persona: "p", topK: 5)).contains { $0.id == id })
        #expect(try store.searchMemories(query: "热拿铁", persona: "p", topK: 5).contains { $0.id == id })

        // 删除后索引清理。
        #expect(try store.deleteMemory(id: id))
        #expect(!(try store.searchMemories(query: "热拿铁", persona: "p", topK: 5)).contains { $0.id == id })
    }

    @Test("归档后不参与检索/上下文,恢复后重新生效")
    func archiveAndRestore() throws {
        let store = try makeMemoryV2Store()
        let id = try store.addMemory(
            persona: "p",
            content: "用户喜欢冰美式咖啡每天一杯",
            sourceKind: "manual",
            confidence: 1.0
        )
        #expect(try store.archiveMemory(id: id))
        #expect(try store.listMemories(persona: "p", status: .active).isEmpty)
        #expect(try store.listMemories(persona: "p", status: .archived).count == 1)
        #expect(try store.searchMemories(query: "冰美式", persona: "p").isEmpty)

        #expect(try store.restoreMemory(id: id))
        #expect(try store.listMemories(persona: "p", status: .archived).isEmpty)
        #expect(try store.listMemories(persona: "p", status: .active).count == 1)
        #expect(try store.searchMemories(query: "冰美式", persona: "p").contains { $0.id == id })
    }

    @Test("时间衰减让新记忆优先于同等相关性的旧记忆")
    func timeDecayPrefersRecent() throws {
        let store = try makeMemoryV2Store()
        let oldID = try store.addMemory(
            persona: "p",
            content: "用户喜欢冰美式咖啡。",
            sourceKind: "manual",
            confidence: 1.0,
            createdAt: Date().addingTimeInterval(-90 * 86_400)
        )
        let newID = try store.addMemory(
            persona: "p",
            content: "用户喜欢冰美式咖啡",
            sourceKind: "manual",
            confidence: 1.0,
            createdAt: Date()
        )
        let results = try store.searchMemories(query: "冰美式", persona: "p", topK: 5)
        let old = try #require(results.first { $0.id == oldID })
        let new = try #require(results.first { $0.id == newID })
        #expect(new.score! > old.score!)
        #expect(results.first?.id == newID)
    }

    @Test("搜索支持 offset 分页")
    func searchPaging() throws {
        let store = try makeMemoryV2Store()
        _ = try store.addMemory(persona: "p", content: "用户喜欢冰美式咖啡 一号", sourceKind: "manual", confidence: 1.0)
        _ = try store.addMemory(persona: "p", content: "用户喜欢冰美式咖啡 二号", sourceKind: "manual", confidence: 1.0)
        _ = try store.addMemory(persona: "p", content: "用户喜欢冰美式咖啡 三号", sourceKind: "manual", confidence: 1.0)
        let firstPage = try store.searchMemories(query: "冰美式", persona: "p", topK: 2, offset: 0)
        let secondPage = try store.searchMemories(query: "冰美式", persona: "p", topK: 2, offset: 2)
        #expect(firstPage.count == 2)
        #expect(secondPage.count == 1)
        #expect(Set(firstPage.map(\.id)).isDisjoint(with: Set(secondPage.map(\.id))))
    }

    @Test("删除会话级联: 清理未复核自动记忆, 保留已启用/手动记忆并解除来源")
    func cascadeOnSessionDelete() throws {
        let store = try makeMemoryV2Store()
        let pendingAuto = try store.addMemory(
            persona: "p", content: "待复核自动记忆 冰美式一号", sourceThread: "thread-1",
            sourceKind: "auto", confidence: 0.5, status: .pending
        )
        let activeAuto = try store.addMemory(
            persona: "p", content: "已启用自动记忆 冰美式二号", sourceThread: "thread-1",
            sourceKind: "auto", confidence: 0.8, status: .active
        )
        let manual = try store.addMemory(
            persona: "p", content: "手动记忆 冰美式三号", sourceThread: "thread-1",
            sourceKind: "manual", confidence: 1.0, status: .active
        )
        let otherPending = try store.addMemory(
            persona: "p", content: "另一会话待复核 冰美式四号", sourceThread: "thread-2",
            sourceKind: "auto", confidence: 0.5, status: .pending
        )
        try store.deleteSession(threadID: "thread-1", persona: "p")

        let pending = try store.listMemories(persona: "p", status: .pending)
        #expect(pending.map(\.id) == [otherPending])
        #expect(!pending.contains { $0.id == pendingAuto })
        let active = try store.listMemories(persona: "p", status: .active)
        #expect(Set(active.map(\.id)) == Set([activeAuto, manual]))
        #expect(active.allSatisfy { $0.sourceThread == nil })
        #expect(try store.searchMemories(query: "冰美式", persona: "p", topK: 10).allSatisfy { $0.status == .active })
        #expect(try store.searchMemories(query: "冰美式", persona: "p", topK: 10).contains { $0.id == activeAuto })
        #expect(try store.searchMemories(query: "冰美式", persona: "p", topK: 10).contains { $0.id == manual })
    }

    @Test("30 天未复核的自动记忆自动归档, 已启用记忆不受影响")
    func expireStalePending() throws {
        let dbDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hive-memory-expire-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
        let path = dbDir.appendingPathComponent("agent.db").path
        let old = Date().addingTimeInterval(-45 * 86_400)
        var store: SQLiteStore? = try SQLiteStore(path: path)
        let pendingID = try #require(try? store!.addMemory(
            persona: "p", content: "很久以前未复核的记忆", sourceKind: "auto", confidence: 0.5,
            status: .pending, createdAt: old
        ))
        let activeID = try #require(try? store!.addMemory(
            persona: "p", content: "很久以前已启用的记忆", sourceKind: "auto", confidence: 0.8,
            status: .active, createdAt: old
        ))
        let recent = try #require(try? store!.addMemory(
            persona: "p", content: "刚捕获的待复核记忆", sourceKind: "auto", confidence: 0.5,
            status: .pending, createdAt: Date()
        ))
        store = nil
        let reopened = try SQLiteStore(path: path)
        let pending = try reopened.listMemories(persona: "p", status: .pending)
        #expect(pending.map(\.id) == [recent])
        let archived = try reopened.listMemories(persona: "p", status: .archived)
        #expect(archived.map(\.id) == [pendingID])
        let active = try reopened.listMemories(persona: "p", status: .active)
        #expect(active.map(\.id) == [activeID])
        _ = pendingID
        _ = activeID
    }

    @Test("不同内容不会误去重")
    func distinctContentsKept() throws {
        let store = try makeMemoryV2Store()
        let a = try store.addMemory(persona: "p", content: "用户喜欢冰美式", sourceKind: "manual", confidence: 1.0)
        let b = try store.addMemory(persona: "p", content: "用户喜欢热拿铁", sourceKind: "manual", confidence: 1.0)
        #expect(a != b)
        #expect(try store.listMemories(persona: "p", kind: "long_term").count == 2)
    }
}
