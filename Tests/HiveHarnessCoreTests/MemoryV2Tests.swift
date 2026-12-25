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

    @Test("不同内容不会误去重")
    func distinctContentsKept() throws {
        let store = try makeMemoryV2Store()
        let a = try store.addMemory(persona: "p", content: "用户喜欢冰美式", sourceKind: "manual", confidence: 1.0)
        let b = try store.addMemory(persona: "p", content: "用户喜欢热拿铁", sourceKind: "manual", confidence: 1.0)
        #expect(a != b)
        #expect(try store.listMemories(persona: "p", kind: "long_term").count == 2)
    }
}
