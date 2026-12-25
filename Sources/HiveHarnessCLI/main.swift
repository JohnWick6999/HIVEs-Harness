import Darwin
import Foundation
import HiveHarnessCore

let hiveVersion = "0.1.0"

func hiveUsage() -> String {
    """
    hive — HiveHarness headless CLI / local bridge (N9)

    Usage:
      hive run     [options]      Run one Agent turn headlessly (sandbox by default)
      hive serve   [options]      Start loopback HTTP bridge (chat read-only by default)
      hive capsule export|import|preview|list [options]   Handoff Capsule / DSH interchange
      hive version | help

    Run options:
      --workspace PATH            Workspace root (default: current directory)
      --message TEXT              User message; or pipe stdin
      --mode chat|sandbox         chat=read-only; sandbox=controlled workspace (default: sandbox)
      --persona ID                Persona id (default: config)
      --thread ID                 Conversation thread id (default: cli_<uuid>)
      --max-rounds N              Override max tool rounds (1...40)
      --approval deny|prompt      Non-interactive default deny; prompt requires TTY
      --json                      Print one final JSON outcome
      --jsonl                     Print NDJSON event stream, ending with {"type":"outcome",...}
      --data-dir PATH             Config/DB dir (default: ~/Library/Application Support/HiveHarness)
      --keychain-service NAME     Keychain service (default: com.hiveharness.app)

    Serve options:
      --workspace PATH            Workspace root (default: current directory)
      --port PORT                 Listen port (default: 8787; 0 = random)
      --mode chat|sandbox         chat=read-only no token needed; sandbox requires token
      --token TOKEN               Bearer token (or env HIVE_SERVE_TOKEN; min 16 chars)
      --data-dir PATH             Config/DB dir
      --keychain-service NAME     Keychain service

    Capsule options:
      export --thread ID --workspace DIR [--persona assistant]
             [--goal TEXT] [--plan TEXT ...] [--decision TEXT ...] [--artifact PATH ...]
             [--data-dir PATH] [--dsh-dir DIR] [--json]
      import <capsule.md> [--workspace DIR] [--persona assistant] [--thread ID] [--data-dir PATH] [--json]
      preview <capsule.md> [--json]
      list [--data-dir PATH] [--json]
      export writes DSH-compatible Markdown + control state under <data-dir>/capsules and handoffs/state.
      --dsh-dir DIR additionally copies capsule/state into DIR/handoffs (explicit opt-in; default off).
      import creates a new HIVE thread whose first user message is the continuation prompt.

    Serve endpoints (loopback only):
      GET  /health
      POST /v1/run                {"message":"...","persona?":"...","thread_id?":"...","max_rounds?":N}
      POST /v1/run/stream         same body; NDJSON: chunk/tool/plan/context/fallback/limit/finished/outcome/error

    Safety:
      • full mode is intentionally unavailable headless (approval-required); use the HIVE App.
      • sandbox writes only inside workspace; run_command is policy/Seatbelt gated; approval-gated tools are denied.
      • serve sandbox requires a Bearer token (≥16 chars) and binds 127.0.0.1 only; never prints the token.
      • chat / serve chat uses gatewayReadOnlyTools; no file writes, shell, memory writes, or subagents.
    """
}

func fail(_ message: String, code: Int32 = 2) -> Never {
    FileHandle.standardError.write(Data(("hive: " + message + "\n").utf8))
    exit(code)
}

func writeStdout(_ text: String) {
    FileHandle.standardOutput.write(Data(text.utf8))
}

func jsonString(_ object: [String: Any], pretty: Bool = false) -> String? {
    guard JSONSerialization.isValidJSONObject(object),
          let data = try? JSONSerialization.data(
            withJSONObject: object,
            options: pretty ? [.prettyPrinted, .sortedKeys] : [.sortedKeys]
          ),
          let text = String(data: data, encoding: .utf8)
    else { return nil }
    return text
}

struct ParsedHiveArgs {
    var command: String
    var options: [String: String] = [:]
    var multi: [String: [String]] = [:]
    var flags: Set<String> = []
    var positional: [String] = []
}

func parseHiveArgs() -> ParsedHiveArgs {
    var raw = Array(CommandLine.arguments.dropFirst())
    guard !raw.isEmpty else {
        print(hiveUsage())
        exit(0)
    }
    let first = raw.removeFirst()
    if first == "help" || first == "--help" || first == "-h" {
        print(hiveUsage())
        exit(0)
    }
    if first == "version" || first == "--version" || first == "-v" {
        print("hive \(hiveVersion) · HiveHarness M2/N9")
        exit(0)
    }
    var parsed = ParsedHiveArgs(command: first)
    var index = 0
    while index < raw.count {
        let arg = raw[index]
        guard arg.hasPrefix("--") else {
            parsed.positional.append(arg)
            index += 1
            continue
        }
        if arg == "--help" || arg == "-h" {
            parsed.flags.insert("help")
            index += 1
            continue
        }
        if arg == "--json" || arg == "--jsonl" {
            parsed.flags.insert(String(arg.dropFirst(2)))
            index += 1
            continue
        }
        if let equals = arg.firstIndex(of: "=") {
            let key = String(arg[arg.index(arg.startIndex, offsetBy: 2)..<equals])
            let value = String(arg[arg.index(after: equals)...])
            parsed.options[key] = value
            parsed.multi[key, default: []].append(value)
            index += 1
            continue
        }
        let key = String(arg.dropFirst(2))
        guard index + 1 < raw.count else { fail("option \(arg) requires a value") }
        parsed.options[key] = raw[index + 1]
        parsed.multi[key, default: []].append(raw[index + 1])
        index += 2
    }
    return parsed
}

func allowedKeys(_ command: String) -> Set<String> {
    switch command {
    case "run":
        return ["workspace", "message", "mode", "persona", "thread", "max-rounds", "approval", "data-dir", "keychain-service"]
    case "serve":
        return ["workspace", "port", "mode", "token", "data-dir", "keychain-service"]
    case "capsule":
        return ["workspace", "thread", "persona", "goal", "plan", "decision", "artifact", "data-dir", "dsh-dir"]
    default:
        return []
    }
}

func parseMode(_ raw: String) -> HeadlessMode {
    switch raw.lowercased() {
    case "chat", "readonly", "read-only": return .chat
    case "sandbox", "safe": return .sandbox
    case "full":
        fail("headless 不提供 full 模式:full 的外部写入/执行需要 UI 逐次审批;请使用 HIVE App。")
    default:
        fail("未知 mode: \(raw)(可用 chat / sandbox)")
    }
}

func resolveWorkspace(_ raw: String?) -> URL {
    let path = raw ?? FileManager.default.currentDirectoryPath
    let expanded = (path as NSString).expandingTildeInPath
    let url = URL(fileURLWithPath: expanded, isDirectory: true).standardizedFileURL
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
        fail("工作区不存在或不是目录: \(url.path)")
    }
    return url
}

func resolveDataDirectory(_ raw: String?) -> URL {
    if let raw {
        return URL(fileURLWithPath: (raw as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
    }
    return HeadlessRunner.defaultDataDirectory()
}

func runCommand(_ parsed: ParsedHiveArgs) async {
    if parsed.flags.contains("help") {
        print(hiveUsage())
        exit(0)
    }
    guard parsed.positional.isEmpty else { fail("run: unexpected argument \(parsed.positional[0])") }
    let allowed = allowedKeys("run")
    for key in parsed.options.keys where !allowed.contains(key) {
        fail("run: unknown option --\(key)")
    }
    let workspace = resolveWorkspace(parsed.options["workspace"])
    let mode = parseMode(parsed.options["mode"] ?? "sandbox")
    let dataDirectory = resolveDataDirectory(parsed.options["data-dir"])
    let keychainService = parsed.options["keychain-service"] ?? "com.hiveharness.app"
    let jsonFlag = parsed.flags.contains("json")
    let jsonlFlag = parsed.flags.contains("jsonl")
    if jsonFlag && jsonlFlag { fail("--json 与 --jsonl 不能同时使用") }

    var message = parsed.options["message"]?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
    if message.isEmpty {
        if isatty(STDIN_FILENO) != 0 {
            fail("需要 --message TEXT(或通过 stdin 传入消息)")
        }
        let data = FileHandle.standardInput.readDataToEndOfFile()
        message = (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    if message.isEmpty { fail("消息不能为空") }

    var maxRounds: Int?
    if let raw = parsed.options["max-rounds"] {
        guard let value = Int(raw), (1...40).contains(value) else { fail("--max-rounds 必须在 1...40") }
        maxRounds = value
    }
    let approvalMode = (parsed.options["approval"] ?? "deny").lowercased()
    guard approvalMode == "deny" || approvalMode == "prompt" else {
        fail("--approval 仅支持 deny / prompt")
    }
    var approvalHandler: ApprovalHandler?
    if approvalMode == "prompt" {
        guard isatty(STDIN_FILENO) != 0 else {
            fail("--approval prompt 需要交互式 TTY;headless/管道请使用默认 --approval deny")
        }
        approvalHandler = { request in
            let text = "\n[审批] \(request.kind.title)\n\(request.subject ?? "")\n\(request.detail)\n允许一次? [y]es / [a]lways / [N]o: "
            FileHandle.standardError.write(Data(text.utf8))
            let answer = readLine()?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() ?? ""
            if answer == "y" || answer == "yes" { return .once }
            if answer == "a" || answer == "always" { return .always }
            return .reject
        }
    }

    let runner = HeadlessRunner(
        workspace: workspace,
        mode: mode,
        dataDirectory: dataDirectory,
        approvalHandler: approvalHandler,
        keychain: KeychainStore(service: keychainService)
    )
    let emitEvents: @Sendable (AgentStreamEvent) -> Void = { event in
        guard jsonlFlag, let object = HeadlessJSON.event(event), let line = HeadlessJSON.line(object) else { return }
        writeStdout(line + "\n")
    }
    do {
        let outcome = try await runner.run(
            message: message,
            persona: parsed.options["persona"],
            threadID: parsed.options["thread"],
            maxRounds: maxRounds,
            onEvent: emitEvents
        )
        if jsonFlag {
            if let text = jsonString(HeadlessJSON.outcome(outcome), pretty: true) { writeStdout(text + "\n") }
        } else if jsonlFlag {
            if let line = HeadlessJSON.line(HeadlessJSON.outcome(outcome)) { writeStdout(line + "\n") }
        } else {
            let reply = outcome.result.reply
            writeStdout(reply.hasSuffix("\n") ? reply : reply + "\n")
        }
        exit(outcome.result.success ? 0 : 1)
    } catch {
        if jsonlFlag {
            if let line = HeadlessJSON.line(HeadlessJSON.error(error.localizedDescription)) { writeStdout(line + "\n") }
        } else if jsonFlag {
            if let text = jsonString([
                "type": "outcome", "ok": false, "error": error.localizedDescription,
            ], pretty: true) { writeStdout(text + "\n") }
        }
        fail(error.localizedDescription, code: 1)
    }
}

func serveCommand(_ parsed: ParsedHiveArgs) async {
    if parsed.flags.contains("help") {
        print(hiveUsage())
        exit(0)
    }
    guard parsed.positional.isEmpty else { fail("serve: unexpected argument \(parsed.positional[0])") }
    let allowed = allowedKeys("serve")
    for key in parsed.options.keys where !allowed.contains(key) {
        fail("serve: unknown option --\(key)")
    }
    let workspace = resolveWorkspace(parsed.options["workspace"])
    let dataDirectory = resolveDataDirectory(parsed.options["data-dir"])
    let keychainService = parsed.options["keychain-service"] ?? "com.hiveharness.app"
    let mode = parseMode(parsed.options["mode"] ?? "chat")
    guard mode == .chat || mode == .sandbox else { fail("serve 仅支持 chat / sandbox") }
    let portRaw = parsed.options["port"] ?? "8787"
    guard let portInt = Int(portRaw), (0...65_535).contains(portInt) else { fail("--port 必须在 0...65535") }
    var token = (parsed.options["token"] ?? ProcessInfo.processInfo.environment["HIVE_SERVE_TOKEN"] ?? "")
        .trimmingCharacters(in: .whitespacesAndNewlines)
    if mode == .sandbox {
        guard !token.isEmpty else {
            fail("serve --mode sandbox 需要 --token 或环境变量 HIVE_SERVE_TOKEN(≥16 字符);这是受控工作区执行,不能无鉴权暴露。")
        }
    }
    if !token.isEmpty {
        guard token.count >= 16 else { fail("serve token 至少 16 字符") }
    } else {
        token = ""
    }
    let runner = HeadlessRunner(
        workspace: workspace,
        mode: mode,
        dataDirectory: dataDirectory,
        approvalHandler: nil,
        keychain: KeychainStore(service: keychainService)
    )
    let router = ServeRouter(
        mode: mode, token: token.isEmpty ? nil : token, workspace: workspace, runner: runner
    )
    let server = HeadlessHTTPServer(handler: { request in await router.handle(request) })
    do {
        let bound = try await server.start(port: UInt16(portInt))
        let authLine = mode == .sandbox
            ? "auth: bearer token required (from --token/HIVE_SERVE_TOKEN; not printed)"
            : (token.isEmpty ? "auth: none (read-only loopback)" : "auth: bearer token required")
        print("""
        hive serve listening on http://127.0.0.1:\(bound)
        mode: \(mode.title)
        workspace: \(workspace.path)
        \(authLine)
        endpoints: GET /health · POST /v1/run · POST /v1/run/stream
        """)
        fflush(stdout)
        while true {
            try await Task.sleep(nanoseconds: 3_600_000_000_000)
        }
    } catch {
        fail(error.localizedDescription, code: 1)
    }
}

func capsuleCommand(_ parsed: ParsedHiveArgs) {
    if parsed.flags.contains("help") {
        print(hiveUsage())
        exit(0)
    }
    let allowed = allowedKeys("capsule")
    for key in parsed.options.keys where !allowed.contains(key) {
        fail("capsule: unknown option --\(key)")
    }
    guard let sub = parsed.positional.first else {
        fail("capsule 需要子命令: export | import | preview | list")
    }
    let dataDirectory = resolveDataDirectory(parsed.options["data-dir"])
    let dshDir: URL? = parsed.options["dsh-dir"].map {
        URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL
    }
    let service = HandoffCapsuleService(dataDirectory: dataDirectory, dshDirectory: dshDir)
    let jsonFlag = parsed.flags.contains("json")
    switch sub {
    case "export":
        let workspace = resolveWorkspace(parsed.options["workspace"])
        guard let thread = parsed.options["thread"]?.trimmingCharacters(in: .whitespacesAndNewlines), !thread.isEmpty else {
            fail("capsule export 需要 --thread ID")
        }
        do {
            let result = try service.exportCapsule(
                workspace: workspace,
                threadID: thread,
                persona: parsed.options["persona"] ?? "assistant",
                goal: parsed.options["goal"],
                plan: parsed.multi["plan"]?.isEmpty == false ? parsed.multi["plan"] : nil,
                decisions: parsed.multi["decision"] ?? [],
                extraArtifacts: parsed.multi["artifact"] ?? [],
                writeDSHCopy: dshDir != nil
            )
            if jsonFlag {
                let object: [String: Any] = [
                    "type": "capsule_export",
                    "path": result.path,
                    "control_state_path": result.controlStatePath ?? "",
                    "dsh_path": result.dshPath ?? "",
                    "source_session": result.capsule.sourceSession,
                    "workspace": result.capsule.workspace,
                    "messages": result.capsule.messages.count,
                    "goal": result.capsule.goal,
                    "plan": result.capsule.plan,
                    "artifacts": result.capsule.artifacts,
                    "chars": result.markdown.count,
                ]
                if let text = jsonString(object, pretty: true) { writeStdout(text + "\n") }
            } else {
                writeStdout("capsule: \(result.path)\n")
                writeStdout("control state: \(result.controlStatePath ?? "(none)")\n")
                if let dsh = result.dshPath { writeStdout("DSH copy: \(dsh)\n") }
                writeStdout("messages: \(result.capsule.messages.count) · goal: \(result.capsule.goal.isEmpty ? "(none)" : result.capsule.goal) · artifacts: \(result.capsule.artifacts.count) · \(result.markdown.count) chars\n")
            }
            exit(0)
        } catch {
            fail(error.localizedDescription, code: 1)
        }
    case "import":
        guard parsed.positional.count >= 2 else { fail("capsule import 需要 <capsule.md>") }
        let path = URL(fileURLWithPath: (parsed.positional[1] as NSString).expandingTildeInPath).standardizedFileURL
        let workspace = resolveWorkspace(parsed.options["workspace"])
        do {
            let result = try service.importCapsule(
                path: path, workspace: workspace,
                persona: parsed.options["persona"] ?? "assistant",
                threadID: parsed.options["thread"]
            )
            if jsonFlag {
                let object: [String: Any] = [
                    "type": "capsule_import",
                    "thread_id": result.threadID,
                    "source_session": result.capsule.sourceSession,
                    "saved_path": result.savedPath,
                    "control_state_path": result.controlStatePath ?? "",
                    "messages": result.capsule.messages.count,
                    "prompt": result.prompt,
                ]
                if let text = jsonString(object, pretty: true) { writeStdout(text + "\n") }
            } else {
                writeStdout("imported capsule → HIVE thread: \(result.threadID)\n")
                writeStdout("saved: \(result.savedPath)\n")
                writeStdout("continue in HIVE App (select this thread) or: hive run --thread \(result.threadID) --workspace \(workspace.path) --message \"继续\"\n")
            }
            exit(0)
        } catch {
            fail(error.localizedDescription, code: 1)
        }
    case "preview":
        guard parsed.positional.count >= 2 else { fail("capsule preview 需要 <capsule.md>") }
        let path = URL(fileURLWithPath: (parsed.positional[1] as NSString).expandingTildeInPath).standardizedFileURL
        do {
            let text = try String(contentsOf: path, encoding: .utf8)
            let capsule = try HandoffCapsule.parse(text)
            if jsonFlag {
                let object: [String: Any] = [
                    "type": "capsule_preview",
                    "source_session": capsule.sourceSession,
                    "workspace": capsule.workspace,
                    "goal": capsule.goal,
                    "plan": capsule.plan,
                    "decisions": capsule.decisions,
                    "artifacts": capsule.artifacts,
                    "messages": capsule.messages.count,
                    "recent_tools": capsule.recentTools,
                    "markdown": capsule.render(),
                ]
                if let text = jsonString(object, pretty: true) { writeStdout(text + "\n") }
            } else {
                writeStdout(capsule.render() + "\n")
            }
            exit(0)
        } catch {
            fail(error.localizedDescription, code: 1)
        }
    case "list":
        let files = service.listCapsules()
        if jsonFlag {
            let object: [String: Any] = ["type": "capsule_list", "capsules": files.map(\.path)]
            if let text = jsonString(object, pretty: true) { writeStdout(text + "\n") }
        } else if files.isEmpty {
            writeStdout("还没有 Capsule。\n")
        } else {
            for file in files { writeStdout(file.path + "\n") }
        }
        exit(0)
    default:
        fail("未知 capsule 子命令: \(sub)")
    }
}

let parsedArguments = parseHiveArgs()
switch parsedArguments.command {
case "run":
    await runCommand(parsedArguments)
case "serve":
    await serveCommand(parsedArguments)
case "capsule":
    capsuleCommand(parsedArguments)
default:
    fail("未知命令: \(parsedArguments.command)\n\n\(hiveUsage())")
}
