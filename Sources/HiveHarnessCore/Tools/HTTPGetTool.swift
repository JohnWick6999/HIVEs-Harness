import Foundation

/// 受审批保护的 HTTP GET 工具:用于天气、公共 API、文档等实时数据。
/// 只允许 http/https,拒绝本机/私网地址;响应截断,避免把超大页面塞进上下文。
public struct HTTPGetTool: Tool {
    public let name = "http_get"
    public let spec = ToolSpec(
        name: "http_get",
        description: """
        Fetch a public HTTP(S) URL for live data such as weather, APIs, or documentation. \
        Supports GET/POST/PUT/PATCH/DELETE with optional headers and body. Returns text \
        (truncated). Private/loopback hosts are rejected.
        """,
        parameters: [
            "type": AnyCodable("object"),
            "properties": AnyCodable([
                "url": [
                    "type": "string",
                    "description": "完整 http/https URL,例如 https://wttr.in/Yingkou?format=%l:+%c+%t+%w+%h",
                ],
                "method": [
                    "type": "string",
                    "enum": ["GET", "POST", "PUT", "PATCH", "DELETE"],
                ],
                "headers": ["type": "object"],
                "body": ["type": "string"],
            ]),
            "required": AnyCodable(["url"]),
        ]
    )

    private let session: URLSession
    private let redirectGuard: HTTPRedirectGuard
    private let dnsResolver: URLSafety.Resolver

    /// 默认使用带重定向守卫的新 URLSession;测试可传入带 URLProtocol 的 session,
    /// 但仍会继承相同的重定向守卫与 DNS 校验。
    public init(
        session: URLSession? = nil,
        dnsResolver: @escaping URLSafety.Resolver = URLSafety.systemResolver
    ) {
        let guardDelegate = HTTPRedirectGuard()
        self.redirectGuard = guardDelegate
        self.dnsResolver = dnsResolver
        let configuration = session?.configuration ?? .ephemeral
        self.session = URLSession(
            configuration: configuration,
            delegate: guardDelegate,
            delegateQueue: nil
        )
    }

    public func run(arguments: [String: AnyCodable]) async throws -> ToolResult {
        let raw = (arguments["url"]?.value as? String ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host?.lowercased(),
              !host.isEmpty
        else {
            throw ToolError.invalidArguments("http_get 需要完整的 http/https URL")
        }
        try await URLSafety.validate(url, dnsResolver: dnsResolver)

        let method = (arguments["method"]?.value as? String ?? "GET").uppercased()
        guard ["GET", "POST", "PUT", "PATCH", "DELETE"].contains(method) else {
            throw ToolError.invalidArguments("不支持的 HTTP method: \(method)")
        }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = 20
        request.setValue("HiveHarness/0.1 (macOS Agent)", forHTTPHeaderField: "User-Agent")
        request.setValue("text/plain, text/html;q=0.9, application/json;q=0.9, */*;q=0.5", forHTTPHeaderField: "Accept")
        if let headers = arguments["headers"]?.value as? [String: Any] {
            for (key, value) in headers.prefix(20) {
                guard !Self.blockedHeaders.contains(key.lowercased()) else {
                    throw ToolError.invalidArguments("http_get 不允许携带敏感请求头: \(key)")
                }
                if let text = value as? String {
                    request.setValue(text, forHTTPHeaderField: key)
                }
            }
        }
        if let body = arguments["body"]?.value as? String, !body.isEmpty {
            request.httpBody = Data(body.utf8)
            if request.value(forHTTPHeaderField: "Content-Type") == nil {
                request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
        }

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw ToolError.execution("非 HTTP 响应")
        }
        guard (200..<300).contains(http.statusCode) else {
            let body = String(data: data.prefix(2_000), encoding: .utf8) ?? ""
            throw ToolError.execution("HTTP \(http.statusCode): \(body)")
        }
        let text = String(data: data.prefix(256_000), encoding: .utf8)
            ?? String(data: data.prefix(256_000), encoding: .isoLatin1)
            ?? ""
        guard !text.isEmpty else {
            return ToolResult(text: "HTTP \(http.statusCode) 返回空响应")
        }
        let capped = String(text.prefix(16_000))
        return ToolResult(text: "HTTP \(http.statusCode) \(method) \(url.absoluteString)\n\n\(capped)")
    }

    /// 这些请求头可能携带凭据/伪造源站,默认禁止 http_get 外发。
    private static let blockedHeaders: Set<String> = [
        "authorization", "proxy-authorization", "cookie", "set-cookie",
        "host", "forwarded", "x-forwarded-for", "x-forwarded-host", "x-real-ip",
    ]
}
