import Foundation

/// N7b: 本地诊断工具(SourceKit-LSP for Swift)。只读;错误/警告回填给模型。
public struct DiagnosticsTool: Tool {
    public var name: String { "diagnostics" }
    public let spec = ToolSpec(
        name: "diagnostics",
        description: "Run local Swift diagnostics (SourceKit-LSP) on workspace .swift files; returns errors/warnings with path:line:column. Read-only.",
        parameters: [
            "type": AnyCodable("object"),
            "properties": AnyCodable([
                "paths": [
                    "type": "array",
                    "items": ["type": "string"],
                    "description": "工作区相对 .swift 路径;省略则诊断最多 8 个已索引 Swift 文件",
                ],
            ]),
        ]
    )
    private let workspace: URL
    private let service: DiagnosticsService

    public init(workspace: URL, service: DiagnosticsService = DiagnosticsService()) {
        self.workspace = workspace
        self.service = service
    }

    public func run(arguments: [String: AnyCodable]) async throws -> ToolResult {
        let root = WorkspaceCheckpointStore.realPath(workspace.path)
        let rawPaths = arguments["paths"]?.value as? [String] ?? []
        var urls: [URL] = []
        if rawPaths.isEmpty {
            let snapshot = RepoIndexService.shared.snapshot(workspace: workspace)
            urls = snapshot.files.filter { $0.language == "swift" }.prefix(8)
                .map { workspace.appendingPathComponent($0.path) }
        } else {
            for raw in rawPaths.prefix(8) {
                let value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !value.isEmpty else { continue }
                let candidate = value.hasPrefix("/")
                    ? URL(fileURLWithPath: value)
                    : workspace.appendingPathComponent(value)
                let real = WorkspaceCheckpointStore.realPath(candidate.path)
                guard real == root || real.hasPrefix(root + "/") else {
                    throw ToolError.permissionDenied("diagnostics 只允许工作区内的路径: \(raw)")
                }
                guard URL(fileURLWithPath: real).pathExtension.lowercased() == "swift" else {
                    throw ToolError.invalidArguments("diagnostics 目前仅支持 .swift 文件(SourceKit-LSP): \(raw)")
                }
                urls.append(URL(fileURLWithPath: real))
            }
        }
        guard !urls.isEmpty else {
            return ToolResult(text: "没有可诊断的 .swift 文件(当前仅支持 SourceKit-LSP Swift 诊断)。")
        }
        let report = await service.diagnose(workspace: workspace, files: urls)
        return ToolResult(text: report.text(maxItems: 40), isError: report.error != nil)
    }
}
