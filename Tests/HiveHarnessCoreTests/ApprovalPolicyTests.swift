import Foundation
@testable import HiveHarnessCore
import Testing

@Suite("审批租约与作用域")
struct ApprovalPolicyTests {
    @Test("租约只在有效期内允许，过期后要求重新审批")
    func leaseExpiry() {
        let start = Date(timeIntervalSince1970: 2_000_000_000)
        var store = ApprovalLeaseStore(defaultDuration: 600)
        let key = "tool_execution|shell:git status"
        let before = store.isAllowed(key: key, now: start)
        #expect(!before)

        store.allow(key: key, now: start)
        let active = store.isAllowed(key: key, now: start.addingTimeInterval(599))
        let expired = store.isAllowed(key: key, now: start.addingTimeInterval(600))
        #expect(active)
        #expect(!expired)
    }

    @Test("切换作用域/清空后租约失效")
    func revokeAll() {
        let now = Date(timeIntervalSince1970: 2_000_000_000)
        var store = ApprovalLeaseStore()
        store.allow(key: "a", now: now)
        store.allow(key: "b", now: now)
        store.removeAll()
        let a = store.isAllowed(key: "a", now: now)
        let b = store.isAllowed(key: "b", now: now)
        #expect(!a)
        #expect(!b)
        #expect(store.leases.isEmpty)
    }

    @Test("shell 作用域按命令限制，开发命令按子命令复用")
    func shellScope() {
        #expect(
            ApprovalTarget.describe(tool: "shell", arguments: #"{"command":"git status"}"#)
                == "shell:git status"
        )
        #expect(
            ApprovalTarget.describe(tool: "shell", arguments: #"{"command":"git diff"}"#)
                == "shell:git diff"
        )
        #expect(
            ApprovalTarget.describe(tool: "shell", arguments: #"{"command":"rm -rf /tmp/x"}"#)
                == "shell:rm -rf /tmp/x"
        )
        #expect(
            ApprovalTarget.describe(tool: "shell", arguments: #"{"command":"git -c x.y status"}"#)
                == "shell:git -c x.y status"
        )
        #expect(
            ApprovalTarget.describe(tool: "run_command", arguments: #"{"command":"swift test --filter Foo"}"#)
                == "run_command:swift test"
        )
        #expect(
            ApprovalTarget.describe(tool: "run_command", arguments: #"{"command":"pwd"}"#)
                == "run_command:pwd"
        )
    }

    @Test("HTTP 作用域包含方法与 host，不把不同 host 合并")
    func httpScope() {
        let get = ApprovalTarget.describe(
            tool: "http_get",
            arguments: #"{"url":"https://example.com/a","method":"GET"}"#
        )
        let postOther = ApprovalTarget.describe(
            tool: "http_get",
            arguments: #"{"url":"https://other.example/b","method":"POST"}"#
        )
        #expect(get == "http_get:GET:example.com")
        #expect(postOther == "http_get:POST:other.example")
        #expect(get != postOther)
    }

    @Test("非工具目标不会互相批准")
    func keysDiffer() {
        let first = ApprovalRequest(
            kind: .toolExecution,
            detail: "git status",
            subject: "shell:git status"
        )
        let second = ApprovalRequest(
            kind: .toolExecution,
            detail: "git diff",
            subject: "shell:git diff"
        )
        #expect(first.key != second.key)
    }
}
