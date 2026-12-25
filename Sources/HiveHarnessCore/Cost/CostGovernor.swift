import Foundation

/// 每百万 token 的价格(USD)。内置表为示例估算,请以实际账单/官方价格为准;
/// 可在 config.json `cost.prices` 中按模型 id 子串覆盖。
public struct ModelPrice: Codable, Sendable, Equatable {
    public var inputPerMillion: Double
    public var outputPerMillion: Double
    public var cachedInputPerMillion: Double?

    public init(inputPerMillion: Double, outputPerMillion: Double, cachedInputPerMillion: Double? = nil) {
        self.inputPerMillion = inputPerMillion
        self.outputPerMillion = outputPerMillion
        self.cachedInputPerMillion = cachedInputPerMillion
    }

    private enum CodingKeys: String, CodingKey {
        case inputPerMillion = "input_per_million"
        case outputPerMillion = "output_per_million"
        case cachedInputPerMillion = "cached_input_per_million"
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        inputPerMillion = try c.decode(Double.self, forKey: .inputPerMillion)
        outputPerMillion = try c.decode(Double.self, forKey: .outputPerMillion)
        cachedInputPerMillion = try c.decodeIfPresent(Double.self, forKey: .cachedInputPerMillion)
    }
}

public enum CostGovernorError: Error, LocalizedError, Equatable {
    case budgetExceeded(period: String, spentUSD: Double, budgetUSD: Double)

    public var errorDescription: String? {
        switch self {
        case let .budgetExceeded(period, spent, budget):
            return String(format: "成本预算已用尽(%@):已花费 $%.4f / 预算 $%.4f。已暂停新的模型调用;请在 设置→成本 调整预算或切换周期。", period, spent, budget)
        }
    }
}

/// 价格表:内置示例 + config cost.prices 覆盖;按模型 id 最长子串匹配(大小写不敏感)。
public struct PriceTable: Sendable {
    public static let builtin: [String: ModelPrice] = [
        "deepseek-chat": ModelPrice(inputPerMillion: 0.27, outputPerMillion: 1.10, cachedInputPerMillion: 0.07),
        "deepseek-reasoner": ModelPrice(inputPerMillion: 0.55, outputPerMillion: 2.19, cachedInputPerMillion: 0.14),
        "gpt-4o-mini": ModelPrice(inputPerMillion: 0.15, outputPerMillion: 0.60, cachedInputPerMillion: 0.075),
        "gpt-4o": ModelPrice(inputPerMillion: 2.50, outputPerMillion: 10.00, cachedInputPerMillion: 1.25),
        "claude-sonnet-4": ModelPrice(inputPerMillion: 3.00, outputPerMillion: 15.00, cachedInputPerMillion: 0.30),
        "claude-3-5-haiku": ModelPrice(inputPerMillion: 0.80, outputPerMillion: 4.00, cachedInputPerMillion: 0.08),
        "ollama": ModelPrice(inputPerMillion: 0, outputPerMillion: 0, cachedInputPerMillion: 0),
        "local-fallback": ModelPrice(inputPerMillion: 0, outputPerMillion: 0, cachedInputPerMillion: 0),
    ]

    public let prices: [String: ModelPrice]

    public init(overrides: [String: ModelPrice] = [:]) {
        var merged = Self.builtin
        for (key, value) in overrides {
            merged[key.lowercased()] = value
        }
        self.prices = merged
    }

    /// 最长匹配优先;例如 `deepseek-chat` 优先于 `deepseek`。
    public func price(for model: String) -> ModelPrice? {
        let key = model.lowercased()
        return prices
            .filter { !$0.key.isEmpty && key.contains($0.key) }
            .max { $0.key.count < $1.key.count }?
            .value
    }
}

/// 成本账本记录:每次模型运行一条(含预算暂停的 run)。
public struct CostRecord: Codable, Sendable, Equatable, Identifiable {
    public var id: String
    public var runID: String
    public var threadID: String
    public var persona: String
    public var model: String
    public var engine: String
    public var promptTokens: Int
    public var completionTokens: Int
    public var cachedTokens: Int
    public var costUSD: Double
    public var priced: Bool
    public var recordedAt: Date

    public init(
        id: String = UUID().uuidString,
        runID: String,
        threadID: String,
        persona: String,
        model: String,
        engine: String,
        promptTokens: Int,
        completionTokens: Int,
        cachedTokens: Int,
        costUSD: Double,
        priced: Bool,
        recordedAt: Date = Date()
    ) {
        self.id = id
        self.runID = runID
        self.threadID = threadID
        self.persona = persona
        self.model = model
        self.engine = engine
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
        self.cachedTokens = cachedTokens
        self.costUSD = costUSD
        self.priced = priced
        self.recordedAt = recordedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id, runID, threadID, persona, model, engine
        case promptTokens, completionTokens, cachedTokens, costUSD, priced, recordedAt
    }
}

public struct ModelCostSummary: Codable, Sendable, Equatable, Identifiable {
    public var model: String
    public var runs: Int
    public var promptTokens: Int
    public var completionTokens: Int
    public var cachedTokens: Int
    public var costUSD: Double
    public var unpricedRuns: Int
    public var id: String { model }

    public init(model: String, runs: Int, promptTokens: Int, completionTokens: Int, cachedTokens: Int, costUSD: Double, unpricedRuns: Int) {
        self.model = model
        self.runs = runs
        self.promptTokens = promptTokens
        self.completionTokens = completionTokens
        self.cachedTokens = cachedTokens
        self.costUSD = costUSD
        self.unpricedRuns = unpricedRuns
    }
}

/// 成本报表(按周期汇总 + 按模型拆分 + 最近记录)。
public struct CostReport: Codable, Sendable, Equatable {
    public var period: String
    public var since: Date?
    public var generatedAt: Date
    public var budgetEnabled: Bool
    public var budgetUSD: Double
    public var spentUSD: Double
    public var remainingUSD: Double?
    public var runCount: Int
    public var pricedRunCount: Int
    public var unpricedRunCount: Int
    public var promptTokens: Int
    public var completionTokens: Int
    public var cachedTokens: Int
    public var byModel: [ModelCostSummary]
    public var recent: [CostRecord]

    public static let empty = CostReport(
        period: "daily", since: nil, generatedAt: Date(), budgetEnabled: false, budgetUSD: 0,
        spentUSD: 0, remainingUSD: nil, runCount: 0, pricedRunCount: 0, unpricedRunCount: 0,
        promptTokens: 0, completionTokens: 0, cachedTokens: 0, byModel: [], recent: []
    )

    public var isOverBudget: Bool {
        budgetEnabled && budgetUSD > 0 && spentUSD >= budgetUSD
    }

    public var budgetRatio: Double {
        guard budgetEnabled, budgetUSD > 0 else { return 0 }
        return min(1, max(0, spentUSD / budgetUSD))
    }

    public var periodLabel: String {
        switch period {
        case "daily": return "今日"
        case "monthly": return "本月"
        case "total": return "累计"
        default: return period
        }
    }

    public var summary: String {
        let budgetPart: String
        if budgetEnabled, budgetUSD > 0 {
            budgetPart = String(format: " / 预算 $%.2f · 剩余 $%.2f", budgetUSD, remainingUSD ?? 0)
        } else {
            budgetPart = budgetEnabled ? " · 未设上限" : " · 预算保护未启用"
        }
        return String(format: "%@ $%.4f%@ · %d 次运行 · %d tokens", periodLabel, spentUSD, budgetPart, runCount, promptTokens + completionTokens)
    }
}

/// JSONL 成本账本:默认 ~/Library/Application Support/HiveHarness/costs/ledger.jsonl。
public final class CostLedger: @unchecked Sendable {
    public static let relativePath = "costs/ledger.jsonl"
    public let directory: URL
    public let fileURL: URL
    private let lock = NSLock()

    public init(directory: URL? = nil) {
        let dir = directory ?? Self.defaultDirectory
        self.directory = dir
        self.fileURL = dir.appendingPathComponent("ledger.jsonl")
    }

    public static var defaultDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("HiveHarness/costs", isDirectory: true)
    }

    public func append(_ record: CostRecord) throws {
        lock.lock()
        defer { lock.unlock() }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        var data = try encoder.encode(record)
        data.append(0x0A)
        if !FileManager.default.fileExists(atPath: fileURL.path) {
            FileManager.default.createFile(atPath: fileURL.path, contents: nil)
        }
        let handle = try FileHandle(forWritingTo: fileURL)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: data)
    }

    public func loadRecords() -> [CostRecord] {
        lock.lock()
        defer { lock.unlock() }
        return loadRecordsLocked()
    }

    private func loadRecordsLocked() -> [CostRecord] {
        guard let data = try? Data(contentsOf: fileURL),
              let text = String(data: data, encoding: .utf8)
        else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var records: [CostRecord] = []
        for line in text.split(separator: "\n") {
            guard let lineData = line.data(using: .utf8),
                  let record = try? decoder.decode(CostRecord.self, from: lineData)
            else { continue }
            records.append(record)
        }
        return records
    }

    public func reset() throws {
        lock.lock()
        defer { lock.unlock() }
        if FileManager.default.fileExists(atPath: fileURL.path) {
            try FileManager.default.removeItem(at: fileURL)
        }
    }
}

/// N10a: 成本/预算 Governor(纯本地;价格表 + JSONL 账本 + 周期报表 + 预算判定)。
public struct CostGovernor: Sendable {
    public static let periods = ["daily", "monthly", "total"]

    public let configuration: CostSettings
    public let ledger: CostLedger
    public let priceTable: PriceTable
    public let calendar: Calendar

    public init(
        configuration: CostSettings,
        ledgerDirectory: URL? = nil,
        calendar: Calendar = .current
    ) {
        self.configuration = configuration
        self.ledger = CostLedger(directory: ledgerDirectory)
        self.priceTable = PriceTable(overrides: configuration.prices)
        self.calendar = calendar
    }

    public func costUSD(model: String, usage: LLMUsage) -> Double {
        var priced: Bool? = nil
        return costUSD(model: model, usage: usage, priced: &priced)
    }

    public func costUSD(model: String, usage: LLMUsage, priced: inout Bool?) -> Double {
        let price = priceTable.price(for: model)
        priced = price != nil
        guard let price else { return 0 }
        let prompt = max(0, usage.promptTokens)
        let completion = max(0, usage.completionTokens)
        let cached = min(max(0, usage.cachedTokens), prompt)
        let uncached = prompt - cached
        let cachedPrice = price.cachedInputPerMillion ?? price.inputPerMillion
        return (Double(uncached) * price.inputPerMillion
            + Double(cached) * cachedPrice
            + Double(completion) * price.outputPerMillion) / 1_000_000
    }

    public func record(
        runID: String, threadID: String, persona: String,
        model: String, engine: String, usage: LLMUsage, at: Date = Date(),
        costOverride: Double? = nil, pricedOverride: Bool? = nil
    ) throws -> CostRecord {
        var priced: Bool? = false
        let cost: Double
        let finalPriced: Bool
        if let costOverride {
            cost = costOverride
            finalPriced = pricedOverride ?? true
        } else {
            cost = costUSD(model: model, usage: usage, priced: &priced)
            finalPriced = priced ?? false
        }
        let record = CostRecord(
            runID: runID, threadID: threadID, persona: persona, model: model, engine: engine,
            promptTokens: usage.promptTokens, completionTokens: usage.completionTokens,
            cachedTokens: usage.cachedTokens, costUSD: cost, priced: finalPriced, recordedAt: at
        )
        try ledger.append(record)
        return record
    }

    /// 当前周期区间 [start, end);total 返回 (nil, nil)。
    public func periodRange(now: Date = Date()) -> (start: Date?, end: Date?) {
        switch configuration.period {
        case "daily":
            let start = calendar.startOfDay(for: now)
            return (start, calendar.date(byAdding: .day, value: 1, to: start))
        case "monthly":
            let comps = calendar.dateComponents([.year, .month], from: now)
            let start = calendar.date(from: comps)
            return (start, start.flatMap { calendar.date(byAdding: .month, value: 1, to: $0) })
        default:
            return (nil, nil)
        }
    }

    public func periodStart(now: Date = Date()) -> Date? {
        periodRange(now: now).start
    }

    private func inCurrentPeriod(_ record: CostRecord, now: Date) -> Bool {
        let (start, end) = periodRange(now: now)
        if let start, record.recordedAt < start { return false }
        if let end, record.recordedAt >= end { return false }
        return true
    }

    public func periodRecords(now: Date = Date()) -> [CostRecord] {
        ledger.loadRecords()
            .filter { inCurrentPeriod($0, now: now) }
            .sorted { $0.recordedAt < $1.recordedAt }
    }

    public func spentUSD(now: Date = Date()) -> Double {
        periodRecords(now: now).reduce(0) { $0 + $1.costUSD }
    }

    /// 有上限时返回剩余预算;未启用/未设上限返回 nil。
    public func remainingBudget(now: Date = Date()) -> Double? {
        guard configuration.enabled, configuration.budgetUSD > 0 else { return nil }
        return max(0, configuration.budgetUSD - spentUSD(now: now))
    }

    /// 运行前预算门禁:已用尽则抛 budgetExceeded;返回本轮可用预算(未设上限为 nil)。
    public func remainingBudgetForNewRun(now: Date = Date()) throws -> Double? {
        guard configuration.enabled, configuration.budgetUSD > 0 else { return nil }
        let spent = spentUSD(now: now)
        if spent >= configuration.budgetUSD {
            throw CostGovernorError.budgetExceeded(
                period: configuration.period, spentUSD: spent, budgetUSD: configuration.budgetUSD
            )
        }
        return configuration.budgetUSD - spent
    }

    public func report(now: Date = Date(), recentLimit: Int = 15) -> CostReport {
        let since = periodStart(now: now)
        let all = ledger.loadRecords()
        let records = all.filter { inCurrentPeriod($0, now: now) }
        let spent = records.reduce(0) { $0 + $1.costUSD }
        let budgetEnabled = configuration.enabled
        let budget = configuration.budgetUSD
        let remaining: Double? = (budgetEnabled && budget > 0) ? max(0, budget - spent) : nil
        var grouped: [String: [CostRecord]] = [:]
        for record in records {
            grouped[record.model, default: []].append(record)
        }
        let byModel: [ModelCostSummary] = grouped.map { model, list in
            ModelCostSummary(
                model: model,
                runs: list.count,
                promptTokens: list.reduce(0) { $0 + $1.promptTokens },
                completionTokens: list.reduce(0) { $0 + $1.completionTokens },
                cachedTokens: list.reduce(0) { $0 + $1.cachedTokens },
                costUSD: list.reduce(0) { $0 + $1.costUSD },
                unpricedRuns: list.filter { !$0.priced }.count
            )
        }.sorted { $0.costUSD == $1.costUSD ? $0.model < $1.model : $0.costUSD > $1.costUSD }
        return CostReport(
            period: configuration.period,
            since: since,
            generatedAt: now,
            budgetEnabled: budgetEnabled,
            budgetUSD: budget,
            spentUSD: spent,
            remainingUSD: remaining,
            runCount: records.count,
            pricedRunCount: records.filter(\.priced).count,
            unpricedRunCount: records.filter { !$0.priced }.count,
            promptTokens: records.reduce(0) { $0 + $1.promptTokens },
            completionTokens: records.reduce(0) { $0 + $1.completionTokens },
            cachedTokens: records.reduce(0) { $0 + $1.cachedTokens },
            byModel: byModel,
            recent: Array(records.sorted { $0.recordedAt > $1.recordedAt }.prefix(recentLimit))
        )
    }
}
