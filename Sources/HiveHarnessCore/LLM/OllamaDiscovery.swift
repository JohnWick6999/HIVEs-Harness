import Foundation

/// 从本机 Ollama 发现的一个模型及其对 HIVE 有用的能力信息。
public struct OllamaModelInfo: Codable, Sendable, Equatable, Identifiable {
    public let name: String
    public let parameterSize: String
    public let quantization: String
    public let sizeBytes: Int64
    public let capabilities: [String]
    public let contextWindow: Int
    public let maxOutputTokens: Int

    public var id: String { name }

    public var supportsTools: Bool { capabilities.contains("tools") }
    public var supportsVision: Bool { capabilities.contains("vision") }

    /// 映射到 HIVE ModelConfig.capabilities 的能力标签。
    public var agentCapabilities: [String] {
        var result = ["chat"]
        if supportsTools { result.append("tools") }
        if supportsVision { result.append("vision") }
        return result
    }

    /// 生成一个稳定、文件名友好的 HIVE 模型 id(例如 ollama-qwen4-35b-a3b)。
    public var suggestedModelID: String {
        let base = name.lowercased()
            .replacingOccurrences(of: ":latest", with: "")
        let cleaned = base.map { character -> Character in
            if character.isLetter || character.isNumber { return character }
            return "-"
        }
        let collapsed = String(cleaned)
            .split(separator: "-", omittingEmptySubsequences: true)
            .joined(separator: "-")
        return "ollama-" + (collapsed.isEmpty ? "model" : collapsed)
    }

    public var suggestedDisplayName: String {
        let lower = name.lowercased()
        if lower.contains("qwen4") { return "Qwen4 35B-A3B（本地）" }
        if lower.contains("flint") { return "Flint 40B（本地）" }
        return "本地 · " + name.replacingOccurrences(of: ":latest", with: "")
    }

    public var capabilityText: String {
        var labels: [String] = []
        if supportsTools { labels.append("工具") }
        if supportsVision { labels.append("视觉") }
        if capabilities.contains("thinking") { labels.append("思考") }
        if labels.isEmpty { labels.append("对话") }
        return labels.joined(separator: " / ")
    }
}

public enum OllamaDiscoveryError: Error, LocalizedError, Equatable {
    case invalidBaseURL(String)
    case unreachable(String, String)
    case badStatus(Int)
    case invalidResponse(String)

    public var errorDescription: String? {
        switch self {
        case .invalidBaseURL(let value):
            return "Ollama 地址无效: \(value)"
        case .unreachable(let baseURL, let detail):
            return "无法连接本机 Ollama(\(baseURL)): \(detail)。请确认 Ollama 已启动(local-model status / launchctl list | grep ollama)。"
        case .badStatus(let code):
            return "Ollama 返回 HTTP \(code)"
        case .invalidResponse(let detail):
            return "Ollama 响应解析失败: \(detail)"
        }
    }
}

/// 本机 Ollama 模型发现:GET /api/tags + POST /api/show。
/// 只为用户显式触发的本地接入使用;不会向远程端点发请求。
public struct OllamaModelDiscovery: Sendable {
    public let baseURL: String

    public init(baseURL: String = "http://127.0.0.1:11434") {
        self.baseURL = baseURL
    }

    /// 规范化用户填入的端点:去尾部斜杠与 /v1,允许只填 host:port。
    public static func normalizedBaseURL(_ raw: String) -> String? {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        if !value.lowercased().hasPrefix("http://") && !value.lowercased().hasPrefix("https://") {
            value = "http://" + value
        }
        while value.hasSuffix("/") { value.removeLast() }
        if value.lowercased().hasSuffix("/v1") {
            value.removeLast(3)
            while value.hasSuffix("/") { value.removeLast() }
        }
        guard let url = URL(string: value),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty
        else { return nil }
        return value
    }

    public func discover(session: URLSession? = nil) async throws -> [OllamaModelInfo] {
        guard let root = Self.normalizedBaseURL(baseURL),
              let tagsURL = URL(string: "\(root)/api/tags")
        else {
            throw OllamaDiscoveryError.invalidBaseURL(baseURL)
        }
        let client: URLSession
        if let session {
            client = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 5
            configuration.timeoutIntervalForResource = 15
            client = URLSession(configuration: configuration)
        }

        var request = URLRequest(url: tagsURL)
        request.timeoutInterval = 5
        let tagsData: Data
        let tagsResponse: URLResponse
        do {
            (tagsData, tagsResponse) = try await client.data(for: request)
        } catch {
            throw OllamaDiscoveryError.unreachable(root, error.localizedDescription)
        }
        if let http = tagsResponse as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
            throw OllamaDiscoveryError.badStatus(http.statusCode)
        }
        guard let tagsJSON = try? JSONSerialization.jsonObject(with: tagsData) as? [String: Any],
              let tagModels = tagsJSON["models"] as? [[String: Any]]
        else {
            throw OllamaDiscoveryError.invalidResponse("缺少 models 数组")
        }

        var results: [OllamaModelInfo] = []
        for tag in tagModels {
            guard let name = tag["name"] as? String, !name.isEmpty else { continue }
            let details = tag["details"] as? [String: Any] ?? [:]
            let tagsCapabilities = tag["capabilities"] as? [String]
            let tagsContext = details["context_length"] as? Int

            // /api/show 能给出实际 serving_context_length、num_ctx 与 capabilities;
            // 失败时回退 tags 字段,不让单个 show 失败导致整次扫描失败。
            var show: [String: Any] = [:]
            if let showURL = URL(string: "\(root)/api/show") {
                var showRequest = URLRequest(url: showURL)
                showRequest.httpMethod = "POST"
                showRequest.timeoutInterval = 5
                showRequest.setValue("application/json", forHTTPHeaderField: "Content-Type")
                showRequest.httpBody = try? JSONSerialization.data(withJSONObject: ["model": name])
                if let (showData, showResponse) = try? await client.data(for: showRequest),
                   let http = showResponse as? HTTPURLResponse,
                   (200..<300).contains(http.statusCode),
                   let object = try? JSONSerialization.jsonObject(with: showData) as? [String: Any] {
                    show = object
                }
            }
            let showCapabilities = show["capabilities"] as? [String]
            let capabilities = showCapabilities ?? tagsCapabilities ?? ["completion"]
            let servingContext = show["serving_context_length"] as? Int
            let parameters = show["parameters"] as? String ?? ""
            let numCtx = Self.parseNumCtx(parameters)
            let modelInfo = show["model_info"] as? [String: Any] ?? [:]
            let infoContext = modelInfo.compactMap { key, value -> Int? in
                key.lowercased().contains("context_length") ? (value as? Int) : nil
            }.max()
            let context = max(1_024, servingContext ?? numCtx ?? tagsContext ?? infoContext ?? 32_768)
            let maxOutput = min(16_384, max(1_024, context / 4))

            results.append(OllamaModelInfo(
                name: name,
                parameterSize: details["parameter_size"] as? String ?? "?",
                quantization: details["quantization_level"] as? String ?? "?",
                sizeBytes: (tag["size"] as? NSNumber)?.int64Value ?? 0,
                capabilities: capabilities,
                contextWindow: context,
                maxOutputTokens: maxOutput
            ))
        }
        return results.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func parseNumCtx(_ parameters: String) -> Int? {
        for line in parameters.split(whereSeparator: { $0.isNewline }) {
            let parts = line.split(whereSeparator: { $0.isWhitespace })
            if parts.count >= 2, parts[0] == "num_ctx", let value = Int(parts[1]) {
                return value
            }
        }
        return nil
    }
}
