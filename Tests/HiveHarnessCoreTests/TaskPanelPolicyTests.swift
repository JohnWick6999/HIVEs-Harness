import Foundation
@testable import HiveHarnessCore
import Testing

private func task(_ text: String, _ status: TaskStatus) -> TaskItem {
    TaskItem(content: text, status: status)
}

@Suite("UX-1 任务面板自适应策略")
struct TaskPanelPolicyTests {
    @Test("无任务/全部完成或取消时隐藏; 有待办/进行中或运行中显示")
    func visibility() {
        #expect(!TaskPanelPolicy.shouldShow(items: [], isBusy: false))
        #expect(!TaskPanelPolicy.shouldShow(items: [], isBusy: true))
        #expect(TaskPanelPolicy.shouldShow(items: [task("a", .pending)], isBusy: false))
        #expect(TaskPanelPolicy.shouldShow(items: [task("a", .inProgress)], isBusy: false))
        #expect(TaskPanelPolicy.shouldShow(items: [task("a", .completed), task("b", .pending)], isBusy: false))
        #expect(!TaskPanelPolicy.shouldShow(items: [task("a", .completed)], isBusy: false))
        #expect(!TaskPanelPolicy.shouldShow(items: [task("a", .cancelled)], isBusy: false))
        // 运行中即使全部已完成也保留(agent 可能继续写回计划)
        #expect(TaskPanelPolicy.shouldShow(items: [task("a", .completed)], isBusy: true))
        // 已取消任务不展示、不计入进度分母;全部取消时隐藏
        #expect(TaskPanelPolicy.visibleItems([task("a", .cancelled), task("b", .pending)]).map(\.content) == ["b"])
        #expect(!TaskPanelPolicy.shouldShow(items: [task("a", .cancelled)], isBusy: true))
        #expect(TaskPanelPolicy.shouldShow(items: [task("a", .cancelled), task("b", .pending)], isBusy: false))
    }

    @Test("默认收起; 小任务数自适应高度, 超过 2 个才内部滚动; 卡片限宽/限高")
    func sizing() {
        #expect(TaskPanelPolicy.collapsedByDefault)
        #expect(!TaskPanelPolicy.isScrollable(taskCount: 0))
        #expect(!TaskPanelPolicy.isScrollable(taskCount: 1))
        #expect(!TaskPanelPolicy.isScrollable(taskCount: 2))
        #expect(TaskPanelPolicy.isScrollable(taskCount: 3))
        #expect(TaskPanelPolicy.effectiveBodyHeight(taskCount: 2) == nil)
        #expect(TaskPanelPolicy.effectiveBodyHeight(taskCount: 3) == TaskPanelPolicy.maxBodyHeight)
        #expect(TaskPanelPolicy.maxWidth <= 360, "卡片不再横跨/占满顶部")
        #expect(TaskPanelPolicy.maxBodyHeight <= 240, "展开高度有上限")
        #expect(TaskPanelPolicy.scrollThreshold == 2)
    }

    @Test("胶囊焦点: 优先 in_progress, 其次首个 pending")
    func focusItem() {
        let items = [
            task("待办一", .pending),
            task("进行中", .inProgress),
            task("待办二", .pending),
            task("已完成", .completed),
        ]
        #expect(TaskPanelPolicy.focusItem(items: items)?.content == "进行中")
        let pendingOnly = [task("已完成", .completed), task("待办一", .pending), task("待办二", .pending)]
        #expect(TaskPanelPolicy.focusItem(items: pendingOnly)?.content == "待办一")
        #expect(TaskPanelPolicy.focusItem(items: [task("已完成", .completed)]) == nil)
    }
}
