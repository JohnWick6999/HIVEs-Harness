import Foundation

/// OBS-1: 成本 CI 门禁策略(纯本地;基于成本账本周期记录)。
public struct CostGatePolicy: Codable, Sendable, Equatable {
    public var maxSpentUSD: Double?
    public var maxSingleRunUSD: Double?
    public var maxUnpricedRuns: Int?

    public init(maxSpentUSD: Double? = nil, maxSingleRunUSD: Double? = nil, maxUnpricedRuns: Int? = nil) {
        self.maxSpentUSD = maxSpentUSD
        self.maxSingleRunUSD = maxSingleRunUSD
        self.maxUnpricedRuns = maxUnpricedRuns
    }

    private enum CodingKeys: String, CodingKey {
        case maxSpentUSD = "max_spent_usd"
        case maxSingleRunUSD = "max_single_run_usd"
        case maxUnpricedRuns = "max_unpriced_runs"
    }
}

public struct CostGateResult: Codable, Sendable, Equatable {
    public var passed: Bool
    public var failures: [String]
    public var checkedRuns: Int
    public var spentUSD: Double
    public var maxSingleRunUSD: Double
    public var unpricedRuns: Int
}

public enum CostGate {
    /// 对传入的周期内记录评估门禁;空记录默认通过(除非门禁要求? 不强制最低运行数)。
    public static func evaluate(records: [CostRecord], policy: CostGatePolicy) -> CostGateResult {
        let spent = records.reduce(0) { $0 + $1.costUSD }
        let maxSingle = records.map(\.costUSD).max() ?? 0
        let unpriced = records.filter { !$0.priced }.count
        var failures: [String] = []
        if let maxSpent = policy.maxSpentUSD, spent > maxSpent + 0.000_000_1 {
            failures.append(String(format: "周期花费 $%.4f 超过门禁 $%.4f", spent, maxSpent))
        }
        if let maxRun = policy.maxSingleRunUSD, maxSingle > maxRun + 0.000_000_1 {
            failures.append(String(format: "单次运行最高 $%.4f 超过门禁 $%.4f", maxSingle, maxRun))
        }
        if let maxUnpriced = policy.maxUnpricedRuns, unpriced > maxUnpriced {
            failures.append("未定价运行 \(unpriced) 次超过门禁 \(maxUnpriced) 次(请在 cost.prices 补充价格)")
        }
        return CostGateResult(
            passed: failures.isEmpty, failures: failures, checkedRuns: records.count,
            spentUSD: spent, maxSingleRunUSD: maxSingle, unpricedRuns: unpriced
        )
    }
}
