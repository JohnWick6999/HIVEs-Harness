import Foundation

/// 可选在线增强工具（默认关闭）：数据会离开本机发给所选 provider。
/// - Jina Reader: `web_extract` 读取网页正文（可免 Key，可选 Bearer）
/// - Tavily: `web_extract` + `online_search`（需用户自己的 API Key；Key 只从 Keychain 传入）
public typealias OnlineHTTPTransport = @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)
public typealias OnlineURLValidator = @Sendable (URL) async throws -> Void

enum OnlineToolSupport {
    static let userAgent = "HiveHarness/0.1 (macOS Agent; online tools opt-in)"
    static let maxTargetBytes = 3_000_000

    static func defaultTransport() -> OnlineHTTPTransport {
        { request in
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse else {
                throw ToolError.execution("在线工具响应无效")
            }
            return (data, http)
        }
    }

    static func publicValidator() -> OnlineURLValidator {
        { url in
            guard url.scheme?.lowercased() == "https" || url.scheme?.lowercased() == "http" else {
                throw ToolError.invalidArguments("在线工具需要 http/https URL")
            }
            guard let host = url.host, !host.isEmpty else { throw ToolError.invalidArguments("URL 缺少主机") }
            // 本机/私网地址不发送给在线 provider；同时校验 DNS 结果。
            try await URLSafety.validate(url)
        }
    }

    static func validateTarget(_ raw: String, validator: OnlineURLValidator) async throws -> URL {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            throw ToolError.invalidArguments("web_extract 需要完整的 http/https URL")
        }
        guard url.user == nil, url.password == nil else { throw ToolError.invalidArguments("URL 不允许携带用户名/密码") }
        try await validator(url)
        return url
    }

    static func decode(_ data: Data, status: Int, bodyLimit: Int = 400) throws -> String {
        let text = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        guard (200..<300).contains(status) else {
            throw ToolError.execution("在线服务返回 HTTP \(status): \(text.prefix(bodyLimit))")
        }
        return text
    }

    static func truncate(_ text: String, limit: Int) -> String {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.count <= limit { return cleaned }
        return String(cleaned.prefix(limit)) + "\n…(已截断，共 \(cleaned.count) 字符)"
    }
}

/// `web_extract`: 提取公网网页的可读正文。Jina Reader(默认，可免 Key)或 Tavily(需 Key)。
public struct WebExtractTool: Tool {
    public let name = "web_extract"
    public let spec = ToolSpec(
        name: "web_extract",
        description: "Extract readable main content from a public web page via an opt-in online provider (Jina Reader or Tavily). Sends the URL to the configured provider; requires online tools enabled. For local/private URLs use http_get or read_file instead.",
        parameters: [
            "type": AnyCodable("object"),
            "properties": AnyCodable([
                "url": ["type": "string", "description": "公网 http/https URL"],
                "max_chars": ["type": "integer", "description": "返回正文字符上限(500-20000，默认 8000)"],
            ]),
            "required": AnyCodable(["url"]),
        ]
    )
    public let provider: String
    public let apiKey: String
    private let transport: OnlineHTTPTransport
    private let validator: OnlineURLValidator
    private let endpointOverride: String

    public init(
        provider: String,
        apiKey: String = "",
        endpoint: String = "",
        transport: OnlineHTTPTransport? = nil,
        validator: OnlineURLValidator? = nil
    ) {
        let resolvedProvider = provider.lowercased() == "tavily" ? "tavily" : "jina"
        self.provider = resolvedProvider
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        // 仅接受 provider 官方 HTTPS 主机；其它端点一律忽略（防 Key 被自定义端点带走）。
        let trimmedEndpoint = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        let officialHost = resolvedProvider == "tavily" ? "api.tavily.com" : "r.jina.ai"
        if let u = URL(string: trimmedEndpoint), u.scheme == "https", u.host == officialHost {
            self.endpointOverride = trimmedEndpoint
        } else {
            self.endpointOverride = ""
        }
        self.transport = transport ?? OnlineToolSupport.defaultTransport()
        self.validator = validator ?? OnlineToolSupport.publicValidator()
    }

    public func run(arguments: [String: AnyCodable]) async throws -> ToolResult {
        guard let rawURL = arguments["url"]?.value as? String else {
            throw ToolError.invalidArguments("web_extract 需要 url")
        }
        let target = try await OnlineToolSupport.validateTarget(rawURL, validator: validator)
        let maxChars = min(20_000, max(500, arguments["max_chars"]?.value as? Int ?? 8_000))
        if provider == "tavily" {
            guard !apiKey.isEmpty else {
                throw ToolError.permissionDenied("Tavily 在线工具需要 API Key：请到 设置 → 工具 → 在线增强 填写（只存 Keychain）")
            }
            let base = endpointOverride.isEmpty ? "https://api.tavily.com" : endpointOverride.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard let endpoint = URL(string: base + "/extract") else { throw ToolError.invalidArguments("在线端点无效") }
            var request = URLRequest(url: endpoint)
            request.httpMethod = "POST"
            request.timeoutInterval = 30
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
            request.setValue(OnlineToolSupport.userAgent, forHTTPHeaderField: "User-Agent")
            request.httpBody = try JSONSerialization.data(withJSONObject: ["urls": [target.absoluteString]])
            let (data, response) = try await transport(request)
            let text = try OnlineToolSupport.decode(data, status: response.statusCode)
            guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any] else {
                throw ToolError.execution("Tavily 返回无法解析的响应")
            }
            if let results = json["results"] as? [[String: Any]], let first = results.first {
                let content = (first["raw_content"] as? String) ?? (first["content"] as? String) ?? ""
                if !content.isEmpty {
                    return ToolResult(text: "来源: \(target.absoluteString) (via Tavily)\n\n" + OnlineToolSupport.truncate(content, limit: maxChars))
                }
            }
            if let failed = json["failed_results"] as? [[String: Any]], let first = failed.first {
                let reason = (first["error"] as? String) ?? (first["content"] as? String) ?? "提取失败"
                throw ToolError.execution("Tavily 提取失败: \(reason.prefix(400))")
            }
            throw ToolError.execution("Tavily 未返回正文")
        }
        // Jina Reader: https://r.jina.ai/<url>
        let base = endpointOverride.isEmpty ? "https://r.jina.ai/" : endpointOverride
        let normalizedBase = base.hasSuffix("/") ? base : base + "/"
        guard let endpoint = URL(string: normalizedBase + target.absoluteString) else {
            throw ToolError.invalidArguments("Jina Reader 端点无效")
        }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "GET"
        request.timeoutInterval = 35
        request.setValue("text/plain", forHTTPHeaderField: "Accept")
        request.setValue(OnlineToolSupport.userAgent, forHTTPHeaderField: "User-Agent")
        if !apiKey.isEmpty { request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await transport(request)
        let text = try OnlineToolSupport.decode(data, status: response.statusCode)
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw ToolError.execution("Jina Reader 返回空内容")
        }
        return ToolResult(text: "来源: \(target.absoluteString) (via Jina Reader)\n\n" + OnlineToolSupport.truncate(text, limit: maxChars))
    }
}

/// `online_search`: 可选的在线搜索（Tavily）。需用户自己的 API Key；默认关闭。
public struct OnlineSearchTool: Tool {
    public let name = "online_search"
    public let spec = ToolSpec(
        name: "online_search",
        description: "Search the public web via the opt-in Tavily provider; returns titles, URLs and snippets. Requires online tools enabled + a Tavily API key. The local `web_search` tool requires no key.",
        parameters: [
            "type": AnyCodable("object"),
            "properties": AnyCodable([
                "query": ["type": "string"],
                "limit": ["type": "integer", "description": "1-10，默认 5"],
            ]),
            "required": AnyCodable(["query"]),
        ]
    )
    private let apiKey: String
    private let transport: OnlineHTTPTransport
    private let endpointOverride: String

    public init(apiKey: String, endpoint: String = "", transport: OnlineHTTPTransport? = nil) {
        self.apiKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedEndpoint = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        if let u = URL(string: trimmedEndpoint), u.scheme == "https", u.host == "api.tavily.com" {
            self.endpointOverride = trimmedEndpoint
        } else {
            self.endpointOverride = ""
        }
        self.transport = transport ?? OnlineToolSupport.defaultTransport()
    }

    public func run(arguments: [String: AnyCodable]) async throws -> ToolResult {
        guard !apiKey.isEmpty else {
            throw ToolError.permissionDenied("Tavily 在线搜索需要 API Key：请到 设置 → 工具 → 在线增强 填写（只存 Keychain）")
        }
        let query = (arguments["query"]?.value as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { throw ToolError.invalidArguments("online_search 需要 query") }
        let limit = min(10, max(1, arguments["limit"]?.value as? Int ?? 5))
        let base = endpointOverride.isEmpty ? "https://api.tavily.com" : endpointOverride.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let endpoint = URL(string: base + "/search") else { throw ToolError.invalidArguments("在线端点无效") }
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 30
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        request.setValue(OnlineToolSupport.userAgent, forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONSerialization.data(withJSONObject: [
            "query": query, "max_results": limit, "search_depth": "basic",
        ])
        let (data, response) = try await transport(request)
        let text = try OnlineToolSupport.decode(data, status: response.statusCode)
        guard let json = try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any],
              let results = json["results"] as? [[String: Any]] else {
            throw ToolError.execution("Tavily 搜索返回无法解析的响应")
        }
        guard !results.isEmpty else { return ToolResult(text: "Tavily 未返回搜索结果") }
        var lines: [String] = []
        for (i, item) in results.prefix(limit).enumerated() {
            let title = (item["title"] as? String) ?? "(无标题)"
            let url = (item["url"] as? String) ?? ""
            let snippet = ((item["content"] as? String) ?? "").replacingOccurrences(of: "\n", with: " ")
            lines.append("[\(i + 1)] \(title)\n\(url)\n\(snippet.prefix(500))")
        }
        return ToolResult(text: OnlineToolSupport.truncate(lines.joined(separator: "\n\n"), limit: 10_000))
    }
}
