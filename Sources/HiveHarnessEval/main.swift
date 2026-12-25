import Foundation
import HiveHarnessCore

func printUsage() {
    print("""
    HiveHarnessEval — private replay/eval lab + Eval 2.0 (N10b)

    Usage:
      HiveHarnessEval [options] <command> [args]

    Commands:
      capture <run-id> [name]         Capture a completed run as golden case
      capture-failure <run-id>        Promote a failed/interrupted run to regression case
      run                             Replay eval: match latest runs (no model calls)
      rerun [--workspace DIR]         Eval 2.0: rerun cases against real models (pass^k, A/B, judge)
      list                            List saved cases
      report                          Show latest saved reports
      help                            Show this help

    Options:
      --db PATH                       Run DB (default ~/Library/Application Support/HiveHarness/agent.db)
      --evals DIR                     Eval dir (default .../HiveHarness/evals)
      --limit N                       Max runs per persona for replay (default 500)
      --workspace PATH                Rerun workspace (REQUIRED for rerun; use a dedicated/temp workspace)
      --data-dir PATH                 Rerun config/DB/cost dir (default .../HiveHarness)
      --keychain-service NAME         Keychain service (default com.hiveharness.app)
      --mode chat|sandbox             Rerun mode (default sandbox; chat=read-only)
      --trials N                      Rerun trials per case per variant (1...10, default 1)
      --models A,B                    Rerun variants (default: ["default"]); e.g. deepseek-chat,ollama-flint
      --judge-model MODEL             Enable LLM judge (rubric on case); "default" = default agent model
      --gate-pass-rate R              CI gate: pass rate >= R (0...1)
      --gate-pass-power-k R           CI gate: pass^k >= R (0...1; rerun only)
      --json                          Print machine-readable JSON report

    Replay `run` exit code: 0 only when no failed/missing cases and any --gate-pass-rate passes.
    Rerun exit code: 0 only when every trial passes and any gates pass; missing/failing → 1.
    capture-failure creates a case with requireCompleted=true (same prompt/persona); duplicate source run replaced.
    Rerun runs sandbox by default (workspace writes + policy/Seatbelt commands; approval-gated tools denied);
    --mode chat is read-only. Use a disposable workspace: eval prompts may modify files.
    """)
}

struct AnyEncodable: Encodable {
    let value: Any
    init(_ value: Any) { self.value = value }
    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        if let dict = value as? [String: Any] {
            try container.encode(dict.mapValues(AnyEncodable.init))
        } else if let array = value as? [Any] {
            try container.encode(array.map(AnyEncodable.init))
        } else if let string = value as? String {
            try container.encode(string)
        } else if let int = value as? Int {
            try container.encode(int)
        } else if let double = value as? Double {
            try container.encode(double)
        } else if let bool = value as? Bool {
            try container.encode(bool)
        } else if let dict = value as? [String: AnyCodable] {
            try container.encode(dict.mapValues { AnyEncodable($0.value) })
        } else {
            try container.encodeNil()
        }
    }
}

func jsonEncoderISO() -> JSONEncoder {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    encoder.dateEncodingStrategy = .iso8601
    return encoder
}

let rawArguments = Array(CommandLine.arguments.dropFirst())
let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
var dbPath = appSupport.appendingPathComponent("HiveHarness/agent.db").path
var evalsDirectory = EvalLab.defaultDirectory
var limit = 500
var workspacePath: String?
var dataDirPath: String?
var keychainService = "com.hiveharness.app"
var rerunMode = "sandbox"
var trials = 1
var modelsOption: [String]?
var judgeModel: String?
var gatePassRate: Double?
var gatePassPowerK: Double?
var jsonOutput = false
var command = ""
var rest: [String] = []
var index = 0

func valueAfter(_ flag: String, _ index: inout Int) -> String? {
    guard index + 1 < rawArguments.count else {
        print("\(flag) 需要一个值")
        exit(2)
    }
    index += 2
    return rawArguments[index - 1]
}

while index < rawArguments.count {
    let arg = rawArguments[index]
    switch arg {
    case "--db":
        guard let value = valueAfter(arg, &index) else { exit(2) }
        dbPath = value
    case "--evals":
        guard let value = valueAfter(arg, &index) else { exit(2) }
        evalsDirectory = URL(fileURLWithPath: (value as NSString).expandingTildeInPath, isDirectory: true)
    case "--limit":
        guard let value = valueAfter(arg, &index), let parsed = Int(value) else { exit(2) }
        limit = max(1, parsed)
    case "--workspace":
        guard let value = valueAfter(arg, &index) else { exit(2) }
        workspacePath = (value as NSString).expandingTildeInPath
    case "--data-dir":
        guard let value = valueAfter(arg, &index) else { exit(2) }
        dataDirPath = (value as NSString).expandingTildeInPath
    case "--keychain-service":
        guard let value = valueAfter(arg, &index) else { exit(2) }
        keychainService = value
    case "--mode":
        guard let value = valueAfter(arg, &index) else { exit(2) }
        rerunMode = value.lowercased()
    case "--trials":
        guard let value = valueAfter(arg, &index), let parsed = Int(value), (1...10).contains(parsed) else {
            print("--trials 必须在 1...10")
            exit(2)
        }
        trials = parsed
    case "--models":
        guard let value = valueAfter(arg, &index) else { exit(2) }
        modelsOption = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !(modelsOption?.isEmpty ?? true) else {
            print("--models 需要逗号分隔的模型 id")
            exit(2)
        }
    case "--judge-model":
        guard let value = valueAfter(arg, &index) else { exit(2) }
        judgeModel = value
    case "--gate-pass-rate":
        guard let value = valueAfter(arg, &index), let parsed = Double(value), (0...1).contains(parsed) else {
            print("--gate-pass-rate 必须在 0...1")
            exit(2)
        }
        gatePassRate = parsed
    case "--gate-pass-power-k":
        guard let value = valueAfter(arg, &index), let parsed = Double(value), (0...1).contains(parsed) else {
            print("--gate-pass-power-k 必须在 0...1")
            exit(2)
        }
        gatePassPowerK = parsed
    case "--json":
        jsonOutput = true
        index += 1
    case "--help", "-h":
        printUsage()
        exit(0)
    default:
        if arg.hasPrefix("--") {
            print("未知选项: \(arg)")
            exit(2)
        }
        if command.isEmpty {
            command = arg
        } else {
            rest.append(arg)
        }
        index += 1
    }
}

if command == "help" || command == "--help" || command.isEmpty {
    printUsage()
    exit(0)
}

let lab = EvalLab(directory: evalsDirectory)
@MainActor func openStore() throws -> SQLiteStore {
    try SQLiteStore(path: dbPath)
}

func jsonText<T: Encodable>(_ value: T) -> String {
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    encoder.dateEncodingStrategy = .iso8601
    guard let data = try? encoder.encode(value), let text = String(data: data, encoding: .utf8) else { return "{}" }
    return text
}

@MainActor func requireWorkspace() -> URL {
    guard let workspacePath else {
        print("rerun 需要显式 --workspace DIR(建议使用临时/专用工作区,评测提示词可能写文件)")
        exit(2)
    }
    let url = URL(fileURLWithPath: workspacePath, isDirectory: true).standardizedFileURL
    var isDir: ObjCBool = false
    guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
        print("工作区不存在或不是目录: \(url.path)")
        exit(2)
    }
    return url
}

@MainActor func resolvedDataDir() -> URL {
    if let dataDirPath {
        return URL(fileURLWithPath: dataDirPath, isDirectory: true).standardizedFileURL
    }
    return HeadlessRunner.defaultDataDirectory()
}



switch command {
case "capture":
    guard let runID = rest.first else {
        print("capture 需要 run-id")
        exit(2)
    }
    do {
        let store = try openStore()
        guard let run = try store.loadRun(id: runID) else {
            print("找不到运行: \(runID)")
            exit(2)
        }
        let name = rest.dropFirst().joined(separator: " ")
        let evalCase = try lab.capture(run: run, name: name.isEmpty ? nil : name)
        print("captured: \(evalCase.id) — \(evalCase.name)")
        print("prompt: \(evalCase.prompt.prefix(120))")
        print("requiredTools: \(evalCase.expectations.requiredTools.joined(separator: ", "))")
    } catch {
        print("capture 失败: \(error.localizedDescription)")
        exit(1)
    }

case "capture-failure":
    guard let runID = rest.first else {
        print("capture-failure 需要 run-id")
        exit(2)
    }
    do {
        let store = try openStore()
        guard let run = try store.loadRun(id: runID) else {
            print("找不到运行: \(runID)")
            exit(2)
        }
        let evalCase = try lab.captureFailure(run: run)
        print("regression captured: \(evalCase.id) — \(evalCase.name)")
        print("prompt: \(evalCase.prompt.prefix(120))")
    } catch {
        print("capture-failure 失败: \(error.localizedDescription)")
        exit(1)
    }

case "list":
    do {
        let cases = try lab.loadCases()
        if cases.isEmpty {
            print("还没有评测 case。先 capture 一个已完成运行。")
        }
        for c in cases {
            print("\(c.id.prefix(8))  \(c.persona)  \(c.name)")
            print("          tools: \(c.expectations.requiredTools.joined(separator: ", "))\(c.judgeRubric == nil ? "" : "  [judge]")")
        }
    } catch {
        print("读取 case 失败: \(error.localizedDescription)")
        exit(1)
    }

case "run":
    do {
        let cases = try lab.loadCases()
        guard !cases.isEmpty else {
            print("没有评测 case。先执行 capture <run-id>。")
            exit(2)
        }
        let store = try openStore()
        let personas = Array(Set(cases.map(\.persona))).sorted()
        var runs: [RunRecord] = []
        for persona in personas {
            runs.append(contentsOf: try store.listRuns(persona: persona, limit: limit))
        }
        let report = try lab.evaluate(runs: runs)
        var gateFailures: [String] = []
        let passRate = report.caseCount > 0 ? Double(report.passedCount) / Double(report.caseCount) : 0
        if let gate = gatePassRate, passRate < gate {
            gateFailures.append(String(format: "pass rate %.3f 低于门禁 %.3f", passRate, gate))
        }
        if gatePassPowerK != nil {
            gateFailures.append("replay 无 trials,无法计算 pass^k;请使用 rerun --trials/--gate-pass-power-k")
        }
        if jsonOutput {
            let object: [String: Any] = [
                "type": "replay_report",
                "summary": report.summary,
                "pass_rate": passRate,
                "gate_failures": gateFailures,
                "report": (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(report))) ?? [:],
            ]
            print(jsonText(AnyEncodable(object)))
        } else {
            print("HIVE eval report: \(report.summary)")
            for result in report.results {
                let mark = result.passed ? "PASS" : (result.runID == nil ? "MISSING" : "FAIL")
                let tools = result.metrics?.toolNames.joined(separator: ",") ?? "-"
                let tokens = result.metrics?.totalTokens ?? 0
                print("[\(mark)] \(result.caseName)  run=\(result.runID ?? "-")  tools=\(tools)  tokens=\(tokens)")
                for failure in result.failures {
                    print("         - \(failure)")
                }
            }
            for failure in gateFailures { print("GATE FAIL: \(failure)") }
        }
        exit(report.failedCount == 0 && report.missingCount == 0 && gateFailures.isEmpty ? 0 : 1)
    } catch {
        print("评测失败: \(error.localizedDescription)")
        exit(1)
    }

case "rerun":
    do {
        let workspace = requireWorkspace()
        let mode: HeadlessMode
        switch rerunMode {
        case "chat", "readonly", "read-only": mode = .chat
        case "sandbox", "safe": mode = .sandbox
        default:
            print("rerun --mode 仅支持 chat / sandbox")
            exit(2)
        }
        let cases = try lab.loadCases()
        guard !cases.isEmpty else {
            print("没有评测 case。先执行 capture <run-id> 或 capture-failure <run-id>。")
            exit(2)
        }
        let dataDir = resolvedDataDir()
        let variants = modelsOption ?? ["default"]
        let service = keychainService
        let makeRunner: @Sendable (String?, HeadlessMode) -> HeadlessRunner = { override, runMode in
            HeadlessRunner(
                workspace: workspace, mode: runMode, dataDirectory: dataDir,
                approvalHandler: nil, keychain: KeychainStore(service: service), modelOverride: override
            )
        }
        let judge: (any EvalJudging)?
        if let judgeModel {
            let judgeRunner = makeRunner(judgeModel == "default" ? nil : judgeModel, .chat)
            judge = HeadlessJudge(runner: judgeRunner, model: judgeModel)
        } else {
            judge = nil
        }
        let runner = EvalRunner(lab: lab)
        let executor: EvalRunner.Executor = { evalCase, variant, trial in
            let variantRunner = makeRunner(variant == "default" ? nil : variant, mode)
            let shortID = String(evalCase.id.prefix(8)).lowercased()
            let thread = "eval-\(shortID)-\(variant)-\(trial)-\(UUID().uuidString.prefix(6))".replacingOccurrences(of: " ", with: "-")
            let outcome = try await variantRunner.run(
                message: evalCase.prompt,
                persona: evalCase.persona,
                threadID: thread
            )
            guard let runID = outcome.runID else { throw HeadlessError.noResult }
            let store = try SQLiteStore(path: dataDir.appendingPathComponent("agent.db").path)
            guard let run = try store.loadRun(id: runID) else { throw HeadlessError.noResult }
            return run
        }
        let report = await runner.runSuite(
            cases: cases, k: trials, variants: variants, judge: judge, executor: executor
        )
        try? lab.saveSuiteReport(report)
        let gateFailures = report.gateFailures(minPassRate: gatePassRate, minPassPowerK: gatePassPowerK)
        let allPassed = report.overallSuccesses == report.overallTrials
        if jsonOutput {
            let object: [String: Any] = [
                "type": "suite_report",
                "summary": report.summary,
                "all_passed": allPassed,
                "gate_failures": gateFailures,
                "report": (try? JSONSerialization.jsonObject(with: jsonEncoderISO().encode(report))) ?? [:],
            ]
            print(jsonText(AnyEncodable(object)))
        } else {
            print("HIVE eval 2.0: \(report.summary)")
            print("cases: \(report.caseSummaries.count) · variants: \(report.variants.map(\.variant).joined(separator: ", ")) · k=\(report.k)")
            for item in report.caseSummaries {
                print(String(format: "[case] %@  %d/%d  pass@%d=%.1f%%  pass^%d=%.1f%%  $%.4f", item.caseName, item.successes, item.trials, report.k, item.passAtK * 100, report.k, item.passPowerK * 100, item.costUSD))
            }
            for item in report.variants {
                print(String(format: "[variant] %@  %d/%d  pass-rate=%.1f%%  pass@%d=%.1f%%  pass^%d=%.1f%%  $%.4f  avg=%dms", item.variant, item.successes, item.trials, item.passRate * 100, report.k, item.passAtK * 100, report.k, item.passPowerK * 100, item.costUSD, item.avgDurationMs))
            }
            if let h2h = report.headToHead {
                print(String(format: "[A/B] %@ %.1f%% vs %@ %.1f%%  wins %d:%d ties %d → %@", h2h.variantA, h2h.aPassRate * 100, h2h.variantB, h2h.bPassRate * 100, h2h.aWins, h2h.bWins, h2h.ties, h2h.winner))
            }
            for trial in report.trials where !trial.passed {
                print("[FAIL] \(trial.caseName) / \(trial.variant) / trial \(trial.trialIndex) run=\(trial.runID ?? "-")")
                for failure in trial.failures { print("       - \(failure)") }
            }
            for failure in gateFailures { print("GATE FAIL: \(failure)") }
            print("suite report: \(evalsDirectory.appendingPathComponent("suite-report.json").path)")
        }
        exit(allPassed && gateFailures.isEmpty ? 0 : 1)
    } catch {
        print("rerun 失败: \(error.localizedDescription)")
        exit(1)
    }

case "report":
    do {
        let replay = lab.latestReport()
        let suite = lab.latestSuiteReport()
        if replay == nil && suite == nil {
            print("还没有评测报告。")
            exit(2)
        }
        if jsonOutput {
            var object: [String: Any] = ["type": "reports"]
            if let replay { object["replay"] = (try? JSONSerialization.jsonObject(with: JSONEncoder().encode(replay))) ?? [:] }
            if let suite { object["suite"] = (try? JSONSerialization.jsonObject(with: jsonEncoderISO().encode(suite))) ?? [:] }
            print(jsonText(AnyEncodable(object)))
        } else {
            if let replay {
                print("HIVE replay report: \(replay.summary) (\(replay.generatedAt))")
                for result in replay.results {
                    print("[\(result.passed ? "PASS" : "FAIL")] \(result.caseName) run=\(result.runID ?? "-")")
                    for failure in result.failures { print("  - \(failure)") }
                }
            }
            if let suite {
                print("HIVE eval 2.0: \(suite.summary)")
                for item in suite.caseSummaries {
                    print("  [case] \(item.caseName) \(item.successes)/\(item.trials) pass@\(suite.k)=\(String(format: "%.1f", item.passAtK * 100))% pass^\(suite.k)=\(String(format: "%.1f", item.passPowerK * 100))%")
                }
                if let h2h = suite.headToHead {
                    print("  [A/B] \(h2h.variantA) vs \(h2h.variantB) → \(h2h.winner) (wins \(h2h.aWins):\(h2h.bWins), ties \(h2h.ties))")
                }
            }
        }
        exit(0)
    } catch {
        print("读取报告失败: \(error.localizedDescription)")
        exit(1)
    }

default:
    print("未知命令: \(command)")
    printUsage()
    exit(2)
}
