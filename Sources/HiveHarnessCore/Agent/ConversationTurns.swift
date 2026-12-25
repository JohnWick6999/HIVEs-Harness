import Foundation

/// 对话轮次摘要:用于右侧对话条和悬停预览。
public struct ConversationTurn: Sendable, Equatable, Identifiable {
    public var id: UUID
    public var index: Int
    public var userText: String
    public var assistantText: String
    public var targetMessageID: UUID

    public init(
        id: UUID,
        index: Int,
        userText: String,
        assistantText: String,
        targetMessageID: UUID
    ) {
        self.id = id
        self.index = index
        self.userText = userText
        self.assistantText = assistantText
        self.targetMessageID = targetMessageID
    }
}

public enum ConversationTurnBuilder {
    public static func build(_ messages: [ChatMessage]) -> [ConversationTurn] {
        var turns: [ConversationTurn] = []
        var current: (id: UUID, user: String, assistant: String)?

        func flush() {
            guard let current else { return }
            turns.append(
                ConversationTurn(
                    id: current.id,
                    index: turns.count + 1,
                    userText: summary(current.user, limit: 90),
                    assistantText: summary(current.assistant, limit: 140),
                    targetMessageID: current.id
                )
            )
        }

        for message in messages {
            switch message.role {
            case .user:
                flush()
                current = (message.id, message.content.plainText, "")
            case .assistant:
                if var turn = current {
                    let text = message.content.plainText
                    if !text.isEmpty {
                        turn.assistant += (turn.assistant.isEmpty ? "" : "\n") + text
                    }
                    current = turn
                }
            default:
                break
            }
        }
        flush()
        return turns
    }

    /// 当前可见消息属于哪一轮:assistant / tool 消息归到它之前最近的 user 轮。
    public static func turnID(containing messageID: UUID, in messages: [ChatMessage]) -> UUID? {
        guard let visibleIndex = messages.firstIndex(where: { $0.id == messageID }) else {
            return nil
        }
        var result: UUID?
        for turn in build(messages) {
            guard let headerIndex = messages.firstIndex(where: { $0.id == turn.targetMessageID })
            else { continue }
            if headerIndex <= visibleIndex {
                result = turn.id
            } else {
                break
            }
        }
        return result
    }

    private static func summary(_ text: String, limit: Int) -> String {
        let cleaned = text
            .replacingOccurrences(of: "\n\n[用户上传附件]", with: "\n[附件]")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.count > limit else { return cleaned }
        return String(cleaned.prefix(limit)) + "…"
    }
}

/// 重启/刷新后只展示有内容的对话消息:
/// 工具循环的 checkpoint 会保留 assistant 空占位(toolCalls)与 tool 结果,这些是 Agent 内部
/// 历史,不应在重启后渲染成大量「正在思考…」气泡或原始工具输出。
public enum ChatReloadPresentation {
    public static func visibleMessages(_ messages: [ChatMessage]) -> [ChatMessage] {
        messages.filter { message in
            switch message.role {
            case .user:
                return true
            case .assistant:
                let text = message.content.plainText.trimmingCharacters(in: .whitespacesAndNewlines)
                return !text.isEmpty || !message.fileAttachments.isEmpty
            case .tool:
                return false
            case .system:
                return !message.content.plainText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            }
        }
    }
}
