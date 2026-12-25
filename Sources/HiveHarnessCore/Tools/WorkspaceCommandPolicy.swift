import Foundation

/// 工作区命令策略:从 `<workspace>/.hive/policy.json` 读取。
/// 缺省只允许常见测试/构建/只读检查命令;危险命令永远拒绝;不在白名单的命令需要审批。
public struct WorkspaceCommandPolicy: Codable, Sendable, Equatable {
    public static let relativePath = ".hive/policy.json"

    public var version: Int
    public var allowCommands: [String]
    public var denyCommands: [String]
    public var allowNetwork: Bool
    public var defaultTimeoutSeconds: Int
    public var maxTimeoutSeconds: Int

    public init(
        version: Int = 1,
        allowCommands: [String] = WorkspaceCommandPolicy.defaultAllowCommands,
        denyCommands: [String] = WorkspaceCommandPolicy.defaultDenyCommands,
        allowNetwork: Bool = false,
        defaultTimeoutSeconds: Int = 60,
        maxTimeoutSeconds: Int = 300
    ) {
        self.version = version
        self.allowCommands = allowCommands
        self.denyCommands = denyCommands
        self.allowNetwork = allowNetwork
        self.defaultTimeoutSeconds = defaultTimeoutSeconds
        self.maxTimeoutSeconds = maxTimeoutSeconds
    }

    private enum CodingKeys: String, CodingKey {
        case version, allowCommands, denyCommands, allowNetwork, defaultTimeoutSeconds, maxTimeoutSeconds
    }

    /// 缺省字段回填默认值,用户只需写要覆盖的字段。
    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        version = try container.decodeIfPresent(Int.self, forKey: .version) ?? 1
        allowCommands = try container.decodeIfPresent([String].self, forKey: .allowCommands)
            ?? Self.defaultAllowCommands
        denyCommands = try container.decodeIfPresent([String].self, forKey: .denyCommands)
            ?? Self.defaultDenyCommands
        allowNetwork = try container.decodeIfPresent(Bool.self, forKey: .allowNetwork) ?? false
        defaultTimeoutSeconds = try container.decodeIfPresent(Int.self, forKey: .defaultTimeoutSeconds) ?? 60
        maxTimeoutSeconds = try container.decodeIfPresent(Int.self, forKey: .maxTimeoutSeconds) ?? 300
    }

    public static let `default` = WorkspaceCommandPolicy()

    /// 默认允许:测试/构建/类型检查与只读检查。命令必须是单一简单命令(无 shell 管道/重定向/串联)。
    public static let defaultAllowCommands: [String] = [
        "swift build", "swift test", "swift package",
        "xcodebuild build", "xcodebuild test",
        "npm test", "npm run build", "npm run lint", "npm run typecheck", "npm run test",
        "pnpm test", "pnpm build", "pnpm lint", "pnpm run build", "pnpm run test",
        "yarn test", "yarn build", "yarn lint",
        "bun test",
        "pytest", "python -m pytest", "python3 -m pytest",
        "cargo test", "cargo build", "cargo check",
        "go test", "go build", "go vet",
        "make test", "make build", "make check",
        "deno test", "deno check",
        "dotnet test", "dotnet build",
        "git status", "git diff", "git log", "git show", "git branch", "git rev-parse",
        "ls", "pwd", "rg", "grep", "cat", "head", "tail", "wc", "file",
        "echo", "printf",
    ]

    /// 默认明确拒绝的高风险命令;deny 优先于 allow,即使 allowCommands 误加了也会被拦截。
    public static let defaultDenyCommands: [String] = [
        "rm", "rmdir", "sudo", "su", "doas", "chmod", "chown", "chgrp", "dd", "mkfs",
        "diskutil", "mount", "umount", "kill", "pkill", "killall", "launchctl", "defaults",
        "csrutil", "spctl", "ssh", "scp", "sftp", "rsync", "curl", "wget", "nc", "ncat",
        "socat", "telnet", "ftp", "open", "osascript", "shutdown", "reboot", "softwareupdate",
        "security", "codesign", "brew",
        "git push", "git reset", "git clean", "git checkout", "git switch", "git config",
        "git commit", "git merge", "git rebase", "git tag",
        "npm publish", "pnpm publish", "yarn publish", "cargo publish",
        "npm install", "pnpm install", "yarn install", "pip install", "pip3 install",
    ]

    public static func load(workspace: URL) throws -> WorkspaceCommandPolicy {
        let fileURL = workspace.appendingPathComponent(Self.relativePath)
        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            return .default
        }
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            throw ToolError.permissionDenied("无法读取 .hive/policy.json: \(error.localizedDescription)")
        }
        let policy: WorkspaceCommandPolicy
        do {
            policy = try JSONDecoder().decode(WorkspaceCommandPolicy.self, from: data)
        } catch {
            throw ToolError.permissionDenied("命令策略文件无效(.hive/policy.json): \(error.localizedDescription)")
        }
        try policy.validate()
        return policy
    }

    private func validate() throws {
        guard version == 1 else {
            throw ToolError.permissionDenied("不支持的命令策略版本: \(version)(当前仅支持 version=1)")
        }
        guard defaultTimeoutSeconds >= 1, maxTimeoutSeconds >= 1 else {
            throw ToolError.permissionDenied("命令策略超时时间必须为正数")
        }
        guard defaultTimeoutSeconds <= maxTimeoutSeconds else {
            throw ToolError.permissionDenied("defaultTimeoutSeconds 不能大于 maxTimeoutSeconds")
        }
        guard maxTimeoutSeconds <= 3_600 else {
            throw ToolError.permissionDenied("maxTimeoutSeconds 最大为 3600")
        }
        for pattern in allowCommands + denyCommands {
            let trimmed = pattern.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.count <= 200,
                  !trimmed.contains(where: { $0.isNewline || $0 == "\0" })
            else {
                throw ToolError.permissionDenied("命令策略包含无效规则: \(pattern)")
            }
        }
    }

    /// 策略判定:deny 优先,其次 allow 前缀,否则需要审批。
    public func evaluate(_ rawCommand: String) -> CommandPolicyDecision {
        let command = Self.normalizedForMatch(rawCommand)
        guard !command.isEmpty else {
            return .deny(reason: "命令为空")
        }
        if let forbidden = Self.shellMetaCharacter(in: rawCommand) {
            return .deny(reason: "策略模式只允许单一简单命令,禁止 shell 操作符/重定向「\(forbidden)」;如需管道/重定向请切到完全控制模式用 shell")
        }
        if let matched = denyCommands.first(where: { Self.matches(pattern: $0, command: command) }) {
            return .deny(reason: "命令命中禁止规则「\(matched)」")
        }
        if let matched = allowCommands.first(where: { Self.matches(pattern: $0, command: command) }) {
            return .allow(pattern: matched)
        }
        return .requiresApproval(reason: "命令不在 .hive/policy.json 的 allowCommands 白名单;可加入白名单,或本次审批后运行")
    }

    static func normalizedForMatch(_ command: String) -> String {
        command.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
    }

    /// allow/deny 规则按「完整命令或前缀 + 空格」匹配,不做子串匹配。
    static func matches(pattern: String, command: String) -> Bool {
        let normalizedPattern = normalizedForMatch(pattern)
        guard !normalizedPattern.isEmpty else { return false }
        return command == normalizedPattern || command.hasPrefix(normalizedPattern + " ")
    }

    static func shellMetaCharacter(in rawCommand: String) -> String? {
        if rawCommand.contains(where: { $0.isNewline || $0 == "\r" || $0 == "\0" }) {
            return "换行/NUL"
        }
        for token in [";", "&&", "||", "|", "&", "`", "$(", ">", "<"] where rawCommand.contains(token) {
            return token
        }
        return nil
    }
}

public enum CommandPolicyDecision: Sendable, Equatable {
    case allow(pattern: String)
    case requiresApproval(reason: String)
    case deny(reason: String)
}
