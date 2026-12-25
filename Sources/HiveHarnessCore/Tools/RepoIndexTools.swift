import Foundation

/// 只读仓库地图工具:返回有界 repo map(主要目录 + 关键符号)。
public struct RepoMapTool: Tool {
    public var name: String { "repo_map" }
    public let spec = ToolSpec(
        name: "repo_map",
        description: "Return a bounded repo map (directories + key symbols with file:line). Read-only; use symbol_search for a specific name.",
        parameters: [
            "type": AnyCodable("object"),
            "properties": AnyCodable([:]),
        ]
    )
    private let workspace: URL

    public init(workspace: URL) { self.workspace = workspace }

    public func run(arguments: [String: AnyCodable]) async throws -> ToolResult {
        let snapshot = RepoIndexService.shared.snapshot(workspace: workspace)
        let maxChars = min(20_000, max(1_000, arguments["max_chars"]?.value as? Int ?? 8_000))
        let maxSymbols = min(300, max(1, arguments["max_symbols"]?.value as? Int ?? 120))
        let map = snapshot.renderMap(maxChars: maxChars, maxSymbols: maxSymbols)
        if map.isEmpty {
            return ToolResult(text: "仓库地图为空:当前工作区没有可索引的源码文件。")
        }
        return ToolResult(text: map)
    }
}

/// 只读符号搜索:按名称/路径子串查定义位置。
public struct SymbolSearchTool: Tool {
    public var name: String { "symbol_search" }
    public let spec = ToolSpec(
        name: "symbol_search",
        description: "Search indexed workspace symbols (types/functions) by name or path; returns file:line kind name. Read-only.",
        parameters: [
            "type": AnyCodable("object"),
            "properties": AnyCodable([
                "query": ["type": "string"],
            ]),
            "required": AnyCodable(["query"]),
        ]
    )
    private let workspace: URL

    public init(workspace: URL) { self.workspace = workspace }

    public func run(arguments: [String: AnyCodable]) async throws -> ToolResult {
        let query = (arguments["query"]?.value as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { throw ToolError.invalidArguments("symbol_search 需要 query") }
        let kind = (arguments["kind"]?.value as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let limit = min(100, max(1, arguments["limit"]?.value as? Int ?? 20))
        let snapshot = RepoIndexService.shared.snapshot(workspace: workspace)
        let lowered = query.lowercased()
        let matched = snapshot.symbols.filter { symbol in
            if !kind.isEmpty {
                if kind == "type" {
                    let typeKinds: Set<String> = ["class", "struct", "enum", "protocol", "actor", "extension", "interface", "trait", "type", "record"]
                    guard typeKinds.contains(symbol.kind) else { return false }
                } else if symbol.kind != kind {
                    return false
                }
            }
            return symbol.name.lowercased().contains(lowered) || symbol.path.lowercased().contains(lowered)
        }.sorted { lhs, rhs in
            let lPrefix = lhs.name.lowercased().hasPrefix(lowered)
            let rPrefix = rhs.name.lowercased().hasPrefix(lowered)
            if lPrefix != rPrefix { return lPrefix && !rPrefix }
            if lhs.name != rhs.name { return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending }
            return lhs.path == rhs.path ? lhs.line < rhs.line : lhs.path < rhs.path
        }
        guard !matched.isEmpty else {
            return ToolResult(text: "未找到匹配「\(query)」的符号(已索引 \(snapshot.fileCount) 个文件 / \(snapshot.symbolCount) 个符号)。")
        }
        let rows = matched.prefix(limit).map { "- \($0.path):\($0.line) \($0.kind) \($0.name)" }
        var text = rows.joined(separator: "\n")
        if matched.count > limit { text += "\n… 共 \(matched.count) 个匹配,已显示前 \(limit) 个" }
        return ToolResult(text: text)
    }
}
