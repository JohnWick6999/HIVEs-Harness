import Foundation
import HiveHarnessCore

func printUsage() {
    print("""
    HiveHarnessEval — private replay/eval lab (offline, no model calls)

    Usage:
      HiveHarnessEval [--db PATH] [--evals DIR] [--limit N] <command>

    Commands:
      capture <run-id> [name]   Capture a completed run as a golden eval case
      run                       Evaluate latest matching runs against all cases
      list                      List saved cases
      report                    Show the latest saved report
      help                      Show this help

    Default DB:    ~/Library/Application Support/HiveHarness/agent.db
    Default evals: ~/Library/Application Support/HiveHarness/evals
    """)
}

let rawArguments = Array(CommandLine.arguments.dropFirst())
var dbPath = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
    .appendingPathComponent("HiveHarness/agent.db").path
var evalsDirectory = EvalLab.defaultDirectory
var limit = 500
var command = ""
var rest: [String] = []
var index = 0
while index < rawArguments.count {
    let arg = rawArguments[index]
    if arg == "--db", index + 1 < rawArguments.count {
        dbPath = rawArguments[index + 1]
        index += 2
    } else if arg == "--evals", index + 1 < rawArguments.count {
        evalsDirectory = URL(fileURLWithPath: rawArguments[index + 1], isDirectory: true)
        index += 2
    } else if arg == "--limit", index + 1 < rawArguments.count, let value = Int(rawArguments[index + 1]) {
        limit = max(1, value)
        index += 2
    } else if command.isEmpty {
        command = arg
        index += 1
    } else {
        rest.append(arg)
        index += 1
    }
}

if command == "help" || command == "--help" || command == "-h" || command.isEmpty {
    printUsage()
    exit(0)
}

let lab = EvalLab(directory: evalsDirectory)
@MainActor func openStore() throws -> SQLiteStore {
    try SQLiteStore(path: dbPath)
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

case "list":
    do {
        let cases = try lab.loadCases()
        if cases.isEmpty {
            print("还没有评测 case。先 capture 一个已完成运行。")
        }
        for c in cases {
            print("\(c.id.prefix(8))  \(c.persona)  \(c.name)")
            print("          tools: \(c.expectations.requiredTools.joined(separator: ", "))")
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
        exit(report.failedCount == 0 && report.missingCount == 0 ? 0 : 1)
    } catch {
        print("评测失败: \(error.localizedDescription)")
        exit(1)
    }

case "report":
    if let report = lab.latestReport() {
        print("HIVE eval report: \(report.summary) (\(report.generatedAt))")
        for result in report.results {
            print("[\(result.passed ? "PASS" : "FAIL")] \(result.caseName) run=\(result.runID ?? "-")")
            for failure in result.failures { print("  - \(failure)") }
        }
    } else {
        print("还没有评测报告。")
        exit(2)
    }

default:
    print("未知命令: \(command)")
    printUsage()
    exit(2)
}
