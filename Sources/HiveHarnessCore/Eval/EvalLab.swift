import Foundation

/// 一个私有回归 case 的期望。默认从已完成的 golden run 捕获。
public struct EvalExpectations: Codable, Sendable, Equatable {
    public var requireCompleted: Bool
    public var requiredTools: [String]
    public var forbiddenTools: [String]
    public var maxToolErrors: Int?
    public var maxApprovalRejects: Int?
    public var maxTotalTokens: Int?
    public var mustContain: [String]
    public var mustNotContain: [String]

    public init(
        requireCompleted: Bool = true,
        requiredTools: [String] = [],
        forbiddenTools: [String] = [],
        maxToolErrors: Int? = 0,
        maxApprovalRejects: Int? = 0,
        maxTotalTokens: Int? = nil,
        mustContain: [String] = [],
        mustNotContain: [String] = []
    ) {
        self.requireCompleted = requireCompleted
        self.requiredTools = requiredTools
        self.forbiddenTools = forbiddenTools
        self.maxToolErrors = maxToolErrors
        self.maxApprovalRejects = maxApprovalRejects
        self.maxTotalTokens = maxTotalTokens
        self.mustContain = mustContain
        self.mustNotContain = mustNotContain
    }
}

/// 私有评测 case:提示词 + 期望;存储在 ~/Library/Application Support/HiveHarness/evals/cases.json。
public struct EvalCase: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    public var prompt: String
    public var persona: String
    public var sourceRunID: String?
    public var expectations: EvalExpectations
    public var createdAt: Date
    /// N10b: 可选 LLM judge 评分标准;提供 judge 执行器时生效。
    public var judgeRubric: String?
    /// judge 及格线(0...1);缺省用 judge 返回的 passed。
    public var judgeMinScore: Double?

    public init(
        id: String = UUID().uuidString,
        name: String,
        prompt: String,
        persona: String = "assistant",
        sourceRunID: String? = nil,
        expectations: EvalExpectations = EvalExpectations(),
        createdAt: Date = Date(),
        judgeRubric: String? = nil,
        judgeMinScore: Double? = nil
    ) {
        self.id = id
        self.name = name
        self.prompt = prompt
        self.persona = persona
        self.sourceRunID = sourceRunID
        self.expectations = expectations
        self.createdAt = createdAt
        self.judgeRubric = judgeRubric
        self.judgeMinScore = judgeMinScore
    }
}

public struct EvalMetrics: Codable, Sendable, Equatable {
    public var status: String
    public var toolNames: [String]
    public var toolErrors: Int
    public var approvalRejects: Int
    public var promptTokens: Int
    public var completionTokens: Int
    public var totalTokens: Int
    public var durationMs: Int
    public var replyPreview: String

    public init(
        status: String,
        toolNames: [String],
        toolErrors: Int,
        approvalRejects: Int,
        promptTokens: Int,
        completionTokens: Int,
        totalTokens: Int,
        durationMs: Int,
        replyPreview: String
    ) {
        self.status = status
        self.toolNames = toolNames
        self.toolErrors = toolErrors
        self.approvalRejects = approvalRejects
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
        self.totalTokens = totalTokens
        self.durationMs = durationMs
        self.replyPreview = replyPreview
    }
}

public struct EvalResult: Codable, Sendable, Equatable, Identifiable {
    public var caseID: String
    public var caseName: String
    public var runID: String?
    public var passed: Bool
    public var failures: [String]
    public var metrics: EvalMetrics?

    public var id: String { caseID }

    public init(
        caseID: String,
        caseName: String,
        runID: String?,
        passed: Bool,
        failures: [String] = [],
        metrics: EvalMetrics? = nil
    ) {
        self.caseID = caseID
        self.caseName = caseName
        self.runID = runID
        self.passed = passed
        self.failures = failures
        self.metrics = metrics
    }
}

public struct EvalReport: Codable, Sendable, Equatable {
    public var results: [EvalResult]
    public var generatedAt: Date

    public init(results: [EvalResult], generatedAt: Date = Date()) {
        self.results = results
        self.generatedAt = generatedAt
    }

    public var caseCount: Int { results.count }
    public var passedCount: Int { results.filter(\.passed).count }
    public var failedCount: Int { results.filter { !$0.passed && $0.runID != nil }.count }
    public var missingCount: Int { results.filter { $0.runID == nil }.count }

    public var summary: String {
        "\(passedCount)/\(caseCount) passed · failed \(failedCount) · missing \(missingCount)"
    }
}

public enum EvalLabError: Error, LocalizedError {
    case noPrompt(runID: String)
    case notCompleted(runID: String)
    case invalidDirectory(String)

    public var errorDescription: String? {
        switch self {
        case .noPrompt(let runID): return "运行 \(runID) 没有可用的用户提示词"
        case .notCompleted(let runID): return "运行 \(runID) 未成功完成,不能作为 golden case"
        case .invalidDirectory(let path): return "无法创建评测目录: \(path)"
        }
    }
}

/// 私有回放评测 Lab(第一版,确定性、不调用模型)。
///
/// - `capture(run:)` 将一次成功运行转成 golden case
/// - `evaluate(evalCase:run:)` 按状态、工具、错误、审批拒绝、token、回复约束打分
/// - `evaluate(runs:)` 按 prompt+persona 找到最新匹配运行并汇总
public final class EvalLab: @unchecked Sendable {
    public let directory: URL
    private let casesFile: URL
    private let resultsFile: URL
    private let suiteReportFile: URL
    private let lock = NSLock()

    public init(directory: URL? = nil) {
        let dir = directory ?? Self.defaultDirectory
        self.directory = dir
        self.casesFile = dir.appendingPathComponent("cases.json")
        self.resultsFile = dir.appendingPathComponent("results.json")
        self.suiteReportFile = dir.appendingPathComponent("suite-report.json")
    }

    public static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("HiveHarness/evals", isDirectory: true)
    }

    public func loadCases() throws -> [EvalCase] {
        lock.lock()
        defer { lock.unlock() }
        return try loadCasesLocked()
    }

    public func saveCases(_ cases: [EvalCase]) throws {
        lock.lock()
        defer { lock.unlock() }
        try saveCasesLocked(cases)
    }

    @discardableResult
    public func capture(run: RunRecord, name: String? = nil) throws -> EvalCase {
        guard run.status == .completed else {
            throw EvalLabError.notCompleted(runID: run.id)
        }
        let prompt = Self.prompt(in: run)
        guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw EvalLabError.noPrompt(runID: run.id)
        }
        let rawTools = Self.metrics(for: run).toolNames
        var seenTools = Set<String>()
        let tools = rawTools.filter { seenTools.insert($0).inserted }
        let label = (name?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? name!
            : String(prompt.replacingOccurrences(of: "\n", with: " ").prefix(48))
        let capturedCase = EvalCase(
            name: label,
            prompt: prompt,
            persona: run.persona,
            sourceRunID: run.id,
            expectations: EvalExpectations(
                requireCompleted: true,
                requiredTools: tools,
                forbiddenTools: [],
                maxToolErrors: 0,
                maxApprovalRejects: 0,
                maxTotalTokens: nil,
                mustContain: [],
                mustNotContain: []
            )
        )
        lock.lock()
        defer { lock.unlock() }
        var cases = try loadCasesLocked()
        if let index = cases.firstIndex(where: { $0.sourceRunID == run.id }) {
            var updated = capturedCase
            updated.id = cases[index].id
            updated.createdAt = cases[index].createdAt
            cases[index] = updated
        } else {
            cases.append(capturedCase)
        }
        try saveCasesLocked(cases)
        return capturedCase
    }

    /// N10b: 失败→回归。把失败/未完成的运行提示词转成一个"应完成"的回归 case(不要求重复失败时的工具轨迹)。
    /// 同一 sourceRunID 只保留一条;保留原 case id/createdAt。
    @discardableResult
    public func captureFailure(run: RunRecord) throws -> EvalCase {
        guard run.status != .completed else {
            throw EvalLabError.invalidDirectory("captureFailure 仅用于失败/中断运行;成功运行请用 capture")
        }
        let prompt = Self.prompt(in: run)
        guard !prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw EvalLabError.noPrompt(runID: run.id)
        }
        let label = "回归: " + String(prompt.replacingOccurrences(of: "\n", with: " ").prefix(44))
        let captured = EvalCase(
            name: label,
            prompt: prompt,
            persona: run.persona,
            sourceRunID: run.id,
            expectations: EvalExpectations(
                requireCompleted: true,
                requiredTools: [],
                forbiddenTools: [],
                maxToolErrors: nil,
                maxApprovalRejects: nil,
                maxTotalTokens: nil,
                mustContain: [],
                mustNotContain: []
            )
        )
        lock.lock()
        defer { lock.unlock() }
        var cases = try loadCasesLocked()
        if let index = cases.firstIndex(where: { $0.sourceRunID == run.id }) {
            var updated = captured
            updated.id = cases[index].id
            updated.createdAt = cases[index].createdAt
            cases[index] = updated
        } else {
            cases.append(captured)
        }
        try saveCasesLocked(cases)
        return captured
    }

    /// 保存 Eval 2.0 suite 报告(默认 `suite-report.json`)。
    public func saveSuiteReport(_ report: EvalSuiteReport) throws {
        lock.lock()
        defer { lock.unlock() }
        try ensureDirectory()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(report).write(to: suiteReportFile, options: .atomic)
    }

    public func latestSuiteReport() -> EvalSuiteReport? {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: suiteReportFile) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(EvalSuiteReport.self, from: data)
    }

    public static func prompt(in run: RunRecord) -> String {
        run.events.first(where: { $0.kind == .started })?.detail ?? ""
    }

    public static func metrics(for run: RunRecord) -> EvalMetrics {
        let toolEvents = run.events.filter { $0.kind == .tool }
        let approvalEvents = run.events.filter { $0.kind == .approval }
        let started = run.startedAt
        let finished = run.finishedAt ?? run.events.last?.timestamp ?? started
        return EvalMetrics(
            status: run.status.rawValue,
            toolNames: toolEvents.map(\.title),
            toolErrors: toolEvents.filter { $0.ok == false }.count,
            approvalRejects: approvalEvents.filter { $0.ok == false }.count,
            promptTokens: run.promptTokens,
            completionTokens: run.completionTokens,
            totalTokens: run.promptTokens + run.completionTokens,
            durationMs: max(0, Int(finished.timeIntervalSince(started) * 1000)),
            replyPreview: run.replyPreview
        )
    }

    public static func evaluate(evalCase: EvalCase, run: RunRecord) -> EvalResult {
        let metrics = metrics(for: run)
        var failures: [String] = []
        let exp = evalCase.expectations
        if exp.requireCompleted, run.status != .completed {
            failures.append("运行状态为 \(run.status.rawValue),期望 completed")
        }
        for tool in exp.requiredTools where !metrics.toolNames.contains(tool) {
            failures.append("缺少必需工具: \(tool)")
        }
        for tool in exp.forbiddenTools where metrics.toolNames.contains(tool) {
            failures.append("出现禁止工具: \(tool)")
        }
        if let limit = exp.maxToolErrors, metrics.toolErrors > limit {
            failures.append("工具错误 \(metrics.toolErrors) 次,超过上限 \(limit)")
        }
        if let limit = exp.maxApprovalRejects, metrics.approvalRejects > limit {
            failures.append("审批拒绝 \(metrics.approvalRejects) 次,超过上限 \(limit)")
        }
        if let limit = exp.maxTotalTokens, metrics.totalTokens > limit {
            failures.append("总 token \(metrics.totalTokens) 超过上限 \(limit)")
        }
        for text in exp.mustContain where !metrics.replyPreview.contains(text) {
            failures.append("回复缺少预期文本: \(text)")
        }
        for text in exp.mustNotContain where metrics.replyPreview.contains(text) {
            failures.append("回复出现禁止文本: \(text)")
        }
        return EvalResult(
            caseID: evalCase.id,
            caseName: evalCase.name,
            runID: run.id,
            passed: failures.isEmpty,
            failures: failures,
            metrics: metrics
        )
    }

    /// 对一组运行做回放评测。每个 case 取同 persona、同 prompt 的最新运行。
    public func evaluate(runs: [RunRecord]) throws -> EvalReport {
        lock.lock()
        let cases = try loadCasesLocked()
        lock.unlock()
        var results: [EvalResult] = []
        for evalCase in cases {
            let candidates = runs.filter {
                $0.persona == evalCase.persona
                    && Self.prompt(in: $0) == evalCase.prompt
            }
            let run = candidates.max(by: { $0.startedAt < $1.startedAt })
            if let run {
                results.append(Self.evaluate(evalCase: evalCase, run: run))
            } else {
                results.append(EvalResult(
                    caseID: evalCase.id,
                    caseName: evalCase.name,
                    runID: nil,
                    passed: false,
                    failures: ["未找到匹配的运行(prompt/persona)"]
                ))
            }
        }
        let report = EvalReport(results: results)
        lock.lock()
        try? persistReportLocked(report)
        lock.unlock()
        return report
    }

    public func latestReport() -> EvalReport? {
        lock.lock()
        defer { lock.unlock() }
        guard let data = try? Data(contentsOf: resultsFile),
              let report = try? JSONDecoder().decode(EvalReport.self, from: data)
        else { return nil }
        return report
    }

    // MARK: - private

    private func loadCasesLocked() throws -> [EvalCase] {
        guard FileManager.default.fileExists(atPath: casesFile.path) else { return [] }
        let data = try Data(contentsOf: casesFile)
        return try JSONDecoder().decode([EvalCase].self, from: data)
    }

    private func saveCasesLocked(_ cases: [EvalCase]) throws {
        try ensureDirectory()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(cases.sorted { $0.createdAt < $1.createdAt })
        try data.write(to: casesFile, options: .atomic)
    }

    private func persistReportLocked(_ report: EvalReport) throws {
        try ensureDirectory()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(report)
        try data.write(to: resultsFile, options: .atomic)
    }

    private func ensureDirectory() throws {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw EvalLabError.invalidDirectory(directory.path)
        }
    }
}
