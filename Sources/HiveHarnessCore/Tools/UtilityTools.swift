import CryptoKit
import Foundation

// MARK: - Shared helpers

enum UtilityToolSupport {
    static func textArgument(
        _ arguments: [String: AnyCodable], textKey: String = "text", pathKey: String = "path",
        workspace: URL, policy: FileAccessPolicy, maxBytes: Int = 2_000_000
    ) throws -> String {
        if let raw = arguments[textKey]?.value as? String, !raw.isEmpty { return raw }
        if let rawPath = arguments[pathKey]?.value as? String, !rawPath.isEmpty {
            let url = try policy.resolveRead(rawPath, safePath: SafePath(workspace: workspace))
            let values = try url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
            guard values.isDirectory != true else { throw ToolError.invalidArguments("需要文件而不是目录: \(rawPath)") }
            if let size = values.fileSize, size > maxBytes {
                throw ToolError.invalidArguments("文件过大(>\(maxBytes / 1_000_000)MB): \(rawPath)")
            }
            let data = try Data(contentsOf: url)
            guard data.count <= maxBytes else { throw ToolError.invalidArguments("文件过大: \(rawPath)") }
            return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        }
        throw ToolError.invalidArguments("需要 \(textKey) 或 \(pathKey)")
    }

    static func truncated(_ text: String, limit: Int) -> String {
        if text.count <= limit { return text }
        return String(text.prefix(limit)) + "\n…(已截断，共 \(text.count) 字符)"
    }
}

// MARK: - calc

/// 安全算术计算器：递归下降解析，不执行任意代码。
public struct CalculatorTool: Tool {
    public let name = "calc"
    public let spec = ToolSpec(
        name: "calc",
        description: "Safely evaluate an arithmetic expression (no code execution). Supports + - * / % ^, parentheses, unary signs, sqrt/abs/round/floor/ceil/log/ln/sin/cos/tan/min/max, constants pi/e.",
        parameters: [
            "type": AnyCodable("object"),
            "properties": AnyCodable(["expression": ["type": "string", "description": "例如 (1+2)*3/4 或 sqrt(2)+max(1,5)"]]),
            "required": AnyCodable(["expression"]),
        ]
    )
    public init() {}

    public func run(arguments: [String: AnyCodable]) async throws -> ToolResult {
        guard let expression = arguments["expression"]?.value as? String,
              !expression.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ToolError.invalidArguments("calc 需要 expression")
        }
        var parser = CalculatorParser(expression)
        let value = try parser.parse()
        guard value.isFinite else { throw ToolError.execution("计算结果不是有限数值") }
        return ToolResult(text: CalculatorParser.format(value))
    }
}

private struct CalculatorParser {
    private let chars: [Character]
    private var index = 0
    private let source: String

    init(_ source: String) {
        self.source = source
        self.chars = Array(source)
    }

    static func format(_ value: Double) -> String {
        if value == value.rounded(), abs(value) < 1e15 { return String(format: "%.0f", value) }
        return String(format: "%.12g", value)
    }

    mutating func parse() throws -> Double {
        let value = try parseExpression()
        skipSpaces()
        guard index >= chars.count else { throw ToolError.invalidArguments("表达式在第 \(index + 1) 个字符附近无法解析") }
        return value
    }

    private mutating func skipSpaces() {
        while index < chars.count, chars[index].isWhitespace { index += 1 }
    }

    private mutating func peek() -> Character? {
        skipSpaces()
        return index < chars.count ? chars[index] : nil
    }

    private mutating func match(_ ch: Character) -> Bool {
        if peek() == ch { index += 1; return true }
        return false
    }

    private mutating func parseExpression() throws -> Double {
        var value = try parseTerm()
        while true {
            if match("+") { value += try parseTerm() }
            else if match("-") { value -= try parseTerm() }
            else { break }
        }
        return value
    }

    private mutating func parseTerm() throws -> Double {
        var value = try parseUnary()
        while true {
            if match("*") { value *= try parseUnary() }
            else if match("/") {
                let d = try parseUnary()
                guard d != 0 else { throw ToolError.execution("除数不能为 0") }
                value /= d
            } else if match("%") {
                let d = try parseUnary()
                guard d != 0 else { throw ToolError.execution("取模除数不能为 0") }
                value = value.truncatingRemainder(dividingBy: d)
            } else { break }
        }
        return value
    }

    private mutating func parseUnary() throws -> Double {
        if match("+") { return try parseUnary() }
        if match("-") { return -(try parseUnary()) }
        return try parsePower()
    }

    private mutating func parsePower() throws -> Double {
        let base = try parsePrimary()
        if match("^") {
            let exponent = try parseUnary()
            return pow(base, exponent)
        }
        return base
    }

    private mutating func parsePrimary() throws -> Double {
        skipSpaces()
        guard index < chars.count else { throw ToolError.invalidArguments("表达式不完整") }
        if match("(") {
            let v = try parseExpression()
            guard match(")") else { throw ToolError.invalidArguments("缺少右括号") }
            return v
        }
        if chars[index].isNumber || chars[index] == "." {
            var text = ""
            while index < chars.count, chars[index].isNumber || chars[index] == "." {
                text.append(chars[index]); index += 1
            }
            if index < chars.count, chars[index] == "e" || chars[index] == "E" {
                var exp = String(chars[index]); index += 1
                if index < chars.count, chars[index] == "+" || chars[index] == "-" { exp.append(chars[index]); index += 1 }
                var digits = ""
                while index < chars.count, chars[index].isNumber { digits.append(chars[index]); index += 1 }
                if !digits.isEmpty { text += exp + digits }
            }
            guard let value = Double(text) else { throw ToolError.invalidArguments("无效数字: \(text)") }
            return value
        }
        if chars[index].isLetter || chars[index] == "_" {
            var ident = ""
            while index < chars.count, chars[index].isLetter || chars[index].isNumber || chars[index] == "_" {
                ident.append(chars[index]); index += 1
            }
            let name = ident.lowercased()
            if name == "pi" { return Double.pi }
            if name == "e" { return M_E }
            guard match("(") else { throw ToolError.invalidArguments("未知标识符: \(ident)(可用 pi/e 或函数调用)") }
            var args: [Double] = []
            if !match(")") {
                repeat { args.append(try parseExpression()) } while match(",")
                guard match(")") else { throw ToolError.invalidArguments("函数 \(ident) 缺少右括号") }
            }
            return try applyFunction(name, args)
        }
        throw ToolError.invalidArguments("无法解析字符: \(chars[index])")
    }

    private func applyFunction(_ name: String, _ args: [Double]) throws -> Double {
        func one() throws -> Double {
            guard args.count == 1 else { throw ToolError.invalidArguments("\(name)() 需要 1 个参数") }
            return args[0]
        }
        switch name {
        case "sqrt": return sqrt(try one())
        case "abs": return abs(try one())
        case "round": return (try one()).rounded()
        case "floor": return floor(try one())
        case "ceil": return ceil(try one())
        case "log", "log10": return log10(try one())
        case "ln": return log(try one())
        case "sin": return sin(try one())
        case "cos": return cos(try one())
        case "tan": return tan(try one())
        case "min":
            guard args.count == 2 else { throw ToolError.invalidArguments("min() 需要 2 个参数") }
            return min(args[0], args[1])
        case "max":
            guard args.count == 2 else { throw ToolError.invalidArguments("max() 需要 2 个参数") }
            return max(args[0], args[1])
        default:
            throw ToolError.invalidArguments("未知函数: \(name)")
        }
    }
}

// MARK: - datetime

public struct DateTimeTool: Tool {
    public let name = "datetime"
    public let spec = ToolSpec(
        name: "datetime",
        description: "Get the current date/time. Optional IANA timezone (e.g. Asia/Shanghai) and format: iso8601 (default), date, time, unix, human.",
        parameters: [
            "type": AnyCodable("object"),
            "properties": AnyCodable([
                "timezone": ["type": "string", "description": "IANA 时区，如 Asia/Shanghai；缺省为系统时区"],
                "format": ["type": "string", "enum": ["iso8601", "date", "time", "unix", "human"]],
            ]),
            "required": AnyCodable([]),
        ]
    )
    private let dateProvider: @Sendable () -> Date

    public init(dateProvider: @escaping @Sendable () -> Date = { Date() }) {
        self.dateProvider = dateProvider
    }

    public func run(arguments: [String: AnyCodable]) async throws -> ToolResult {
        let now = dateProvider()
        let tzName = (arguments["timezone"]?.value as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let tz: TimeZone
        if let tzName, !tzName.isEmpty {
            guard let resolved = TimeZone(identifier: tzName) else {
                throw ToolError.invalidArguments("未知时区: \(tzName)(使用 IANA 名称，如 Asia/Shanghai)")
            }
            tz = resolved
        } else {
            tz = TimeZone.current
        }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = tz
        let format = (arguments["format"]?.value as? String ?? "iso8601").lowercased()
        let comps = cal.dateComponents([.year, .month, .day, .hour, .minute, .second, .weekday], from: now)
        let weekdayNames = ["", "Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        let weekday = weekdayNames[safe: comps.weekday ?? 0] ?? ""
        let text: String
        switch format {
        case "date":
            text = String(format: "%04d-%02d-%02d", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0)
        case "time":
            text = String(format: "%02d:%02d:%02d", comps.hour ?? 0, comps.minute ?? 0, comps.second ?? 0)
        case "unix":
            text = String(Int(now.timeIntervalSince1970))
        case "human":
            text = String(format: "%04d-%02d-%02d %02d:%02d:%02d %@ (%@, %@)", comps.year ?? 0, comps.month ?? 0, comps.day ?? 0, comps.hour ?? 0, comps.minute ?? 0, comps.second ?? 0, tz.identifier, weekday, tz.abbreviation(for: now) ?? "")
        default:
            let formatter = ISO8601DateFormatter()
            formatter.timeZone = tz
            formatter.formatOptions = [.withInternetDateTime]
            text = formatter.string(from: now)
        }
        return ToolResult(text: "\(text)\n(timezone: \(tz.identifier), weekday: \(weekday))")
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}

// MARK: - json_query

public struct JSONQueryTool: Tool {
    public let name = "json_query"
    public let spec = ToolSpec(
        name: "json_query",
        description: "Parse JSON (inline `json` or workspace `path`) and optionally select a value with a simple path: `a.b[0].c`, `items[2].id`, or empty for pretty JSON.",
        parameters: [
            "type": AnyCodable("object"),
            "properties": AnyCodable([
                "json": ["type": "string", "description": "JSON 文本(与 path 二选一)"],
                "path": ["type": "string", "description": "工作区 JSON 文件路径(与 json 二选一)"],
                "query": ["type": "string", "description": "简单路径，如 users[0].name；留空返回美化 JSON"],
            ]),
            "required": AnyCodable([]),
        ]
    )
    private let workspace: URL
    private let policy: FileAccessPolicy

    public init(workspace: URL, policy: FileAccessPolicy) {
        self.workspace = workspace
        self.policy = policy
    }

    public func run(arguments: [String: AnyCodable]) async throws -> ToolResult {
        let raw = try UtilityToolSupport.textArgument(arguments, textKey: "json", pathKey: "path", workspace: workspace, policy: policy, maxBytes: 2_000_000)
        guard let data = raw.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else {
            throw ToolError.invalidArguments("无效 JSON")
        }
        let query = (arguments["query"]?.value as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var selected: Any = object
        if !query.isEmpty {
            selected = try JSONQueryTool.select(query, from: object)
        }
        let output: String
        if JSONSerialization.isValidJSONObject(selected) {
            let options: JSONSerialization.WritingOptions = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            if let data = try? JSONSerialization.data(withJSONObject: selected, options: options),
               let text = String(data: data, encoding: .utf8) { output = text }
            else { output = String(describing: selected) }
        } else if let string = selected as? String {
            output = string
        } else if selected is NSNull {
            output = "null"
        } else {
            output = String(describing: selected)
        }
        return ToolResult(text: UtilityToolSupport.truncated(output, limit: 8_000))
    }

    static func select(_ query: String, from root: Any) throws -> Any {
        var current: Any = root
        var q = query
        if q.hasPrefix("$.") { q.removeFirst(2) }
        else if q.hasPrefix(".") { q.removeFirst() }
        guard !q.isEmpty else { return current }
        // tokenize: key | [index] | ["key"] / ['key']
        var i = q.startIndex
        while i < q.endIndex {
            if q[i] == "." { i = q.index(after: i); continue }
            if q[i] == "[" {
                guard let close = q[i...].firstIndex(of: "]") else { throw ToolError.invalidArguments("路径缺少 ]") }
                let inner = String(q[q.index(after: i)..<close]).trimmingCharacters(in: .whitespaces)
                i = q.index(after: close)
                if (inner.hasPrefix("\"") && inner.hasSuffix("\"")) || (inner.hasPrefix("'") && inner.hasSuffix("'")) {
                    let key = String(inner.dropFirst().dropLast())
                    guard let dict = current as? [String: Any], let value = dict[key] else { throw ToolError.execution("路径无匹配: \(query)") }
                    current = value
                } else if let idx = Int(inner) {
                    guard let arr = current as? [Any], idx >= 0, idx < arr.count else { throw ToolError.execution("数组索引越界或不是数组: \(query)") }
                    current = arr[idx]
                } else if inner == "#" || inner.lowercased() == "length" {
                    if let arr = current as? [Any] { current = arr.count }
                    else if let dict = current as? [String: Any] { current = dict.count }
                    else if let s = current as? String { current = s.count }
                    else { throw ToolError.execution("当前值没有长度: \(query)") }
                } else {
                    throw ToolError.invalidArguments("无法解析方括号: [\(inner)]")
                }
                continue
            }
            var key = ""
            while i < q.endIndex, q[i] != ".", q[i] != "[" { key.append(q[i]); i = q.index(after: i) }
            if key.isEmpty { continue }
            guard let dict = current as? [String: Any], let value = dict[key] else {
                throw ToolError.execution("路径无匹配: \(query)(缺少键 \(key))")
            }
            current = value
        }
        return current
    }
}

// MARK: - hash_text

public struct HashTextTool: Tool {
    public let name = "hash_text"
    public let spec = ToolSpec(
        name: "hash_text",
        description: "Compute a hex digest (sha256 default, sha1, md5) for inline text or a workspace file. Useful for checksums/verification.",
        parameters: [
            "type": AnyCodable("object"),
            "properties": AnyCodable([
                "text": ["type": "string", "description": "文本(与 path 二选一)"],
                "path": ["type": "string", "description": "工作区文件路径(与 text 二选一)"],
                "algorithm": ["type": "string", "enum": ["sha256", "sha1", "md5"]],
            ]),
            "required": AnyCodable([]),
        ]
    )
    private let workspace: URL
    private let policy: FileAccessPolicy

    public init(workspace: URL, policy: FileAccessPolicy) {
        self.workspace = workspace
        self.policy = policy
    }

    public func run(arguments: [String: AnyCodable]) async throws -> ToolResult {
        let data: Data
        if let raw = arguments["text"]?.value as? String, !raw.isEmpty {
            data = Data(raw.utf8)
        } else if let path = arguments["path"]?.value as? String, !path.isEmpty {
            let url = try policy.resolveRead(path, safePath: SafePath(workspace: workspace))
            let values = try url.resourceValues(forKeys: [.fileSizeKey, .isDirectoryKey])
            guard values.isDirectory != true else { throw ToolError.invalidArguments("需要文件而不是目录") }
            if let size = values.fileSize, size > 10_000_000 { throw ToolError.invalidArguments("文件过大(>10MB)") }
            data = try Data(contentsOf: url)
        } else {
            throw ToolError.invalidArguments("hash_text 需要 text 或 path")
        }
        let algorithm = (arguments["algorithm"]?.value as? String ?? "sha256").lowercased()
        let digest: String
        switch algorithm {
        case "sha256":
            digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        case "sha1":
            digest = Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
        case "md5":
            digest = Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
        default:
            throw ToolError.invalidArguments("不支持的算法: \(algorithm)(可选 sha256/sha1/md5)")
        }
        return ToolResult(text: "\(algorithm): \(digest)\nbytes: \(data.count)")
    }
}

// MARK: - diff_text

public struct DiffTextTool: Tool {
    public let name = "diff_text"
    public let spec = ToolSpec(
        name: "diff_text",
        description: "Produce a unified-style line diff between two texts (`a`,`b`) or workspace files (`path_a`,`path_b`).",
        parameters: [
            "type": AnyCodable("object"),
            "properties": AnyCodable([
                "a": ["type": "string", "description": "旧文本"],
                "b": ["type": "string", "description": "新文本"],
                "path_a": ["type": "string", "description": "旧文件路径(与 a/b 二选一)"],
                "path_b": ["type": "string", "description": "新文件路径"],
            ]),
            "required": AnyCodable([]),
        ]
    )
    private let workspace: URL
    private let policy: FileAccessPolicy

    public init(workspace: URL, policy: FileAccessPolicy) {
        self.workspace = workspace
        self.policy = policy
    }

    public func run(arguments: [String: AnyCodable]) async throws -> ToolResult {
        let oldText: String
        let newText: String
        if let a = arguments["a"]?.value as? String, let b = arguments["b"]?.value as? String {
            oldText = a; newText = b
        } else if let pa = arguments["path_a"]?.value as? String, let pb = arguments["path_b"]?.value as? String {
            oldText = try UtilityToolSupport.textArgument(["path": AnyCodable(pa)], textKey: "a", pathKey: "path", workspace: workspace, policy: policy)
            newText = try UtilityToolSupport.textArgument(["path": AnyCodable(pb)], textKey: "b", pathKey: "path", workspace: workspace, policy: policy)
        } else {
            throw ToolError.invalidArguments("diff_text 需要 a/b 或 path_a/path_b")
        }
        let diff = Self.unified(oldText, newText)
        if diff.isEmpty { return ToolResult(text: "无差异(行内容相同)") }
        return ToolResult(text: UtilityToolSupport.truncated(diff, limit: 12_000))
    }

    static func unified(_ old: String, _ new: String) -> String {
        if old == new { return "" }
        let a = old.components(separatedBy: "\n")
        let b = new.components(separatedBy: "\n")
        // 限制规模，避免 O(n*m) 过大；超大输入退化为逐行替换。
        if a.count * b.count > 4_000_000 {
            var out = "--- a\n+++ b\n"
            let n = max(a.count, b.count)
            for i in 0..<n {
                if i < a.count, i < b.count, a[i] == b[i] { out += "  \(a[i])\n" }
                else {
                    if i < a.count { out += "- \(a[i])\n" }
                    if i < b.count { out += "+ \(b[i])\n" }
                }
            }
            return out
        }
        // LCS DP
        let n = a.count, m = b.count
        var dp = Array(repeating: Array(repeating: 0, count: m + 1), count: n + 1)
        if n > 0, m > 0 {
            for i in stride(from: n - 1, through: 0, by: -1) {
                for j in stride(from: m - 1, through: 0, by: -1) {
                    dp[i][j] = a[i] == b[j] ? dp[i + 1][j + 1] + 1 : max(dp[i + 1][j], dp[i][j + 1])
                }
            }
        }
        var ops: [(Character, String)] = []
        var i = 0, j = 0
        while i < n, j < m {
            if a[i] == b[j] { ops.append((" ", a[i])); i += 1; j += 1 }
            else if dp[i + 1][j] >= dp[i][j + 1] { ops.append(("-", a[i])); i += 1 }
            else { ops.append(("+", b[j])); j += 1 }
        }
        while i < n { ops.append(("-", a[i])); i += 1 }
        while j < m { ops.append(("+", b[j])); j += 1 }
        var out = "--- a\n+++ b\n@@ -1,\(n) +1,\(m) @@\n"
        for (sign, line) in ops { out += "\(sign)\(line)\n" }
        return out
    }
}

// MARK: - regex

public struct RegexTool: Tool {
    public let name = "regex"
    public let spec = ToolSpec(
        name: "regex",
        description: "Match or replace regex in text (`text` or workspace `path`). mode=match returns matches and groups; mode=replace returns replaced text (supply `replacement`, supports $1 style groups).",
        parameters: [
            "type": AnyCodable("object"),
            "properties": AnyCodable([
                "pattern": ["type": "string"],
                "mode": ["type": "string", "enum": ["match", "replace"]],
                "text": ["type": "string"],
                "path": ["type": "string"],
                "replacement": ["type": "string"],
                "case_insensitive": ["type": "boolean"],
                "multiline": ["type": "boolean"],
                "dot_matches_newlines": ["type": "boolean"],
                "limit": ["type": "integer", "description": "match 模式最多返回数量，默认 20"],
            ]),
            "required": AnyCodable(["pattern"]),
        ]
    )
    private let workspace: URL
    private let policy: FileAccessPolicy

    public init(workspace: URL, policy: FileAccessPolicy) {
        self.workspace = workspace
        self.policy = policy
    }

    public func run(arguments: [String: AnyCodable]) async throws -> ToolResult {
        guard let pattern = arguments["pattern"]?.value as? String, !pattern.isEmpty else {
            throw ToolError.invalidArguments("regex 需要 pattern")
        }
        let text = try UtilityToolSupport.textArgument(arguments, workspace: workspace, policy: policy)
        var options: NSRegularExpression.Options = []
        if arguments["case_insensitive"]?.value as? Bool == true { options.insert(.caseInsensitive) }
        if arguments["multiline"]?.value as? Bool == true { options.insert(.anchorsMatchLines) }
        if arguments["dot_matches_newlines"]?.value as? Bool == true { options.insert(.dotMatchesLineSeparators) }
        let regex: NSRegularExpression
        do { regex = try NSRegularExpression(pattern: pattern, options: options) }
        catch { throw ToolError.invalidArguments("无效正则: \(error.localizedDescription)") }
        let ns = text as NSString
        let full = NSRange(location: 0, length: ns.length)
        let mode = (arguments["mode"]?.value as? String ?? "match").lowercased()
        if mode == "replace" {
            let replacement = arguments["replacement"]?.value as? String ?? ""
            let result = regex.stringByReplacingMatches(in: text, options: [], range: full, withTemplate: replacement)
            return ToolResult(text: UtilityToolSupport.truncated(result, limit: 12_000))
        }
        let limit = min(200, max(1, arguments["limit"]?.value as? Int ?? 20))
        let matches = regex.matches(in: text, options: [], range: full)
        guard !matches.isEmpty else { return ToolResult(text: "无匹配(\(matches.count) 个)") }
        var lines: [String] = ["共 \(matches.count) 个匹配" + (matches.count > limit ? "，显示前 \(limit) 个" : "")]
        for (idx, match) in matches.prefix(limit).enumerated() {
            let whole = ns.substring(with: match.range)
            lines.append("[\(idx + 1)] \(whole) @ \(match.range.location)")
            for group in 1..<match.numberOfRanges {
                if let r = Range(match.range(at: group), in: text) {
                    lines.append("    $\(group): \(text[r])")
                }
            }
        }
        return ToolResult(text: UtilityToolSupport.truncated(lines.joined(separator: "\n"), limit: 12_000))
    }
}
