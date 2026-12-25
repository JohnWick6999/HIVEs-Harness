import Foundation

/// UX-1: 任务面板自适应显示策略(纯逻辑,可测试)。
/// - 没有进行中/待办任务且不在执行中时隐藏(不常驻占空间)
/// - 只有存在待办/进行中任务(或执行中且有计划)才出现
/// - 默认收起成右上角小胶囊;任务数 > 2 时展开卡片内部滚动
public enum TaskPanelPolicy {
    /// 展开卡片的最大宽度(pt)
    public static let maxWidth: Double = 336
    /// 展开卡片任务列表的最大高度(pt);超过后内部滚动
    public static let maxBodyHeight: Double = 208
    /// 超过该任务数才启用列表滚动(1–2 个任务自适应高度,不出现大块滚动区)
    public static let scrollThreshold: Int = 2
    /// 首次出现时默认收起为胶囊,不主动展开占据画面
    public static let collapsedByDefault: Bool = true

    /// 看板只展示未取消的任务;取消项保留在存储中,不占卡片空间也不参与进度分母。
    public static func visibleItems(_ items: [TaskItem]) -> [TaskItem] {
        items.filter { $0.status != .cancelled }
    }

    public static func shouldShow(items: [TaskItem], isBusy: Bool) -> Bool {
        return shouldShowVisible(visibleItems(items), isBusy: isBusy)
    }

    private static func shouldShowVisible(_ items: [TaskItem], isBusy: Bool) -> Bool {
        guard !items.isEmpty else { return false }
        let hasActive = items.contains { $0.status == .pending || $0.status == .inProgress }
        if hasActive { return true }
        // 全部完成/取消后隐藏;但运行中仍保留(agent 可能继续写回计划)
        return isBusy
    }

    public static func isScrollable(taskCount: Int) -> Bool {
        taskCount > scrollThreshold
    }

    public static func effectiveBodyHeight(taskCount: Int) -> Double? {
        isScrollable(taskCount: taskCount) ? maxBodyHeight : nil
    }

    /// 胶囊上显示的"当前焦点"任务:优先 in_progress,其次首个 pending。
    public static func focusItem(items: [TaskItem]) -> TaskItem? {
        items.first(where: { $0.status == .inProgress })
            ?? items.first(where: { $0.status == .pending })
    }
}
