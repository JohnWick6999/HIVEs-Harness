import Darwin
import Foundation
import HiveHarnessCore

let hiveVersion = "0.1.0-beta.1"

func hiveUsage() -> String {
    """
    hive — HiveHarness headless CLI / local bridge (N9)

    Usage:
      hive run     [options]      Run one Agent turn headlessly (sandbox by default)
      hive serve   [options]      Start loopback HTTP bridge (chat read-only by default)
      hive capsule export|import|preview|list [options]   Handoff Capsule / DSH interchange
      hive supplychain audit|stamp|verify|trust|quarantine|restore|list-quarantine [options]
      hive team run|list|review|merge [options]          N12 worktree 并行 Agent 团队
      hive trace export|list [options]                   OBS-1 运行 trace → OTLP JSON / JSONL
      hive cost report|gate [options]                    OBS-1 成本报表 / CI 门禁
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

    Supply chain options (N11b):
      audit [--skills DIR] [--plugins DIR] [--data-dir PATH] [--strict] [--json]
      stamp <dir> --kind skill|plugin [--source NAME] [--sign] [--data-dir PATH] [--keychain-service NAME] [--json]
      verify <dir> --kind skill|plugin [--data-dir PATH] [--json]
      trust --public-key BASE64 [--data-dir PATH] [--json]
      quarantine <dir> [--kind skill|plugin] [--reason TEXT] [--data-dir PATH] [--json]
      restore <quarantine-id> [--force] [--data-dir PATH] [--json]
      list-quarantine [--data-dir PATH] [--json]
      stamp writes .hive-supplychain.json (hashes + permission manifest); --sign uses Ed25519 key in Keychain
      and trusts its public key locally. HIVE only executes declarative skills/MCP; not hooks/commands/TS code.

    Team options (N12, worktree parallel agents):
      run --workspace DIR --task "Title: prompt" [--task ...] [--concurrency 2..4] [--budget USD]
          [--model ID] [--data-dir PATH] [--keychain-service NAME] [--json]
      list [--data-dir PATH] [--json]
      review <team-id> [--data-dir PATH] [--json]
      merge <team-id> <task-id> [--strategy abort|prefer-branch|prefer-base] [--data-dir PATH] [--json]
      run creates one git worktree+branch per task, runs sandbox agents (no approval; external tools denied),
      auto-commits each worktree; does NOT auto-merge. review is read-only; merge requires clean base branch.
      pause/resume/cancel are available through TeamCoordinator API (tests); CLI run is one-shot.

    Observability / CI options (OBS-1):
      trace list [--persona assistant] [--limit 20] [--data-dir PATH] [--json]
      trace export (--run RUN_ID | --thread THREAD_ID) [--persona assistant]
                   [--format otlp|jsonl] [--out PATH] [--data-dir PATH] [--json]
      cost report [--period daily|monthly|total] [--data-dir PATH] [--json]
      cost gate [--period daily|monthly|total] [--max-spent-usd USD]
                [--max-single-run-usd USD] [--max-unpriced N] [--data-dir PATH] [--json]
      trace export reads RunRecord + cost ledger; no network export (write file and ship to your collector).
      cost gate exit 0 only if all specified thresholds pass; period defaults to config cost.period / daily.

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
        if arg == "--json" || arg == "--jsonl" || arg == "--strict" || arg == "--sign" || arg == "--force" {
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
    case "supplychain":
        return ["skills", "plugins", "kind", "reason", "source", "data-dir", "keychain-service", "public-key"]
    case "team":
        return ["workspace", "task", "concurrency", "budget", "model", "data-dir", "keychain-service", "strategy"]
    case "trace":
        return ["run", "thread", "persona", "format", "out", "data-dir", "limit"]
    case "cost":
        return ["data-dir", "period", "max-spent-usd", "max-single-run-usd", "max-unpriced"]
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

func supplyChainCommand(_ parsed: ParsedHiveArgs) {
    if parsed.flags.contains("help") { print(hiveUsage()); exit(0) }
    let allowed = allowedKeys("supplychain")
    for key in parsed.options.keys where !allowed.contains(key) {
        fail("supplychain: unknown option --\(key)")
    }
    guard let sub = parsed.positional.first else {
        fail("supplychain 需要子命令: audit | stamp | verify | trust | quarantine | restore | list-quarantine")
    }
    let dataDirectory = resolveDataDirectory(parsed.options["data-dir"])
    let service = SupplyChainService(dataDirectory: dataDirectory)
    let jsonFlag = parsed.flags.contains("json")
    let keychainService = parsed.options["keychain-service"] ?? "com.hiveharness.app"
    func requireKind() -> SupplyChainKind {
        guard let raw = parsed.options["kind"]?.lowercased(), let kind = SupplyChainKind(rawValue: raw) else {
            fail("需要 --kind skill|plugin")
        }
        return kind
    }
    func requireDir(_ index: Int, _ label: String) -> URL {
        guard parsed.positional.count > index else { fail("\(sub) 需要 \(label)") }
        let path = (parsed.positional[index] as NSString).expandingTildeInPath
        let url = URL(fileURLWithPath: path, isDirectory: true).standardizedFileURL
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
            fail("目录不存在: \(url.path)", code: 1)
        }
        return url
    }
    func printJSON(_ object: [String: Any]) {
        if let text = jsonString(object, pretty: true) { writeStdout(text + "\n") }
    }
    switch sub {
    case "audit":
        let skills = parsed.options["skills"].map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL }
        let plugins = parsed.options["plugins"].map { URL(fileURLWithPath: ($0 as NSString).expandingTildeInPath, isDirectory: true).standardizedFileURL }
        guard skills != nil || plugins != nil else { fail("audit 需要 --skills DIR 和/或 --plugins DIR") }
        let report = service.audit(skillsDirectory: skills, pluginsDirectory: plugins)
        let strict = parsed.flags.contains("strict")
        if jsonFlag {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            if let data = try? encoder.encode(report), let text = String(data: data, encoding: .utf8) {
                writeStdout(text + "\n")
            }
        } else {
            writeStdout("供应链审计: \(report.summary)\n")
            for item in report.items {
                var marks: [String] = [item.kind.rawValue, item.status.rawValue, "risk=\(item.risk)"]
                if let key = item.signatureKeyID { marks.append("key=\(key)") }
                writeStdout("[\(item.name) v\(item.version)] \(marks.joined(separator: " · "))  \(item.directory)\n")
                for note in item.permissions.notes { writeStdout("    · \(note)\n") }
                for issue in item.issues { writeStdout("    ! \(issue)\n") }
            }
        }
        let failed = report.tamperedCount > 0 || (strict && (report.untrustedCount > 0 || report.unsignedCount > 0 || report.unstampedCount > 0 || report.highRiskCount > 0))
        exit(failed ? 1 : 0)
    case "stamp":
        let dir = requireDir(1, "dir")
        let kind = requireKind()
        do {
            let signer: SupplyChainSigner? = parsed.flags.contains("sign") ? try SupplyChainSigner.loadOrCreate(keychain: KeychainStore(service: keychainService)) : nil
            let manifest = try service.stamp(directory: dir, kind: kind, source: parsed.options["source"], signer: signer, trustSelf: true)
            if jsonFlag {
                let obj: [String: Any] = [
                    "type": "supplychain_stamp", "id": manifest.id, "kind": manifest.kind.rawValue,
                    "content_hash": manifest.contentHash, "files": manifest.files.count,
                    "risk": manifest.permissions.risk, "signed": manifest.signature != nil,
                    "key_id": manifest.signature?.keyID ?? "",
                ]
                printJSON(obj)
            } else {
                writeStdout("stamped \(manifest.id) · \(manifest.kind.rawValue) · \(manifest.files.count) files · risk=\(manifest.permissions.risk) · signed=\(manifest.signature != nil ? "yes" : "no")\n")
                writeStdout("content hash: \(manifest.contentHash)\n")
                if let sig = manifest.signature { writeStdout("signature key: \(sig.keyID) (trusted locally)\n") }
            }
            exit(0)
        } catch { fail(error.localizedDescription, code: 1) }
    case "verify":
        let dir = requireDir(1, "dir")
        let kind = requireKind()
        let item = service.verify(directory: dir, kind: kind)
        if jsonFlag {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(item), let text = String(data: data, encoding: .utf8) { writeStdout(text + "\n") }
        } else {
            writeStdout("verify: \(item.status.rawValue) · risk=\(item.risk) · hash \(item.contentHash.prefix(12))… · \(item.fileCount) files\n")
            for issue in item.issues { writeStdout("  - \(issue)\n") }
        }
        exit(item.status == .valid ? 0 : 1)
    case "trust":
        guard let publicKey = parsed.options["public-key"], !publicKey.isEmpty else { fail("trust 需要 --public-key BASE64") }
        do {
            let id = try service.trustStore.trust(publicKeyBase64: publicKey)
            if jsonFlag { printJSON(["type": "supplychain_trust", "key_id": id]) } else { writeStdout("trusted key: \(id)\n") }
            exit(0)
        } catch { fail(error.localizedDescription, code: 1) }
    case "quarantine":
        let dir = requireDir(1, "dir")
        let kind = parsed.options["kind"].flatMap { SupplyChainKind(rawValue: $0.lowercased()) }
        do {
            let record = try service.quarantine(directory: dir, reason: parsed.options["reason"] ?? "manual", kind: kind)
            if jsonFlag {
                printJSON(["type": "supplychain_quarantine", "id": record.id, "name": record.name, "original_path": record.originalPath, "quarantined_path": record.quarantinedPath, "reason": record.reason])
            } else {
                writeStdout("quarantined: \(record.id)\n  from: \(record.originalPath)\n  to:   \(record.quarantinedPath)\n")
            }
            exit(0)
        } catch { fail(error.localizedDescription, code: 1) }
    case "restore":
        guard parsed.positional.count >= 2 else { fail("restore 需要 <quarantine-id>") }
        do {
            let url = try service.restoreQuarantine(recordID: parsed.positional[1], force: parsed.flags.contains("force"))
            if jsonFlag { printJSON(["type": "supplychain_restore", "restored_path": url.path]) } else { writeStdout("restored → \(url.path)\n") }
            exit(0)
        } catch { fail(error.localizedDescription, code: 1) }
    case "list-quarantine":
        let records = service.quarantineRecords()
        if jsonFlag {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            encoder.dateEncodingStrategy = .iso8601
            if let data = try? encoder.encode(records), let text = String(data: data, encoding: .utf8) { writeStdout(text + "\n") }
        } else if records.isEmpty {
            writeStdout("隔离区为空。\n")
        } else {
            for r in records { writeStdout("\(r.id) · \(r.name) · \(r.reason) · \(r.quarantinedPath)\n") }
        }
        exit(0)
    default:
        fail("未知 supplychain 子命令: \(sub)")
    }
}

func teamCommand(_ parsed: ParsedHiveArgs) async {
    if parsed.flags.contains("help") { print(hiveUsage()); exit(0) }
    let allowed = allowedKeys("team")
    for key in parsed.options.keys where !allowed.contains(key) { fail("team: unknown option --\(key)") }
    guard let sub = parsed.positional.first else { fail("team 需要子命令: run | list | review | merge") }
    let dataDir = resolveDataDirectory(parsed.options["data-dir"])
    let coordinator = TeamCoordinator(dataDirectory: dataDir)
    let jsonFlag = parsed.flags.contains("json")
    func sessionJSON(_ session: TeamSession) -> [String: Any] {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        var object = (try? JSONSerialization.jsonObject(with: encoder.encode(session))) as? [String: Any] ?? [:]
        object["summary"] = session.summary
        object["completedCount"] = session.completedCount
        object["failedCount"] = session.failedCount
        object["queuedCount"] = session.queuedCount
        object["runningCount"] = session.runningCount
        object["skippedCount"] = session.skippedCount
        return object
    }
    switch sub {
    case "run":
        let ws = resolveWorkspace(parsed.options["workspace"])
        let rawTasks = parsed.multi["task"] ?? []
        guard !rawTasks.isEmpty else { fail("team run 需要至少一个 --task \"Title: prompt\"") }
        let inputs: [TeamTaskInput] = rawTasks.enumerated().map { index, raw in
            if let colon = raw.firstIndex(of: ":") {
                let title = String(raw[..<colon]).trimmingCharacters(in: .whitespacesAndNewlines)
                let prompt = String(raw[raw.index(after: colon)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !prompt.isEmpty { return TeamTaskInput(title: title.isEmpty ? "task-\(index + 1)" : title, prompt: prompt) }
            }
            return TeamTaskInput(title: "task-\(index + 1)", prompt: raw)
        }
        let concurrency = Int(parsed.options["concurrency"] ?? "2") ?? 2
        guard (1...4).contains(concurrency) else { fail("--concurrency 必须在 1...4(团队推荐 2...4)") }
        var budget: Double?
        if let raw = parsed.options["budget"] {
            guard let value = Double(raw), value >= 0 else { fail("--budget 必须是 >=0 的 USD 数字") }
            budget = value
        }
        do {
            let session = try await coordinator.prepare(
                workspace: ws, tasks: inputs, maxConcurrency: concurrency,
                budgetUSD: budget
            )
            let executor = TeamCoordinator.makeProductionExecutor(
                dataDirectory: dataDir,
                keychainService: parsed.options["keychain-service"] ?? "com.hiveharness.app",
                modelOverride: parsed.options["model"]
            )
            let finished = await coordinator.run(teamID: session.id, executor: executor)
            if jsonFlag {
                if let text = jsonString(sessionJSON(finished), pretty: true) { writeStdout(text + "\n") }
            } else {
                writeStdout("Team: \(finished.summary)\n")
                for task in finished.tasks {
                    writeStdout("- \(task.agentID) [\(task.status.rawValue)] \(task.title) branch=\(task.branch) commit=\(task.commitHash?.prefix(8) ?? "-")\n")
                    if let error = task.error { writeStdout("    ! \(error)\n") }
                }
                writeStdout("next: hive team review \(finished.id) · hive team merge \(finished.id) <task-id>\n")
            }
            exit(finished.status == .completed && finished.failedCount == 0 ? 0 : 1)
        } catch {
            fail(error.localizedDescription, code: 1)
        }
    case "list":
        let sessions = await coordinator.list()
        if jsonFlag {
            if let text = jsonString(["sessions": sessions.map(sessionJSON)], pretty: true) { writeStdout(text + "\n") }
        } else if sessions.isEmpty {
            writeStdout("还没有团队会话。\n")
        } else {
            for session in sessions { writeStdout(session.summary + " · \(session.workspace)\n") }
        }
        exit(0)
    case "review":
        guard parsed.positional.count >= 2 else { fail("team review 需要 <team-id>") }
        guard let session = await coordinator.session(teamID: parsed.positional[1]) else {
            fail("找不到团队会话: \(parsed.positional[1])", code: 1)
        }
        let reviews = TeamMergeService(workspace: URL(fileURLWithPath: session.workspace)).review(team: session)
        if jsonFlag {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(reviews), let text = String(data: data, encoding: .utf8) { writeStdout(text + "\n") }
        } else {
            for review in reviews {
                writeStdout("[\(review.agentID)] \(review.title) · branch \(review.branch) · ahead \(review.aheadCommits) · files: \(review.changedFiles.joined(separator: ", ")) · conflicts: \(review.hasConflicts ? review.conflictFiles.joined(separator: ", ") : "none")")
                writeStdout("\n")
            }
        }
        exit(0)
    case "merge":
        guard parsed.positional.count >= 3 else { fail("team merge 需要 <team-id> <task-id>") }
        guard let session = await coordinator.session(teamID: parsed.positional[1]) else {
            fail("找不到团队会话: \(parsed.positional[1])", code: 1)
        }
        let strategyRaw = (parsed.options["strategy"] ?? "abort").lowercased()
        let strategy: TeamMergeStrategy
        switch strategyRaw {
        case "abort": strategy = .abort
        case "prefer-branch", "preferbranch", "theirs": strategy = .preferBranch
        case "prefer-base", "preferbase", "ours": strategy = .preferBase
        default: fail("--strategy 仅支持 abort | prefer-branch | prefer-base")
        }
        let result = TeamMergeService(workspace: URL(fileURLWithPath: session.workspace))
            .merge(team: session, taskID: parsed.positional[2], strategy: strategy)
        if jsonFlag {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            if let data = try? encoder.encode(result), let text = String(data: data, encoding: .utf8) { writeStdout(text + "\n") }
        } else {
            writeStdout("merge: \(result.status) · \(result.message)\n")
            if !result.conflictFiles.isEmpty { writeStdout("conflicts: \(result.conflictFiles.joined(separator: ", "))\n") }
        }
        exit(result.status == "merged" || result.status == "noChanges" ? 0 : 1)
    default:
        fail("未知 team 子命令: \(sub)")
    }
}

func observabilityCommand(_ parsed: ParsedHiveArgs) -> Bool {
    let dataDir = resolveDataDirectory(parsed.options["data-dir"])
    let jsonFlag = parsed.flags.contains("json")
    func jsonOut(_ object: [String: Any]) {
        if let text = jsonString(object, pretty: true) { writeStdout(text + "\n") }
    }
    func encodeISO<T: Encodable>(_ value: T) -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(value), let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }
    switch parsed.command {
    case "trace":
        guard let sub = parsed.positional.first else { fail("trace 需要子命令: export | list") }
        let store: SQLiteStore
        do { store = try SQLiteStore(path: dataDir.appendingPathComponent("agent.db").path) } catch { fail(error.localizedDescription, code: 1) }
        switch sub {
        case "list":
            let persona = parsed.options["persona"] ?? "assistant"
            let limit = max(1, Int(parsed.options["limit"] ?? "20") ?? 20)
            do {
                let runs = try store.listRuns(persona: persona, limit: limit)
                if jsonFlag {
                    let encoder = JSONEncoder()
                    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                    encoder.dateEncodingStrategy = .iso8601
                    if let data = try? encoder.encode(runs), let text = String(data: data, encoding: .utf8) { writeStdout(text + "\n") }
                } else {
                    for run in runs {
                        writeStdout("\(run.id) · \(run.status.rawValue) · \(run.model) · \(run.persona) · \(run.startedAt.formatted(date: .numeric, time: .standard))\n")
                    }
                }
                exit(0)
            } catch { fail(error.localizedDescription, code: 1) }
        case "export":
            let runID = parsed.options["run"]
            var run: RunRecord?
            do {
                if let runID {
                    run = try store.loadRun(id: runID)
                } else if let thread = parsed.options["thread"], !thread.isEmpty {
                    let persona = parsed.options["persona"] ?? "assistant"
                    run = try store.listRuns(threadID: thread, persona: persona, limit: 1).first
                }
            } catch { fail(error.localizedDescription, code: 1) }
            guard let run else { fail("找不到运行;请提供 --run RUN_ID 或 --thread THREAD_ID") }
            let costs = CostLedger(directory: dataDir.appendingPathComponent("costs", isDirectory: true)).loadRecords().filter { $0.runID == run.id }
            let format = (parsed.options["format"] ?? "otlp").lowercased()
            let content: String
            switch format {
            case "otlp", "otlp-json", "json":
                guard let text = RunTraceExporter.otlpJSONString(runs: [run], costs: costs) else { fail("trace 生成失败", code: 1) }
                content = text + "\n"
            case "jsonl", "ndjson":
                content = RunTraceExporter.jsonl(run: run, costs: costs)
            default:
                fail("--format 仅支持 otlp | jsonl")
            }
            if let rawOut = parsed.options["out"], !rawOut.isEmpty {
                let out = URL(fileURLWithPath: (rawOut as NSString).expandingTildeInPath).standardizedFileURL
                do {
                    try FileManager.default.createDirectory(at: out.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try content.write(to: out, atomically: true, encoding: .utf8)
                } catch { fail("写入失败: \(error.localizedDescription)", code: 1) }
                if jsonFlag {
                    let object: [String: Any] = [
                        "type": "trace_export", "run_id": run.id, "trace_id": RunTraceExporter.traceID(runID: run.id),
                        "format": format, "out": out.path, "chars": content.count,
                        "spans": RunTraceExporter.spanCount(run: run),
                    ]
                    jsonOut(object)
                } else {
                    writeStdout("trace: \(out.path) · run \(run.id) · format \(format) · \(content.count) chars\n")
                }
            } else {
                writeStdout(content)
            }
            exit(0)
        default:
            fail("未知 trace 子命令: \(sub)")
        }
    case "cost":
        guard let sub = parsed.positional.first else { fail("cost 需要子命令: report | gate") }
        let config = ConfigStore(fileURL: dataDir.appendingPathComponent("config.json")).load().normalized()
        var period = parsed.options["period"] ?? config.cost.period
        if !CostGovernor.periods.contains(period) { fail("--period 仅支持 daily | monthly | total") }
        var costConfig = config.cost
        costConfig.period = period
        let governor = CostGovernor(configuration: costConfig, ledgerDirectory: dataDir.appendingPathComponent("costs", isDirectory: true))
        let records = governor.periodRecords(now: Date())
        switch sub {
        case "report":
            let report = governor.report(now: Date())
            if jsonFlag {
                writeStdout(encodeISO(report) + "\n")
            } else {
                writeStdout("成本报表(\(report.periodLabel)): \(report.summary)\n")
                for item in report.byModel {
                    writeStdout(String(format: "  [%@] %d runs · %d tokens · $%.4f%@", item.model, item.runs, item.promptTokens + item.completionTokens, item.costUSD, item.unpricedRuns > 0 ? " · unpriced \(item.unpricedRuns)" : "") + "\n")
                }
                writeStdout("ledger: \(governor.ledger.fileURL.path)\n")
            }
            exit(0)
        case "gate":
            func parseOpt(_ key: String) -> Double? {
                guard let raw = parsed.options[key] else { return nil }
                guard let value = Double(raw), value >= 0 else { fail("--\(key) 需要 >=0 的数字") }
                return value
            }
            var policy = CostGatePolicy()
            policy.maxSpentUSD = parseOpt("max-spent-usd")
            policy.maxSingleRunUSD = parseOpt("max-single-run-usd")
            if let raw = parsed.options["max-unpriced"] {
                guard let value = Int(raw), value >= 0 else { fail("--max-unpriced 需要 >=0 整数") }
                policy.maxUnpricedRuns = value
            }
            if policy.maxSpentUSD == nil && policy.maxSingleRunUSD == nil && policy.maxUnpricedRuns == nil {
                fail("cost gate 需要至少一个门禁: --max-spent-usd / --max-single-run-usd / --max-unpriced")
            }
            let result = CostGate.evaluate(records: records, policy: policy)
            if jsonFlag {
                let encoder = JSONEncoder()
                encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
                if let data = try? encoder.encode(result), let text = String(data: data, encoding: .utf8) { writeStdout(text + "\n") }
            } else {
                writeStdout("cost gate: \(result.passed ? "PASS" : "FAIL") · \(result.checkedRuns) runs · spent $\(String(format: "%.4f", result.spentUSD)) · max-run $\(String(format: "%.4f", result.maxSingleRunUSD)) · unpriced \(result.unpricedRuns)\n")
                for failure in result.failures { writeStdout("  - \(failure)\n") }
            }
            exit(result.passed ? 0 : 1)
        default:
            fail("未知 cost 子命令: \(sub)")
        }
    default:
        return false
    }
    return true
}

let parsedArguments = parseHiveArgs()
switch parsedArguments.command {
case "run":
    await runCommand(parsedArguments)
case "serve":
    await serveCommand(parsedArguments)
case "capsule":
    capsuleCommand(parsedArguments)
case "supplychain":
    supplyChainCommand(parsedArguments)
case "team":
    await teamCommand(parsedArguments)
case "trace", "cost":
    _ = observabilityCommand(parsedArguments)
default:
    fail("未知命令: \(parsedArguments.command)\n\n\(hiveUsage())")
}
