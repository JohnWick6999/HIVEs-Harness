import Foundation

// MARK: - LLM Judge

public struct EvalJudgeResult: Codable, Sendable, Equatable {
    public var passed: Bool?
    public var score: Double?
    public var reasoning: String
    public var model: String?
    public var error: String?

    public init(passed: Bool?, score: Double?, reasoning: String, model: String? = nil, error: String? = nil) {
        self.passed = passed
        self.score = score
        self.reasoning = reasoning
        self.model = model
        self.error = error
    }
}

public protocol EvalJudging: Sendable {
    func judge(evalCase: EvalCase, reply: String) async -> EvalJudgeResult
}

/// 基于 LLM 的 rubric judge。只返回 JSON;解析失败/异常 fail-closed(记为 judge error)。
public struct LLMJudge: EvalJudging {
    public let client: any LLMClient
    public let model: String

    public init(client: any LLMClient, model: String = "judge") {
        self.client = client
        self.model = model
    }

    public static func judgePrompt(evalCase: EvalCase, reply: String) -> String {
        let rubric = evalCase.judgeRubric?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let minScore = evalCase.judgeMinScore ?? 0.6
        return """
        你是严格的 Agent 结果评审员。根据任务、评分标准和候选回复给出判断。
        只输出一个 JSON 对象,不要输出 Markdown 代码块或额外文字:
        {"score": 0.0 到 1.0 的数字, "passed": true 或 false, "reasoning": "简短理由"}

        及格线参考: score >= \(String(format: "%.2f", minScore))。
        评分标准:
        \(rubric)

        任务:
        \(evalCase.prompt.prefix(4_000))

        候选回复:
        \(reply.prefix(8_000))
        """
    }

    public static func parse(content: String, evalCase: EvalCase, model: String) -> EvalJudgeResult {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let start = trimmed.firstIndex(of: "{"),
              let end = trimmed.lastIndex(of: "}"),
              start <= end,
              let data = String(trimmed[start...end]).data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return EvalJudgeResult(passed: nil, score: nil, reasoning: "", model: model, error: "无法解析 judge JSON")
        }
        let rawScore = (object["score"] as? Double) ?? (object["score"] as? Int).map(Double.init)
        let score = rawScore.map { min(1, max(0, $0)) }
        var passed = (object["passed"] as? Bool) ?? (object["pass"] as? Bool)
        if let minScore = evalCase.judgeMinScore, let score {
            passed = score >= minScore
        }
        if passed == nil, let score {
            passed = score >= (evalCase.judgeMinScore ?? 0.6)
        }
        let reasoning = (object["reasoning"] as? String) ?? (object["reason"] as? String) ?? ""
        if passed == nil && score == nil {
            return EvalJudgeResult(passed: nil, score: nil, reasoning: reasoning, model: model, error: "judge JSON 缺少 score/passed")
        }
        return EvalJudgeResult(passed: passed, score: score, reasoning: reasoning, model: model)
    }

    public func judge(evalCase: EvalCase, reply: String) async -> EvalJudgeResult {
        do {
            let response = try await client.chat(
                messages: [
                    .text(.system, "你是严格的评测员,只输出 JSON。"),
                    .text(.user, Self.judgePrompt(evalCase: evalCase, reply: reply)),
                ],
                tools: nil
            )
            return Self.parse(content: response.content, evalCase: evalCase, model: model)
        } catch {
            return EvalJudgeResult(passed: nil, score: nil, reasoning: "", model: model, error: error.localizedDescription)
        }
    }
}

/// 用独立 HeadlessRunner(chat/只读)做 judge;CLI `--judge-model` 使用。
public struct HeadlessJudge: EvalJudging {
    public let runner: HeadlessRunner
    public let model: String

    public init(runner: HeadlessRunner, model: String = "judge") {
        self.runner = runner
        self.model = model
    }

    public func judge(evalCase: EvalCase, reply: String) async -> EvalJudgeResult {
        do {
            let outcome = try await runner.run(
                message: LLMJudge.judgePrompt(evalCase: evalCase, reply: reply),
                persona: "assistant",
                threadID: "eval_judge_\(UUID().uuidString.lowercased().prefix(8))",
                maxRounds: 1
            )
            return LLMJudge.parse(content: outcome.result.reply, evalCase: evalCase, model: model)
        } catch {
            return EvalJudgeResult(passed: nil, score: nil, reasoning: "", model: model, error: error.localizedDescription)
        }
    }
}

// MARK: - Eval 2.0 suite model

public struct EvalTrial: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var caseID: String
    public var caseName: String
    public var variant: String
    public var trialIndex: Int
    public var runID: String?
    public var passed: Bool
    public var failures: [String]
    public var metrics: EvalMetrics?
    public var judge: EvalJudgeResult?
    public var costUSD: Double?
    public var durationMs: Int

    public init(
        caseID: String, caseName: String, variant: String, trialIndex: Int,
        runID: String?, passed: Bool, failures: [String], metrics: EvalMetrics?,
        judge: EvalJudgeResult?, costUSD: Double?, durationMs: Int
    ) {
        self.id = "\(caseID):\(variant):\(trialIndex)"
        self.caseID = caseID
        self.caseName = caseName
        self.variant = variant
        self.trialIndex = trialIndex
        self.runID = runID
        self.passed = passed
        self.failures = failures
        self.metrics = metrics
        self.judge = judge
        self.costUSD = costUSD
        self.durationMs = durationMs
    }
}

public struct EvalCaseSummary: Codable, Sendable, Equatable, Identifiable {
    public var caseID: String
    public var caseName: String
    public var trials: Int
    public var successes: Int
    public var passRate: Double
    public var passAtK: Double
    public var passPowerK: Double
    public var judgeMeanScore: Double?
    public var costUSD: Double

    public var id: String { caseID }
}

public struct EvalVariantSummary: Codable, Sendable, Equatable, Identifiable {
    public var variant: String
    public var trials: Int
    public var successes: Int
    public var passRate: Double
    public var passAtK: Double
    public var passPowerK: Double
    public var judgeMeanScore: Double?
    public var costUSD: Double
    public var avgDurationMs: Int

    public var id: String { variant }
}

public struct EvalHeadToHead: Codable, Sendable, Equatable {
    public var variantA: String
    public var variantB: String
    public var aWins: Int
    public var bWins: Int
    public var ties: Int
    public var aPassRate: Double
    public var bPassRate: Double
    public var aMeanScore: Double
    public var bMeanScore: Double
    /// "A" / "B" / "tie"
    public var winner: String
}

public struct EvalSuiteReport: Codable, Sendable, Equatable {
    public var generatedAt: Date
    public var k: Int
    public var trials: [EvalTrial]
    public var caseSummaries: [EvalCaseSummary]
    public var variants: [EvalVariantSummary]
    public var headToHead: EvalHeadToHead?
    public var overallTrials: Int
    public var overallSuccesses: Int
    public var overallPassRate: Double
    public var overallPassAtK: Double
    public var overallPassPowerK: Double
    public var totalCostUSD: Double

    public var summary: String {
        var line = String(
            format: "Eval 2.0: %d/%d passed (%.1f%%) · pass@%d %.1f%% · pass^%d %.1f%% · $%.4f · %d trials",
            overallSuccesses, overallTrials, overallPassRate * 100,
            k, overallPassAtK * 100, k, overallPassPowerK * 100,
            totalCostUSD, overallTrials
        )
        if let h2h = headToHead {
            line += " · A/B \(h2h.variantA)=\(String(format: "%.1f", h2h.aPassRate * 100))% vs \(h2h.variantB)=\(String(format: "%.1f", h2h.bPassRate * 100))% → \(h2h.winner)"
        }
        return line
    }

    /// CI 门禁:单 variant 检查 overall;多 variant 要求每个 variant 都达标。
    public func gateFailures(minPassRate: Double?, minPassPowerK: Double?) -> [String] {
        var failures: [String] = []
        let variantsToCheck: [EvalVariantSummary] = variants.count > 1 ? variants : []
        if variantsToCheck.isEmpty {
            if let min = minPassRate, overallPassRate < min {
                failures.append(String(format: "pass rate %.3f 低于门禁 %.3f", overallPassRate, min))
            }
            if let min = minPassPowerK, overallPassPowerK < min {
                failures.append(String(format: "pass^%d %.3f 低于门禁 %.3f", k, overallPassPowerK, min))
            }
        } else {
            for variant in variantsToCheck {
                if let min = minPassRate, variant.passRate < min {
                    failures.append(String(format: "[%@] pass rate %.3f 低于门禁 %.3f", variant.variant, variant.passRate, min))
                }
                if let min = minPassPowerK, variant.passPowerK < min {
                    failures.append(String(format: "[%@] pass^%d %.3f 低于门禁 %.3f", variant.variant, k, variant.passPowerK, min))
                }
            }
        }
        return failures
    }
}

// MARK: - Runner

public struct EvalRunner: Sendable {
    public typealias Executor = @Sendable (EvalCase, String, Int) async throws -> RunRecord
    public let lab: EvalLab

    public init(lab: EvalLab) {
        self.lab = lab
    }

    /// 标准 pass@k 估计(无放回):1 - C(n-c,k)/C(n,k);pass^k = (c/n)^k(全部 k 次独立成功概率估计)。
    public static func passAtK(successes: Int, trials: Int, k: Int) -> Double {
        let n = max(1, trials)
        let kk = max(1, min(k, n))
        let c = min(n, max(0, successes))
        if c == 0 { return 0 }
        if kk == 1 { return Double(c) / Double(n) }
        if n - c < kk { return 1 }
        let total = combination(n, kk)
        let miss = combination(n - c, kk)
        guard total > 0 else { return 0 }
        return max(0, min(1, 1 - miss / total))
    }

    public static func passPowerK(successes: Int, trials: Int, k: Int) -> Double {
        guard trials > 0 else { return 0 }
        return pow(Double(successes) / Double(trials), Double(max(1, k)))
    }

    private static func combination(_ n: Int, _ k: Int) -> Double {
        guard k >= 0, k <= n else { return 0 }
        let kk = min(k, n - k)
        var result = 1.0
        if kk == 0 { return 1 }
        for i in 1...kk {
            result = result * Double(n - kk + i) / Double(i)
        }
        return result
    }

    /// A/B 或单 variant 运行:每个 case × variant 重复 k 次;可选 LLM judge。
    public func runSuite(
        cases: [EvalCase],
        k: Int = 1,
        variants: [String] = ["default"],
        judge: (any EvalJudging)? = nil,
        executor: Executor
    ) async -> EvalSuiteReport {
        let k = min(10, max(1, k))
        var cleanedVariants: [String] = []
        for raw in variants.isEmpty ? ["default"] : variants {
            let v = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let label = v.isEmpty ? "default" : v
            if !cleanedVariants.contains(label) { cleanedVariants.append(label) }
        }
        var trials: [EvalTrial] = []
        for evalCase in cases {
            for variant in cleanedVariants {
                for trialIndex in 0..<k {
                    let started = Date()
                    do {
                        let run = try await executor(evalCase, variant, trialIndex)
                        let base = EvalLab.evaluate(evalCase: evalCase, run: run)
                        var passed = base.passed
                        var failures = base.failures
                        var judgeResult: EvalJudgeResult?
                        if let rubric = evalCase.judgeRubric?.trimmingCharacters(in: .whitespacesAndNewlines),
                           !rubric.isEmpty,
                           let judge {
                            let result = await judge.judge(evalCase: evalCase, reply: run.replyPreview)
                            judgeResult = result
                            if let error = result.error {
                                passed = false
                                failures.append("LLM judge 错误: \(error)")
                            } else {
                                let minScore = evalCase.judgeMinScore ?? 0.6
                                let judgePassed = result.passed ?? ((result.score ?? 0) >= minScore)
                                if !judgePassed {
                                    passed = false
                                    let scoreText = result.score.map { String(format: "%.2f", $0) } ?? "?"
                                    failures.append("LLM judge 未通过(score \(scoreText)): \(result.reasoning.prefix(240))")
                                }
                            }
                        }
                        let cost = CostGovernor(configuration: CostSettings()).costUSD(
                            model: run.model,
                            usage: LLMUsage(
                                promptTokens: run.promptTokens,
                                completionTokens: run.completionTokens,
                                totalTokens: run.promptTokens + run.completionTokens
                            )
                        )
                        trials.append(EvalTrial(
                            caseID: evalCase.id, caseName: evalCase.name, variant: variant,
                            trialIndex: trialIndex, runID: run.id, passed: passed, failures: failures,
                            metrics: base.metrics, judge: judgeResult, costUSD: cost,
                            durationMs: base.metrics?.durationMs ?? max(0, Int(Date().timeIntervalSince(started) * 1000))
                        ))
                    } catch {
                        trials.append(EvalTrial(
                            caseID: evalCase.id, caseName: evalCase.name, variant: variant,
                            trialIndex: trialIndex, runID: nil, passed: false,
                            failures: ["执行失败: \(error.localizedDescription)"],
                            metrics: nil, judge: nil, costUSD: nil,
                            durationMs: max(0, Int(Date().timeIntervalSince(started) * 1000))
                        ))
                    }
                }
            }
        }
        return Self.buildReport(trials: trials, k: k, variants: cleanedVariants)
    }

    public static func buildReport(trials: [EvalTrial], k: Int, variants: [String]) -> EvalSuiteReport {
        var caseSummaries: [EvalCaseSummary] = []
        var caseIDs: [String] = []
        for trial in trials where !caseIDs.contains(trial.caseID) { caseIDs.append(trial.caseID) }
        var caseNames: [String: String] = [:]
        for trial in trials { caseNames[trial.caseID] = trial.caseName }
        for caseID in caseIDs {
            let list = trials.filter { $0.caseID == caseID }
            let successes = list.filter(\.passed).count
            let scores = list.compactMap { $0.judge?.score }
            caseSummaries.append(EvalCaseSummary(
                caseID: caseID, caseName: caseNames[caseID] ?? caseID,
                trials: list.count, successes: successes,
                passRate: list.isEmpty ? 0 : Double(successes) / Double(list.count),
                passAtK: passAtK(successes: successes, trials: list.count, k: k),
                passPowerK: passPowerK(successes: successes, trials: list.count, k: k),
                judgeMeanScore: scores.isEmpty ? nil : scores.reduce(0, +) / Double(scores.count),
                costUSD: list.reduce(0) { $0 + ($1.costUSD ?? 0) }
            ))
        }
        var variantSummaries: [EvalVariantSummary] = []
        for variant in variants {
            let list = trials.filter { $0.variant == variant }
            let successes = list.filter(\.passed).count
            let scores = list.compactMap { $0.judge?.score }
            let durations = list.map(\.durationMs)
            variantSummaries.append(EvalVariantSummary(
                variant: variant, trials: list.count, successes: successes,
                passRate: list.isEmpty ? 0 : Double(successes) / Double(list.count),
                passAtK: passAtK(successes: successes, trials: list.count, k: k),
                passPowerK: passPowerK(successes: successes, trials: list.count, k: k),
                judgeMeanScore: scores.isEmpty ? nil : scores.reduce(0, +) / Double(scores.count),
                costUSD: list.reduce(0) { $0 + ($1.costUSD ?? 0) },
                avgDurationMs: durations.isEmpty ? 0 : durations.reduce(0, +) / durations.count
            ))
        }
        var headToHead: EvalHeadToHead?
        if variants.count == 2 {
            let a = variants[0]
            let b = variants[1]
            var aWins = 0
            var bWins = 0
            var ties = 0
            for caseID in caseIDs {
                let aList = trials.filter { $0.caseID == caseID && $0.variant == a }
                let bList = trials.filter { $0.caseID == caseID && $0.variant == b }
                let aRate = aList.isEmpty ? 0 : Double(aList.filter(\.passed).count) / Double(aList.count)
                let bRate = bList.isEmpty ? 0 : Double(bList.filter(\.passed).count) / Double(bList.count)
                let aScores = aList.compactMap { $0.judge?.score }
                let bScores = bList.compactMap { $0.judge?.score }
                let aMean = aScores.isEmpty ? aRate : aScores.reduce(0, +) / Double(aScores.count)
                let bMean = bScores.isEmpty ? bRate : bScores.reduce(0, +) / Double(bScores.count)
                if abs(aRate - bRate) > 0.000_001 {
                    if aRate > bRate { aWins += 1 } else { bWins += 1 }
                } else if abs(aMean - bMean) > 0.000_001 {
                    if aMean > bMean { aWins += 1 } else { bWins += 1 }
                } else {
                    ties += 1
                }
            }
            let aSummary = variantSummaries.first { $0.variant == a }
            let bSummary = variantSummaries.first { $0.variant == b }
            let aRate = aSummary?.passRate ?? 0
            let bRate = bSummary?.passRate ?? 0
            let winner: String
            if aWins != bWins { winner = aWins > bWins ? "A" : "B" }
            else if abs(aRate - bRate) > 0.000_001 { winner = aRate > bRate ? "A" : "B" }
            else { winner = "tie" }
            headToHead = EvalHeadToHead(
                variantA: a, variantB: b, aWins: aWins, bWins: bWins, ties: ties,
                aPassRate: aRate, bPassRate: bRate,
                aMeanScore: aSummary?.judgeMeanScore ?? aRate,
                bMeanScore: bSummary?.judgeMeanScore ?? bRate,
                winner: winner
            )
        }
        let total = trials.count
        let successes = trials.filter(\.passed).count
        return EvalSuiteReport(
            generatedAt: Date(), k: k, trials: trials,
            caseSummaries: caseSummaries, variants: variantSummaries,
            headToHead: headToHead,
            overallTrials: total, overallSuccesses: successes,
            overallPassRate: total == 0 ? 0 : Double(successes) / Double(total),
            overallPassAtK: passAtK(successes: successes, trials: total, k: k),
            overallPassPowerK: passPowerK(successes: successes, trials: total, k: k),
            totalCostUSD: trials.reduce(0) { $0 + ($1.costUSD ?? 0) }
        )
    }
}
