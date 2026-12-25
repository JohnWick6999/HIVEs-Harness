import Foundation
import Darwin

public struct CommandExecutionResult: Sendable, Equatable {
    public let exitCode: Int32
    public let stdout: String
    public let stderr: String
    public let timedOut: Bool
    public let durationMs: Int
    public let networkAllowed: Bool
}

/// 工作区命令沙箱:macOS Seatbelt(sandbox-exec)。
/// 默认拒绝网络;只允许写工作区/临时目录/构建缓存;禁止读取常见凭据路径。
public struct WorkspaceCommandSandbox: Sendable {
    public let workspace: URL
    public let policy: WorkspaceCommandPolicy
    public let homeDirectory: URL
    private let rawWorkspacePath: String
    private let rawHomePath: String

    public init(
        workspace: URL,
        policy: WorkspaceCommandPolicy,
        homeDirectory: URL? = nil
    ) {
        let rawWorkspace = workspace.standardizedFileURL
        let rawHome = (homeDirectory ?? FileManager.default.homeDirectoryForCurrentUser).standardizedFileURL
        self.rawWorkspacePath = rawWorkspace.path
        self.rawHomePath = rawHome.path
        self.workspace = URL(fileURLWithPath: Self.realPath(rawWorkspace.path))
        self.homeDirectory = URL(fileURLWithPath: Self.realPath(rawHome.path))
        self.policy = policy
    }

    /// 仅测试/审计使用:查看生成的 Seatbelt 规则。
    public func profile() -> String {
        let home = Self.escape(homeDirectory.path)
        let ws = Self.escape(workspace.path)
        let tmpFromEnv = ProcessInfo.processInfo.environment["TMPDIR"]
        let tmpResolved = Self.realPath(tmpFromEnv ?? FileManager.default.temporaryDirectory.path)
        var tempPaths = Set<String>([tmpResolved, "/private/tmp", "/tmp", FileManager.default.temporaryDirectory.path])
        if let tmpFromEnv { tempPaths.insert(tmpFromEnv) }

        let sensitiveRelative = [
            ".ssh", ".aws", ".gnupg", ".dsh", ".kube", ".docker", ".netrc", ".git-credentials",
            ".npmrc", ".pypirc", ".zsh_history", ".bash_history",
            ".config/gh", ".config/gcloud", ".local/share/keyrings",
            "Library/Keychains", "Library/Cookies", "Library/Safari", "Library/Mail", "Library/Messages",
            "Library/Application Support/HiveHarness",
            "Library/Application Support/DeepSeek Harness",
            "Library/Application Support/Google/Chrome",
            "Library/Application Support/Code",
            "Library/Application Support/Cursor",
        ]
        var sensitive: [String] = []
        for relative in sensitiveRelative {
            let resolved = Self.realPath(homeDirectory.appendingPathComponent(relative).path)
            let raw = URL(fileURLWithPath: rawHomePath).appendingPathComponent(relative).standardizedFileURL.path
            // 工作区若恰好位于敏感目录内,不能把工作区自己封掉。
            if workspace.path == resolved || workspace.path.hasPrefix(resolved + "/") { continue }
            if rawWorkspacePath == raw || rawWorkspacePath.hasPrefix(raw + "/") { continue }
            if !sensitive.contains(resolved) { sensitive.append(resolved) }
            if raw != resolved, !sensitive.contains(raw) { sensitive.append(raw) }
        }

        var lines: [String] = [
            "(version 1)",
            "(deny default)",
            "(allow process-fork)",
            "(allow process-exec*)",
            "(allow signal (target self))",
            "(allow file-read*)",
        ]
        if !sensitive.isEmpty {
            let paths = sensitive.map { "(subpath \"\(Self.escape($0))\")" }.joined(separator: " ")
            lines.append("(deny file-read* \(paths))")
            lines.append("(deny file-read-metadata \(paths))")
        }
        let cachesPath = Self.escape(homeDirectory.appendingPathComponent("Library/Caches").path)
        let developerPath = Self.escape(homeDirectory.appendingPathComponent("Library/Developer").path)
        let dotCachePath = Self.escape(homeDirectory.appendingPathComponent(".cache").path)
        let rawWs = Self.escape(rawWorkspacePath)
        let rawCaches = Self.escape(URL(fileURLWithPath: rawHomePath).appendingPathComponent("Library/Caches").path)
        let rawDeveloper = Self.escape(URL(fileURLWithPath: rawHomePath).appendingPathComponent("Library/Developer").path)
        let rawDotCache = Self.escape(URL(fileURLWithPath: rawHomePath).appendingPathComponent(".cache").path)
        var writePaths = [
            "(subpath \"\(ws)\")",
            "(subpath \"\(rawWs)\")",
            "(literal \"/dev/null\")",
            "(subpath \"\(cachesPath)\")",
            "(subpath \"\(rawCaches)\")",
            "(subpath \"\(developerPath)\")",
            "(subpath \"\(rawDeveloper)\")",
            "(subpath \"\(dotCachePath)\")",
            "(subpath \"\(rawDotCache)\")",
        ]
        writePaths.append(contentsOf: tempPaths.map { "(subpath \"\(Self.escape($0))\")" })
        lines.append("(allow file-write* \(writePaths.joined(separator: " ")))")
        lines.append("(allow sysctl-read)")
        lines.append("(allow mach-lookup)")
        lines.append("(allow iokit-get-properties)")
        if policy.allowNetwork {
            lines.append("(allow network*)")
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// 清洗环境变量:不继承父进程的 API Key/Token;仅保留构建所需项。
    public func environment(base: [String: String] = ProcessInfo.processInfo.environment) -> [String: String] {
        var env: [String: String] = [
            "HOME": homeDirectory.path,
            "USER": base["USER"] ?? NSUserName(),
            "LOGNAME": base["LOGNAME"] ?? NSUserName(),
            "PATH": "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/opt/homebrew/sbin:/usr/local/bin",
            "TERM": "dumb",
            "LANG": base["LANG"] ?? "en_US.UTF-8",
            "LC_ALL": base["LC_ALL"] ?? "",
            "TMPDIR": base["TMPDIR"] ?? NSTemporaryDirectory(),
            "NO_COLOR": "1",
            "PAGER": "cat",
            "GIT_PAGER": "cat",
            "GIT_TERMINAL_PROMPT": "0",
        ]
        for key in ["DEVELOPER_DIR", "SDKROOT", "TOOLCHAINS"] {
            if let value = base[key], !value.isEmpty { env[key] = value }
        }
        if env["LC_ALL"]?.isEmpty == true { env.removeValue(forKey: "LC_ALL") }
        return env
    }

    public func run(
        command: String,
        timeout: Int,
        baseEnvironment: [String: String]? = nil
    ) async throws -> CommandExecutionResult {
        let environment = environment(base: baseEnvironment ?? ProcessInfo.processInfo.environment)
        let profile = profile()
        let workspacePath = workspace.path
        let timeout = max(1, timeout)
        return try await Task.detached(priority: .userInitiated) {
            try Self.runBlocking(
                command: command,
                profile: profile,
                workspace: workspacePath,
                environment: environment,
                timeout: timeout,
                networkAllowed: self.policy.allowNetwork
            )
        }.value
    }

    private static func runBlocking(
        command: String,
        profile: String,
        workspace: String,
        environment: [String: String],
        timeout: Int,
        networkAllowed: Bool
    ) throws -> CommandExecutionResult {
        let sandboxExec = "/usr/bin/sandbox-exec"
        guard FileManager.default.isExecutableFile(atPath: sandboxExec) else {
            throw ToolError.execution("当前系统没有 /usr/bin/sandbox-exec,无法在沙箱中运行命令;可用完全控制模式 shell 手动执行。")
        }
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("hive-cmd-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let outURL = tempDir.appendingPathComponent("stdout")
        let errURL = tempDir.appendingPathComponent("stderr")
        FileManager.default.createFile(atPath: outURL.path, contents: nil)
        FileManager.default.createFile(atPath: errURL.path, contents: nil)
        let outHandle = try FileHandle(forWritingTo: outURL)
        let errHandle = try FileHandle(forWritingTo: errURL)
        defer {
            try? outHandle.close()
            try? errHandle.close()
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: sandboxExec)
        process.arguments = ["-p", profile, "/bin/zsh", "-lc", command]
        process.currentDirectoryURL = URL(fileURLWithPath: workspace)
        process.environment = environment
        process.standardOutput = outHandle
        process.standardError = errHandle
        process.standardInput = FileHandle.nullDevice

        let box = CommandProcessBox(process)
        let started = Date()
        do {
            try process.run()
        } catch {
            throw ToolError.execution("无法启动沙箱命令: \(error.localizedDescription)")
        }
        let timer = DispatchSource.makeTimerSource(queue: .global())
        timer.schedule(deadline: .now() + .seconds(timeout))
        timer.setEventHandler { box.terminate() }
        timer.resume()
        process.waitUntilExit()
        timer.cancel()
        let timedOut = box.timedOut
        let durationMs = Int(Date().timeIntervalSince(started) * 1000)

        // 先关闭 parent 的写句柄再读,避免缓冲区未刷新。
        try? outHandle.close()
        try? errHandle.close()
        let outData = (try? Data(contentsOf: outURL)) ?? Data()
        let errData = (try? Data(contentsOf: errURL)) ?? Data()
        let stdout = decode(outData)
        let stderr = decode(errData)
        return CommandExecutionResult(
            exitCode: timedOut ? -1 : process.terminationStatus,
            stdout: stdout,
            stderr: stderr,
            timedOut: timedOut,
            durationMs: durationMs,
            networkAllowed: networkAllowed
        )
    }

    private static func decode(_ data: Data) -> String {
        let prefix = data.prefix(32_000)
        return String(data: prefix, encoding: .utf8)
            ?? String(data: prefix, encoding: .isoLatin1)
            ?? ""
    }

    private static func escape(_ value: String) -> String {
        value.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    /// Foundation 的 resolvingSymlinksInPath 在 /var → /private/var 上不可靠;
    /// Seatbelt 按真实路径匹配,这里用 POSIX realpath 同时保留原始路径变体。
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

private final class CommandProcessBox: @unchecked Sendable {
    private let process: Process
    private let lock = NSLock()
    private var _timedOut = false

    init(_ process: Process) { self.process = process }

    var timedOut: Bool {
        lock.lock()
        defer { lock.unlock() }
        return _timedOut
    }

    func terminate() {
        lock.lock()
        _timedOut = true
        lock.unlock()
        if process.isRunning { process.terminate() }
        let pid = process.processIdentifier
        if pid > 0 {
            kill(pid, SIGKILL)
            // 若 shell 已启动子进程,尽量一并结束其进程组。
            kill(-pid, SIGKILL)
        }
    }
}

/// 工作区受控命令工具:`.hive/policy.json` 白名单 + Seatbelt + 审批。
public struct RunCommandTool: Tool {
    public let name = "run_command"
    public let spec = ToolSpec(
        name: "run_command",
        description: """
        Run a policy-controlled workspace command inside a macOS sandbox. Allowed for common test/build/read checks in this workspace; allowlisted commands run automatically, other non-denied commands need approval. Network is disabled unless .hive/policy.json allows it; writes are limited to the workspace, temp, and build caches; credentials paths are blocked. Only a single simple command is accepted (no pipes, redirects, &&, ;, backticks, $()). Use full-control shell for arbitrary commands.
        """,
        parameters: [
            "type": AnyCodable("object"),
            "properties": AnyCodable([
                "command": ["type": "string", "description": "单个简单命令,例如 swift test --filter Foo 或 echo hello;不支持管道/重定向/串联"],
                "timeout_seconds": ["type": "integer", "description": "默认由 .hive/policy.json 决定(默认 60),最大 maxTimeoutSeconds(默认 300)"],
            ]),
            "required": AnyCodable(["command"]),
        ]
    )

    private let workspace: URL
    private let overridePolicy: WorkspaceCommandPolicy?
    private let approval: ApprovalHandler?
    private let homeDirectory: URL?

    /// SwiftPM 会在子进程上再套一层 sandbox,而嵌套 Seatbelt 会被系统拒绝。
    /// 外层已经是我们的工作区 Seatbelt,因此自动给 swift test/build/package/run 关闭内层 sandbox。
    static func effectiveCommand(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let tokens = trimmed.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard tokens.count >= 2, tokens[0] == "swift",
              ["test", "build", "package", "run"].contains(tokens[1]),
              !tokens.contains("--disable-sandbox")
        else { return trimmed }
        let prefix = "swift \(tokens[1])"
        let remainder = trimmed.dropFirst(prefix.count)
        return prefix + " --disable-sandbox" + remainder
    }

    public init(
        workspace: URL,
        policy: WorkspaceCommandPolicy? = nil,
        approval: ApprovalHandler? = nil,
        homeDirectory: URL? = nil
    ) {
        self.workspace = workspace
        self.overridePolicy = policy
        self.approval = approval
        self.homeDirectory = homeDirectory
    }

    public func run(arguments: [String: AnyCodable]) async throws -> ToolResult {
        let raw = (arguments["command"]?.value as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { throw ToolError.invalidArguments("run_command 需要 command") }
        guard raw.count <= 2_000 else { throw ToolError.invalidArguments("run_command 命令过长(最多 2000 字符)") }

        let policy: WorkspaceCommandPolicy
        let source: String
        if let overridePolicy {
            policy = overridePolicy
            source = "inline"
        } else {
            policy = try WorkspaceCommandPolicy.load(workspace: workspace)
            let path = workspace.appendingPathComponent(WorkspaceCommandPolicy.relativePath).path
            source = FileManager.default.fileExists(atPath: path) ? ".hive/policy.json" : "default"
        }

        switch policy.evaluate(raw) {
        case .deny(let reason):
            throw ToolError.permissionDenied("run_command 被策略拒绝: \(reason)")
        case .allow:
            break
        case .requiresApproval(let reason):
            guard let approval else {
                throw ToolError.approvalDenied("run_command 需要审批但未配置审批处理器: \(reason)")
            }
            let request = ApprovalRequest(
                kind: .toolExecution,
                detail: "run_command\n\(raw)\n\n原因: \(reason)\n策略: \(source)",
                subject: "run_command:" + ApprovalTarget.shellScope(raw)
            )
            let decision = await approval(request)
            guard decision != .reject else {
                throw ToolError.approvalDenied("用户拒绝执行命令: \(raw)")
            }
        }

        let requested = arguments["timeout_seconds"]?.value as? Int ?? policy.defaultTimeoutSeconds
        let timeout = min(policy.maxTimeoutSeconds, max(1, requested))
        let sandbox = WorkspaceCommandSandbox(workspace: workspace, policy: policy, homeDirectory: homeDirectory)
        let effective = Self.effectiveCommand(raw)
        let result = try await sandbox.run(command: effective, timeout: timeout)

        var parts: [String] = []
        let exitText = result.timedOut ? "exit -1 (timeout after \(timeout)s)" : "exit \(result.exitCode)"
        var header = "\(exitText) · sandbox: seatbelt · network: \(policy.allowNetwork ? "allowed" : "denied") · policy: \(source) · \(result.durationMs)ms"
        if effective != raw { header += " · SwiftPM inner sandbox disabled" }
        parts.append(header)
        if !result.stdout.isEmpty {
            parts.append("--- stdout ---\n\(result.stdout)")
        }
        if !result.stderr.isEmpty {
            parts.append("--- stderr ---\n\(result.stderr)")
        }
        if result.stdout.isEmpty && result.stderr.isEmpty {
            parts.append("(无输出)")
        }
        let text = String(parts.joined(separator: "\n\n").prefix(48_000))
        return ToolResult(text: text, isError: result.exitCode != 0 || result.timedOut)
    }
}
