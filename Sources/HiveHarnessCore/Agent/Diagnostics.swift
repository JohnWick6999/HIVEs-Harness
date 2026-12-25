import Darwin
import Foundation

public enum DiagnosticSeverity: String, Codable, Sendable, Comparable {
    case error
    case warning
    case information
    case hint

    public var label: String {
        switch self {
        case .error: return "error"
        case .warning: return "warning"
        case .information: return "info"
        case .hint: return "hint"
        }
    }

    private var rank: Int {
        switch self {
        case .error: return 0
        case .warning: return 1
        case .information: return 2
        case .hint: return 3
        }
    }

    public static func < (lhs: DiagnosticSeverity, rhs: DiagnosticSeverity) -> Bool {
        lhs.rank < rhs.rank
    }
}

public struct DiagnosticItem: Codable, Sendable, Equatable, Identifiable {
    public let path: String
    /// 1-based
    public let line: Int
    /// 1-based
    public let column: Int
    public let severity: DiagnosticSeverity
    public let message: String
    public let source: String

    public var id: String { "\(path):\(line):\(column):\(severity.rawValue):\(message)" }

    public init(
        path: String, line: Int, column: Int, severity: DiagnosticSeverity,
        message: String, source: String = "lsp"
    ) {
        self.path = path
        self.line = line
        self.column = column
        self.severity = severity
        self.message = message
        self.source = source
    }
}

public struct DiagnosticsReport: Sendable, Equatable {
    public let items: [DiagnosticItem]
    public let filesChecked: Int
    public let provider: String
    public let durationMs: Int
    public let truncated: Bool
    public let error: String?

    public var errorCount: Int { items.filter { $0.severity == .error }.count }
    public var warningCount: Int { items.filter { $0.severity == .warning }.count }

    public init(
        items: [DiagnosticItem] = [],
        filesChecked: Int = 0,
        provider: String = "none",
        durationMs: Int = 0,
        truncated: Bool = false,
        error: String? = nil
    ) {
        self.items = items
        self.filesChecked = filesChecked
        self.provider = provider
        self.durationMs = durationMs
        self.truncated = truncated
        self.error = error
    }

    public func text(maxItems: Int = 30) -> String {
        if let error, items.isEmpty {
            return "诊断服务失败(\(provider)): \(error)"
        }
        let shown = Array(items.prefix(maxItems))
        var lines = [
            "诊断: \(errorCount) errors, \(warningCount) warnings · \(filesChecked) 文件 · \(provider) · \(durationMs)ms"
        ]
        if shown.isEmpty {
            lines.append("未发现诊断问题。")
        } else {
            for item in shown {
                lines.append("\(item.path):\(item.line):\(item.column): \(item.severity.label): \(item.message) [\(item.source)]")
            }
            if items.count > shown.count {
                lines.append("… 共 \(items.count) 条,已显示前 \(shown.count) 条")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// 自动诊断回填给模型的消息;无问题或无可用诊断服务时为 nil。
    public func modelFeedback(maxItems: Int = 12) -> String? {
        guard error == nil, !items.isEmpty else { return nil }
        return """
        [自动诊断] 刚写入/修改的 Swift 文件经 SourceKit-LSP 检查,结果如下。请在后续步骤中优先修复 error;若无法修复请说明原因。
        \(text(maxItems: maxItems))
        """
    }
}

public enum LSPDiagnosticsError: Error, LocalizedError, Equatable {
    case processFailed(String)
    case initializeFailed(String)
    case timedOut

    public var errorDescription: String? {
        switch self {
        case .processFailed(let message): return "无法启动 LSP: \(message)"
        case .initializeFailed(let message): return "LSP 初始化失败: \(message)"
        case .timedOut: return "LSP 诊断超时"
        }
    }
}

/// 本地 SourceKit-LSP 客户端:通过 stdio JSON-RPC 做 initialize / didOpen / publishDiagnostics。
/// 不做 workspace 索引持久化;只打开调用方指定的工作区 Swift 文件。
public struct LSPDiagnosticsClient: Sendable {
    public static let defaultSourceKitLSP = "/usr/bin/sourcekit-lsp"
    public static let defaultClangd = "/usr/bin/clangd"

    public let executablePath: String
    public let arguments: [String]
    public let languageID: String

    public init(
        executablePath: String = LSPDiagnosticsClient.defaultSourceKitLSP,
        arguments: [String] = [],
        languageID: String = "swift"
    ) {
        self.executablePath = executablePath
        self.arguments = arguments
        self.languageID = languageID
    }

    /// 同步阻塞;由 DiagnosticsService 在后台线程调用。
    public func diagnose(workspace: URL, files: [URL], timeout: TimeInterval = 20) throws -> [DiagnosticItem] {
        let root = WorkspaceCheckpointStore.realPath(workspace.path)
        let rootURL = URL(fileURLWithPath: root, isDirectory: true)
        var documents: [(uri: String, relative: String, text: String)] = []
        for file in files {
            let real = WorkspaceCheckpointStore.realPath(file.path)
            guard real.hasPrefix(root + "/") else { continue }
            let relative = String(real.dropFirst(root.count + 1))
            guard let text = try? String(contentsOfFile: real, encoding: .utf8) else { continue }
            let uri = URL(fileURLWithPath: real).absoluteString
            documents.append((uri, relative, text))
        }
        guard !documents.isEmpty else { return [] }

        let connection = LSPConnection(
            executablePath: executablePath,
            arguments: arguments,
            workspace: rootURL
        )
        try connection.start()
        defer { connection.close() }

        var initializeParams: [String: Any] = [
            "processId": Int(ProcessInfo.processInfo.processIdentifier),
            "rootUri": rootURL.absoluteString,
            "capabilities": [
                "workspace": ["configuration": false, "workspaceFolders": true],
                "textDocument": ["publishDiagnostics": ["relatedInformation": true]],
            ],
            "workspaceFolders": [["uri": rootURL.absoluteString, "name": rootURL.lastPathComponent]],
        ]
        initializeParams["clientInfo"] = ["name": "HiveHarness", "version": "0.1"]
        connection.send([
            "jsonrpc": "2.0", "id": 1, "method": "initialize", "params": initializeParams,
        ])
        let initializeResponse = try connection.waitForResponse(id: 1, timeout: timeout)
        if let error = initializeResponse["error"] as? [String: Any] {
            throw LSPDiagnosticsError.initializeFailed(String(describing: error))
        }
        connection.send(["jsonrpc": "2.0", "method": "initialized", "params": [:]])
        for (index, document) in documents.enumerated() {
            connection.send([
                "jsonrpc": "2.0",
                "method": "textDocument/didOpen",
                "params": [
                    "textDocument": [
                        "uri": document.uri,
                        "languageId": languageID,
                        "version": 1,
                        "text": document.text,
                    ],
                ],
            ])
            _ = index
        }

        let uriToRelative = Dictionary(uniqueKeysWithValues: documents.map { ($0.uri, $0.relative) })
        var latest: [String: [[String: Any]]] = [:]
        let overallDeadline = Date().addingTimeInterval(max(1, timeout))
        var quietDeadline: Date?
        while Date() < overallDeadline {
            if let quietDeadline, Date() >= quietDeadline { break }
            let remaining = overallDeadline.timeIntervalSinceNow
            guard let message = connection.readMessage(timeout: min(0.5, max(0.01, remaining))) else { continue }
            if let method = message["method"] as? String, let id = message["id"] {
                // 服务端请求:统一回 null,避免阻塞。
                connection.send(["jsonrpc": "2.0", "id": id, "result": NSNull()])
                _ = method
                continue
            }
            guard let method = message["method"] as? String else { continue }
            if method == "textDocument/publishDiagnostics",
               let params = message["params"] as? [String: Any],
               let uri = params["uri"] as? String,
               let diagnostics = params["diagnostics"] as? [[String: Any]] {
                latest[uri] = diagnostics
                if latest.count >= documents.count {
                    quietDeadline = Date().addingTimeInterval(0.35)
                }
            }
        }
        guard latest.count >= documents.count || !latest.isEmpty else {
            throw LSPDiagnosticsError.timedOut
        }

        var items: [DiagnosticItem] = []
        for (uri, diagnostics) in latest {
            guard let relative = uriToRelative[uri] else { continue }
            for raw in diagnostics {
                let range = raw["range"] as? [String: Any]
                let start = range?["start"] as? [String: Any]
                let line = (start?["line"] as? Int ?? 0) + 1
                let column = (start?["character"] as? Int ?? 0) + 1
                let severityRaw = raw["severity"] as? Int ?? 2
                let severity: DiagnosticSeverity
                switch severityRaw {
                case 1: severity = .error
                case 2: severity = .warning
                case 3: severity = .information
                default: severity = .hint
                }
                let message = raw["message"] as? String ?? ""
                let source = raw["source"] as? String ?? "lsp"
                items.append(DiagnosticItem(
                    path: relative, line: line, column: column,
                    severity: severity, message: message, source: source
                ))
            }
        }
        return items.sorted {
            if $0.path != $1.path { return $0.path < $1.path }
            if $0.line != $1.line { return $0.line < $1.line }
            if $0.column != $1.column { return $0.column < $1.column }
            return $0.severity < $1.severity
        }
    }
}

/// 最小 stdio JSON-RPC 传输(Content-Length framing + poll 超时)。
final class LSPConnection: @unchecked Sendable {
    let process = Process()
    private let stdinPipe = Pipe()
    private let stdoutPipe = Pipe()
    private let executablePath: String
    private let arguments: [String]
    private let workspace: URL
    private var buffer = Data()

    init(executablePath: String, arguments: [String], workspace: URL) {
        self.executablePath = executablePath
        self.arguments = arguments
        self.workspace = workspace
    }

    func start() throws {
        process.executableURL = URL(fileURLWithPath: executablePath)
        process.arguments = arguments
        process.currentDirectoryURL = workspace
        process.standardInput = stdinPipe
        process.standardOutput = stdoutPipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = stdinPipe
        do {
            try process.run()
        } catch {
            throw LSPDiagnosticsError.processFailed(error.localizedDescription)
        }
    }

    func send(_ object: [String: Any]) {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object)
        else { return }
        var frame = Data("Content-Length: \(data.count)\r\n\r\n".utf8)
        frame.append(data)
        try? stdinPipe.fileHandleForWriting.write(contentsOf: frame)
    }

    /// 发请求并等待同 id 的响应;期间的服务端请求自动回 null,通知丢弃。
    func waitForResponse(id: Int, timeout: TimeInterval) throws -> [String: Any] {
        let deadline = Date().addingTimeInterval(max(1, timeout))
        while Date() < deadline {
            let remaining = deadline.timeIntervalSinceNow
            guard let message = readMessage(timeout: min(0.5, max(0.01, remaining))) else { continue }
            if let responseID = message["id"] as? Int, responseID == id, message["method"] == nil {
                return message
            }
            if message["id"] != nil, message["method"] != nil {
                send(["jsonrpc": "2.0", "id": message["id"]!, "result": NSNull()])
            }
        }
        throw LSPDiagnosticsError.timedOut
    }

    func readMessage(timeout: TimeInterval) -> [String: Any]? {
        let deadline = Date().addingTimeInterval(max(0, timeout))
        let fd = stdoutPipe.fileHandleForReading.fileDescriptor
        while true {
            if let message = popMessage() { return message }
            let remaining = deadline.timeIntervalSinceNow
            if remaining <= 0 { return nil }
            var descriptor = pollfd(fd: fd, events: Int16(POLLIN), revents: 0)
            let rc = poll(&descriptor, 1, Int32(min(0.2, remaining) * 1_000))
            if rc < 0 {
                if errno == EINTR { continue }
                return nil
            }
            if rc == 0 { continue }
            if descriptor.revents & Int16(POLLNVAL) != 0 { return nil }
            // 使用 POSIX read 取"当前可用"字节:FileHandle.read(upToCount:) 在 pipe 上可能等待凑满长度而阻塞。
            var bytes = [UInt8](repeating: 0, count: 65_536)
            let count = Darwin.read(fd, &bytes, bytes.count)
            if count < 0 {
                if errno == EINTR || errno == EAGAIN { continue }
                return nil
            }
            if count == 0 { return nil }
            buffer.append(contentsOf: bytes[0..<count])
        }
    }

    private func popMessage() -> [String: Any]? {
        let separator = Data("\r\n\r\n".utf8)
        guard let headerRange = buffer.range(of: separator) else { return nil }
        let headerData = buffer.subdata(in: buffer.startIndex..<headerRange.lowerBound)
        guard let headers = String(data: headerData, encoding: .utf8) else { return nil }
        var contentLength: Int?
        for line in headers.components(separatedBy: "\r\n") {
            let pieces = line.split(separator: ":", maxSplits: 1).map(String.init)
            if pieces.count == 2, pieces[0].lowercased() == "content-length" {
                contentLength = Int(pieces[1].trimmingCharacters(in: .whitespaces))
            }
        }
        guard let length = contentLength, length >= 0 else { return nil }
        let bodyStart = headerRange.upperBound
        guard buffer.count >= buffer.distance(from: buffer.startIndex, to: bodyStart) + length else { return nil }
        let bodyEnd = buffer.index(bodyStart, offsetBy: length)
        let body = buffer.subdata(in: bodyStart..<bodyEnd)
        buffer.removeSubrange(buffer.startIndex..<bodyEnd)
        guard let object = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return nil }
        return object
    }

    func close() {
        send(["jsonrpc": "2.0", "id": 9_999, "method": "shutdown", "params": NSNull()])
        send(["jsonrpc": "2.0", "method": "exit", "params": NSNull()])
        try? stdinPipe.fileHandleForWriting.close()
        if process.isRunning {
            process.terminate()
            let deadline = Date().addingTimeInterval(1)
            while process.isRunning, Date() < deadline { usleep(20_000) }
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
    }
}

/// 诊断服务:当前支持工作区 Swift 文件(SourceKit-LSP),失败/不可用时返回错误报告而不抛出。
public struct DiagnosticsService: Sendable {
    public let executablePath: String
    public let timeout: TimeInterval
    public let maxFiles: Int

    public init(
        executablePath: String = LSPDiagnosticsClient.defaultSourceKitLSP,
        timeout: TimeInterval = 20,
        maxFiles: Int = 8
    ) {
        self.executablePath = executablePath
        self.timeout = timeout
        self.maxFiles = maxFiles
    }

    public func diagnose(workspace: URL, files: [URL], timeout overrideTimeout: TimeInterval? = nil) async -> DiagnosticsReport {
        let started = Date()
        let root = WorkspaceCheckpointStore.realPath(workspace.path)
        let swiftFiles = files.filter {
            WorkspaceCheckpointStore.realPath($0.path).hasPrefix(root + "/") && $0.pathExtension.lowercased() == "swift"
        }
        let limited = Array(swiftFiles.prefix(maxFiles))
        let provider: String
        if executablePath == LSPDiagnosticsClient.defaultSourceKitLSP {
            provider = "sourcekit-lsp"
        } else {
            provider = URL(fileURLWithPath: executablePath).lastPathComponent
        }
        guard !limited.isEmpty else {
            return DiagnosticsReport(
                filesChecked: 0, provider: "none",
                durationMs: Int(Date().timeIntervalSince(started) * 1000)
            )
        }
        guard FileManager.default.isExecutableFile(atPath: executablePath) else {
            return DiagnosticsReport(
                filesChecked: 0, provider: "unavailable",
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                error: "未找到 LSP 可执行文件: \(executablePath)"
            )
        }
        let client = LSPDiagnosticsClient(executablePath: executablePath)
        let timeout = overrideTimeout ?? self.timeout
        do {
            let items = try await Task.detached(priority: .userInitiated) {
                try client.diagnose(workspace: workspace, files: limited, timeout: timeout)
            }.value
            let sorted = items.sorted {
                if $0.path != $1.path { return $0.path < $1.path }
                if $0.line != $1.line { return $0.line < $1.line }
                if $0.column != $1.column { return $0.column < $1.column }
                return $0.severity < $1.severity
            }
            return DiagnosticsReport(
                items: Array(sorted.prefix(200)),
                filesChecked: limited.count,
                provider: provider,
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                truncated: sorted.count > 200
            )
        } catch {
            return DiagnosticsReport(
                filesChecked: limited.count,
                provider: provider,
                durationMs: Int(Date().timeIntervalSince(started) * 1000),
                error: error.localizedDescription
            )
        }
    }
}
