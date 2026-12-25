import CryptoKit
import Foundation

public struct RepoSymbol: Codable, Sendable, Equatable, Hashable, Identifiable {
    public let name: String
    public let kind: String
    public let path: String
    public let line: Int
    public let language: String

    public var id: String { "\(path):\(line):\(kind):\(name)" }
}

public struct RepoFileSummary: Codable, Sendable, Equatable, Identifiable {
    public let path: String
    public let language: String
    public let lineCount: Int
    public let symbolCount: Int
    public let hash: String
    public var id: String { path }
}

public struct RepoIndexSnapshot: Sendable, Equatable {
    public let workspacePath: String
    public let files: [RepoFileSummary]
    public let symbols: [RepoSymbol]
    public let parsedFileCount: Int
    public let reusedFileCount: Int
    public let truncated: Bool
    public let generatedAt: Date

    public var fileCount: Int { files.count }
    public var symbolCount: Int { symbols.count }

    public var languageSummary: String {
        var counts: [String: Int] = [:]
        for file in files { counts[file.language, default: 0] += 1 }
        return counts.sorted { $0.value == $1.value ? $0.key < $1.key : $0.value > $1.value }
            .prefix(6)
            .map { "\($0.key):\($0.value)" }
            .joined(separator: ", ")
    }

    public var directorySummary: [(path: String, files: Int, symbols: Int)] {
        var map: [String: (Int, Int)] = [:]
        for file in files {
            let parts = file.path.split(separator: "/").map(String.init)
            let key: String
            if parts.count >= 3 { key = parts[0] + "/" + parts[1] }
            else if parts.count == 2 { key = parts[0] }
            else { key = "(root)" }
            let current = map[key] ?? (0, 0)
            map[key] = (current.0 + 1, current.1 + file.symbolCount)
        }
        return map.map { (path: $0.key, files: $0.value.0, symbols: $0.value.1) }
            .sorted { $0.files == $1.files ? $0.path < $1.path : $0.files > $1.files }
    }

    /// 上下文/工具用的有界仓库地图文本(以 `[仓库地图]` 开头)。
    public func renderMap(maxChars: Int = 4_000, maxSymbols: Int = 60) -> String {
        guard !files.isEmpty else { return "" }
        var lines: [String] = []
        lines.append("[仓库地图]")
        lines.append("工作区: \(URL(fileURLWithPath: workspacePath).lastPathComponent) · 文件 \(fileCount) · 符号 \(symbolCount) · 语言 \(languageSummary)")
        let dirs = directorySummary.prefix(8)
        if !dirs.isEmpty {
            lines.append("主要目录: " + dirs.map { "\($0.path)(\($0.files) files/\($0.symbols) sym)" }.joined(separator: ", "))
        }
        lines.append("关键符号:")
        var used = lines.joined(separator: "\n").count
        var shown = 0
        // 类型优先,再函数;同类型内按路径/行号。
        let typeKinds: Set<String> = ["class", "struct", "enum", "protocol", "actor", "extension", "interface", "trait", "type", "record"]
        let ordered = symbols.sorted { lhs, rhs in
            let lType = typeKinds.contains(lhs.kind)
            let rType = typeKinds.contains(rhs.kind)
            if lType != rType { return lType && !rType }
            if lhs.path != rhs.path { return lhs.path < rhs.path }
            return lhs.line < rhs.line
        }
        for symbol in ordered {
            guard shown < maxSymbols else { break }
            let row = "- \(symbol.path):\(symbol.line) \(symbol.kind) \(symbol.name)"
            if used + row.count + 1 > maxChars {
                lines.append("… 已按上下文预算截断;可用 repo_map / symbol_search 查询完整索引")
                break
            }
            lines.append(row)
            used += row.count + 1
            shown += 1
        }
        if shown == 0 {
            lines.append("(未发现可索引符号)")
        }
        return lines.joined(separator: "\n")
    }
}

/// N7a: 增量仓库地图/符号索引。进程内缓存按文件 hash 复用;重启后首次重建。
/// 纯本地只读;跳过隐藏/构建/依赖/二进制/大文件与越界 symlink。
public final class RepoIndexService: @unchecked Sendable {
    public static let shared = RepoIndexService()

    public static let maxFiles = 3_000
    public static let maxFileBytes = 512_000
    public static let maxDepth = 12
    public static let maxSymbolsPerFile = 80
    public static let ignoredDirectories: Set<String> = [
        ".git", ".build", ".swiftpm", "node_modules", "vendor", "dist", "build",
        "target", "Pods", "DerivedData", ".venv", "venv", ".next", ".gradle",
        "coverage", ".idea", "out",
    ]

    static let languageByExtension: [String: String] = [
        "swift": "swift",
        "ts": "typescript", "tsx": "typescript",
        "js": "javascript", "jsx": "javascript", "mjs": "javascript", "cjs": "javascript",
        "py": "python",
        "go": "go",
        "rs": "rust",
        "java": "java",
        "kt": "kotlin", "kts": "kotlin",
        "cs": "csharp",
        "c": "c", "h": "c",
        "cpp": "cpp", "cc": "cpp", "cxx": "cpp", "hpp": "cpp",
        "rb": "ruby",
        "php": "php",
        "sh": "shell", "bash": "shell",
    ]

    private struct CachedFile: Sendable {
        let hash: String
        let language: String
        let lineCount: Int
        let symbols: [RepoSymbol]
    }

    private let lock = NSLock()
    private var caches: [String: [String: CachedFile]] = [:]

    public init() {}

    public func snapshot(workspace: URL) -> RepoIndexSnapshot {
        lock.lock()
        defer { lock.unlock() }
        let rootPath = WorkspaceCheckpointStore.realPath(workspace.path)
        let root = URL(fileURLWithPath: rootPath)
        var previous = caches[rootPath] ?? [:]
        var next: [String: CachedFile] = [:]
        var files: [RepoFileSummary] = []
        var symbols: [RepoSymbol] = []
        var parsed = 0
        var reused = 0
        var truncated = false

        func walk(_ dir: URL, depth: Int) {
            guard depth <= Self.maxDepth, files.count < Self.maxFiles else {
                if depth > Self.maxDepth || files.count >= Self.maxFiles { truncated = true }
                return
            }
            guard let children = try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey],
                options: []
            ) else { return }
            for child in children.sorted(by: { $0.path < $1.path }) {
                if files.count >= Self.maxFiles { truncated = true; return }
                let name = child.lastPathComponent
                if name.hasPrefix(".") { continue }
                let values = try? child.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey])
                if values?.isSymbolicLink == true { continue }
                let real = WorkspaceCheckpointStore.realPath(child.path)
                guard real == rootPath || real.hasPrefix(rootPath + "/") else { continue }
                if values?.isDirectory == true {
                    if Self.ignoredDirectories.contains(name) { continue }
                    walk(child, depth: depth + 1)
                    continue
                }
                guard values?.isRegularFile == true else { continue }
                let ext = child.pathExtension.lowercased()
                guard let language = Self.languageByExtension[ext] else { continue }
                guard let data = try? Data(contentsOf: child), data.count <= Self.maxFileBytes,
                      !data.contains(0),
                      let text = String(data: data, encoding: .utf8)
                else { continue }
                let hash = WorkspaceCheckpointStore.sha256(data)
                let relative = String(real.dropFirst(rootPath.count + 1))
                let cached: CachedFile
                if let old = previous[relative], old.hash == hash {
                    cached = old
                    reused += 1
                } else {
                    let parsedSymbols = Self.extractSymbols(
                        text: text, path: relative, language: language
                    )
                    let lineCount = text.split(separator: "\n", omittingEmptySubsequences: false).count
                    cached = CachedFile(hash: hash, language: language, lineCount: lineCount, symbols: parsedSymbols)
                    parsed += 1
                }
                next[relative] = cached
                files.append(RepoFileSummary(
                    path: relative, language: cached.language, lineCount: cached.lineCount,
                    symbolCount: cached.symbols.count, hash: cached.hash
                ))
                symbols.append(contentsOf: cached.symbols)
            }
        }
        walk(root, depth: 0)
        caches[rootPath] = next
        files.sort { $0.path < $1.path }
        symbols.sort { $0.path == $1.path ? $0.line < $1.line : $0.path < $1.path }
        // 进程内按 workspace 路径缓存;不按数量淘汰,避免并发/多工作区时把当前 workspace 的增量缓存挤掉。
        return RepoIndexSnapshot(
            workspacePath: rootPath,
            files: files,
            symbols: symbols,
            parsedFileCount: parsed,
            reusedFileCount: reused,
            truncated: truncated,
            generatedAt: Date()
        )
    }

    // MARK: - 符号提取

    static func extractSymbols(text: String, path: String, language: String) -> [RepoSymbol] {
        var result: [RepoSymbol] = []
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
        let patterns = patterns(for: language)
        guard !patterns.isEmpty else { return [] }
        for (index, rawLine) in lines.enumerated() {
            if result.count >= maxSymbolsPerFile { break }
            let line = String(rawLine)
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed.hasPrefix("//") || trimmed.hasPrefix("#") || trimmed.hasPrefix("*") {
                continue
            }
            for pattern in patterns {
                guard let regex = pattern.regex else { continue }
                let range = NSRange(line.startIndex..<line.endIndex, in: line)
                if let match = regex.firstMatch(in: line, range: range),
                   match.numberOfRanges >= 2,
                   let nameRange = Range(
                    match.range(at: match.numberOfRanges >= 3 ? 2 : 1),
                    in: line
                   ) {
                    let name = String(line[nameRange])
                    if pattern.skipNames.contains(name) { continue }
                    var kind = pattern.kind
                    if pattern.kindFromFirstGroup, match.numberOfRanges >= 3,
                       let kindRange = Range(match.range(at: 1), in: line) {
                        kind = String(line[kindRange])
                    }
                    result.append(RepoSymbol(
                        name: name,
                        kind: kind,
                        path: path,
                        line: index + 1,
                        language: language
                    ))
                    break
                }
            }
        }
        return result
    }

    private struct SymbolPattern {
        let kind: String
        let regex: NSRegularExpression?
        let skipNames: Set<String>
        let kindFromFirstGroup: Bool
    }

    private static let swiftModifiers = #"(?:(?:@\w+(?:\([^)]*\))?|public|private|internal|fileprivate|open|final|indirect|nonisolated|static|class|mutating|override|convenience|required|dynamic|lazy|weak|unowned)\s+)*"#
    private static let commonModifiers = #"(?:(?:public|private|protected|internal|static|final|abstract|sealed|open|data|export|default|declare|async|readonly|extern|unsafe|const|virtual|override|partial)\s+)*"#

    private static func patterns(for language: String) -> [SymbolPattern] {
        func p(_ kind: String, _ pattern: String, skip: Set<String> = [], fromGroup: Bool = false) -> SymbolPattern {
            SymbolPattern(kind: kind, regex: try? NSRegularExpression(pattern: pattern), skipNames: skip, kindFromFirstGroup: fromGroup)
        }
        let keywords: Set<String> = ["func", "var", "let", "init", "subscript", "if", "for", "while", "switch", "return"]
        switch language {
        case "swift":
            return [
                p("type", "^\\s*" + swiftModifiers + #"(class|struct|enum|protocol|actor|extension)\s+([A-Za-z_][A-Za-z0-9_.]*)"#, skip: keywords, fromGroup: true),
                p("func", "^\\s*" + swiftModifiers + #"func\s+([A-Za-z_][A-Za-z0-9_]*)"#),
                p("typealias", "^\\s*" + swiftModifiers + #"typealias\s+([A-Za-z_][A-Za-z0-9_]*)"#),
            ]
        case "python":
            return [
                p("class", #"^\s*class\s+([A-Za-z_][A-Za-z0-9_]*)"#),
                p("func", #"^\s*(?:async\s+)?def\s+([A-Za-z_][A-Za-z0-9_]*)"#),
            ]
        case "typescript", "javascript":
            return [
                p("type", "^\\s*" + commonModifiers + #"(class|interface|enum|type)\s+([A-Za-z_$][A-Za-z0-9_$]*)"#, skip: keywords, fromGroup: true),
                p("func", "^\\s*" + commonModifiers + #"function\s+([A-Za-z_$][A-Za-z0-9_$]*)"#),
                p("function", #"^\s*(?:export\s+)?const\s+([A-Za-z_$][A-Za-z0-9_$]*)\s*=\s*(?:async\s*)?\("#),
            ]
        case "go":
            return [
                p("func", #"^\s*func\s+(?:\([^)]*\)\s*)?([A-Za-z_][A-Za-z0-9_]*)"#),
                p("type", #"^\s*type\s+([A-Za-z_][A-Za-z0-9_]*)"#),
            ]
        case "rust":
            return [
                p("type", #"^\s*(?:pub(?:\([^)]*\))?\s+)?(struct|enum|trait|impl)\s+([A-Za-z_][A-Za-z0-9_]*)"#, skip: keywords, fromGroup: true),
                p("func", #"^\s*(?:pub(?:\([^)]*\))?\s+)?(?:async\s+)?(?:unsafe\s+)?fn\s+([A-Za-z_][A-Za-z0-9_]*)"#),
            ]
        case "java", "kotlin", "csharp":
            return [
                p("type", "^\\s*" + commonModifiers + #"(class|interface|enum|record|object|struct)\s+([A-Za-z_][A-Za-z0-9_]*)"#, skip: keywords, fromGroup: true),
                p("func", "^\\s*" + commonModifiers + #"(?:fun|void|int|long|double|float|boolean|string|bool)\s+([A-Za-z_][A-Za-z0-9_]*)\s*\("#),
            ]
        case "ruby":
            return [
                p("type", #"^\s*(class|module)\s+([A-Za-z_][A-Za-z0-9_:]*)"#, fromGroup: true),
                p("func", #"^\s*def\s+([A-Za-z_][A-Za-z0-9_?!]*)"#),
            ]
        case "php":
            return [
                p("type", #"^\s*(?:abstract\s+|final\s+)?(class|interface|trait|enum)\s+([A-Za-z_][A-Za-z0-9_]*)"#, fromGroup: true),
                p("func", #"^\s*(?:(?:public|private|protected|static|abstract|final)\s+)*function\s+([A-Za-z_][A-Za-z0-9_]*)"#),
            ]
        case "c", "cpp":
            return [
                p("type", #"^\s*(?:typedef\s+)?(struct|class|enum|union)\s+([A-Za-z_][A-Za-z0-9_]*)"#, fromGroup: true),
                p("func", #"^\s*(?:[\w:*&<>]+\s+)+([A-Za-z_][A-Za-z0-9_]*)\s*\([^;]*\)\s*(?:const\s*)?\{"#),
            ]
        default:
            return []
        }
    }
}
