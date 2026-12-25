import Foundation

public struct PinnedHTTPResponse: Sendable, Equatable {
    public let statusCode: Int
    public let body: Data
    public let finalURL: URL
    public let headers: [String: String]
}

public enum PinnedHTTPError: Error, LocalizedError, Equatable {
    case curlUnavailable(String)
    case commandFailed(exitCode: Int32, message: String)
    case invalidRedirect(String)
    case tooManyRedirects

    public var errorDescription: String? {
        switch self {
        case .curlUnavailable(let path):
            return "找不到 /usr/bin/curl,无法执行固定 IP 的 HTTP 请求: \(path)"
        case .commandFailed(let code, let message):
            return "http_get 请求失败(exit \(code)): \(message)"
        case .invalidRedirect(let target):
            return "重定向目标无效: \(target)"
        case .tooManyRedirects:
            return "重定向次数过多(最多 5 次)"
        }
    }
}

/// N5: 把 HTTP 连接固定到已校验的 DNS 地址。
///
/// 使用系统 curl 的 `--resolve host:port:ip` 把 URL 的 host 直接映射到单一公网 IP,
/// 同时保留原始 URL host 用于 Host/SNI/证书校验。每次请求与每个重定向目标都重新做
/// URLSafety 校验并重新解析/固定;禁用环境代理(`--noproxy *`),避免绕过固定目标。
public struct PinnedHTTPClient: Sendable {
    public let dnsResolver: URLSafety.Resolver
    public let curlPath: String

    public init(
        dnsResolver: @escaping URLSafety.Resolver = URLSafety.systemResolver,
        curlPath: String = "/usr/bin/curl"
    ) {
        self.dnsResolver = dnsResolver
        self.curlPath = curlPath
    }

    /// 测试用:检查 curl 参数是否包含固定 IP 与禁代理,且不带 --location/force。
    static func curlArguments(
        url: URL,
        method: String,
        headers: [String: String],
        hasBody: Bool,
        resolveHost: String?,
        timeout: TimeInterval,
        headerFile: String,
        outputFile: String,
        bodyFile: String?
    ) -> [String] {
        var args: [String] = [
            "--silent", "--show-error",
            "--max-time", String(Int(max(1, timeout))),
            "--connect-timeout", String(Int(min(10, max(1, timeout)))),
            "--proto", "=http,https",
            "--noproxy", "*",
            "--request", method,
            "--dump-header", headerFile,
            "--output", outputFile,
            "--write-out", "%{http_code}",
        ]
        if let resolveHost {
            args += ["--resolve", resolveHost]
        }
        if hasBody, let bodyFile {
            args += ["--data-binary", "@" + bodyFile]
        }
        for (key, value) in headers.sorted(by: { $0.key < $1.key }) {
            args += ["--header", "\(key): \(value)"]
        }
        args.append(url.absoluteString)
        return args
    }

    public func fetch(
        method: String,
        url: URL,
        headers: [String: String],
        body: Data?,
        timeout: TimeInterval = 20,
        maxRedirects: Int = 5
    ) async throws -> PinnedHTTPResponse {
        guard FileManager.default.isExecutableFile(atPath: curlPath) else {
            throw PinnedHTTPError.curlUnavailable(curlPath)
        }
        var currentURL = url
        var currentMethod = method
        var currentHeaders = headers
        var currentBody = body
        var redirectCount = 0

        while true {
            let addresses = try await URLSafety.validateAndResolve(currentURL, dnsResolver: dnsResolver)
            // 优先 IPv4(兼容性最好);都必须是公网地址(已验证)。
            let chosen = addresses.first(where: { !$0.contains(":") }) ?? addresses[0]
            let host = (currentURL.host ?? "").lowercased()
            let port = currentURL.port ?? (currentURL.scheme?.lowercased() == "https" ? 443 : 80)
            let resolveHost: String?
            if host.contains(":") || isIPLiteral(host) {
                // URL 已是 IP 字面量,host 即固定目标;无需 --resolve。
                resolveHost = nil
            } else {
                let encodedAddress = chosen.contains(":") ? "[\(chosen)]" : chosen
                resolveHost = "\(host):\(port):\(encodedAddress)"
            }
            let result = try runCurl(
                url: currentURL,
                method: currentMethod,
                headers: currentHeaders,
                body: currentBody,
                resolveHost: resolveHost,
                timeout: timeout
            )
            let headersLower = result.headers
            let status = result.statusCode
            if (301...308).contains(status),
               let location = headersLower["location"], !location.isEmpty {
                guard redirectCount < maxRedirects else { throw PinnedHTTPError.tooManyRedirects }
                redirectCount += 1
                guard let next = URL(string: location, relativeTo: currentURL)?.absoluteURL else {
                    throw PinnedHTTPError.invalidRedirect(location)
                }
                guard let scheme = next.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
                    throw PinnedHTTPError.invalidRedirect(location)
                }
                // 先校验再进入下一轮(下一轮还会再次 validateAndResolve 并 pin)。
                try await URLSafety.validate(next, dnsResolver: dnsResolver)
                if status == 303 || ((status == 301 || status == 302) && currentMethod != "GET" && currentMethod != "HEAD") {
                    currentMethod = "GET"
                    currentBody = nil
                    currentHeaders.removeValue(forKey: "Content-Type")
                    currentHeaders.removeValue(forKey: "content-type")
                }
                currentURL = next
                continue
            }
            return PinnedHTTPResponse(
                statusCode: status,
                body: result.body,
                finalURL: currentURL,
                headers: headersLower
            )
        }
    }

    private struct CurlResult {
        let statusCode: Int
        let body: Data
        let headers: [String: String]
    }

    private func runCurl(
        url: URL,
        method: String,
        headers: [String: String],
        body: Data?,
        resolveHost: String?,
        timeout: TimeInterval
    ) throws -> CurlResult {
        let base = FileManager.default.temporaryDirectory
            .appendingPathComponent("hive-pinned-http-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: base) }
        let headerFile = base.appendingPathComponent("headers")
        let bodyFile = base.appendingPathComponent("response")
        let statusFile = base.appendingPathComponent("status")
        let errorFile = base.appendingPathComponent("stderr")
        var requestBodyFile: URL?
        if let body, !body.isEmpty {
            let file = base.appendingPathComponent("request-body")
            try body.write(to: file, options: .atomic)
            requestBodyFile = file
        }
        FileManager.default.createFile(atPath: headerFile.path, contents: nil)
        FileManager.default.createFile(atPath: bodyFile.path, contents: nil)
        FileManager.default.createFile(atPath: statusFile.path, contents: nil)
        FileManager.default.createFile(atPath: errorFile.path, contents: nil)

        let args = Self.curlArguments(
            url: url,
            method: method,
            headers: headers,
            hasBody: requestBodyFile != nil,
            resolveHost: resolveHost,
            timeout: timeout,
            headerFile: headerFile.path,
            outputFile: bodyFile.path,
            bodyFile: requestBodyFile?.path
        )
        let process = Process()
        process.executableURL = URL(fileURLWithPath: curlPath)
        process.arguments = args
        let statusHandle = try FileHandle(forWritingTo: statusFile)
        let errorHandle = try FileHandle(forWritingTo: errorFile)
        process.standardOutput = statusHandle
        process.standardError = errorHandle
        process.standardInput = FileHandle.nullDevice
        // 清掉代理环境,确保 --noproxy 之外不存在隐式代理/凭据注入。
        var env = ProcessInfo.processInfo.environment
        for key in ["http_proxy", "https_proxy", "all_proxy", "HTTP_PROXY", "HTTPS_PROXY", "ALL_PROXY"] {
            env.removeValue(forKey: key)
        }
        process.environment = env

        let semaphore = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in semaphore.signal() }
        do {
            try process.run()
        } catch {
            try? statusHandle.close()
            try? errorHandle.close()
            throw PinnedHTTPError.commandFailed(exitCode: -1, message: error.localizedDescription)
        }
        let waited = semaphore.wait(timeout: .now() + timeout + 5)
        if waited == .timedOut {
            process.terminate()
            _ = semaphore.wait(timeout: .now() + 2)
            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        }
        try? statusHandle.close()
        try? errorHandle.close()
        let statusText = (try? String(contentsOf: statusFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let stderr = (try? String(contentsOf: errorFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let exitCode: Int32 = waited == .timedOut ? -1 : process.terminationStatus
        if waited == .timedOut {
            throw PinnedHTTPError.commandFailed(exitCode: -1, message: "timeout after \(Int(timeout))s")
        }
        let status = Int(statusText).flatMap { $0 > 0 ? $0 : nil } ?? 0
        if exitCode != 0 || status == 0 {
            throw PinnedHTTPError.commandFailed(exitCode: exitCode, message: stderr.isEmpty ? "curl error (status \(statusText))" : stderr)
        }
        let bodyData = (try? Data(contentsOf: bodyFile)) ?? Data()
        let rawHeaders = (try? String(contentsOf: headerFile, encoding: .isoLatin1)) ?? ""
        return CurlResult(statusCode: status, body: bodyData, headers: parseHeaders(rawHeaders))
    }

    private func parseHeaders(_ raw: String) -> [String: String] {
        var result: [String: String] = [:]
        let blocks = raw.components(separatedBy: "\r\n\r\n").filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard let last = blocks.last else { return result }
        for line in last.components(separatedBy: "\r\n").dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            if !key.isEmpty { result[key] = value }
        }
        return result
    }

    private func isIPLiteral(_ host: String) -> Bool {
        if host.contains(":") { return true }
        let parts = host.split(separator: ".")
        guard parts.count == 4 else { return false }
        return parts.allSatisfy { Int($0).map { (0...255).contains($0) } ?? false }
    }
}
