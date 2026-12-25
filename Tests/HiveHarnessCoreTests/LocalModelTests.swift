import Foundation
@testable import HiveHarnessCore
import Testing

final class LocalModelMockURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private func localModelSession() -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [LocalModelMockURLProtocol.self]
    return URLSession(configuration: config)
}

private func requestBody(_ request: URLRequest) -> [String: Any] {
    var data = request.httpBody ?? Data()
    if data.isEmpty, let stream = request.httpBodyStream {
        stream.open()
        defer { stream.close() }
        var buffer = [UInt8](repeating: 0, count: 4096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(buffer, count: count)
        }
    }
    return (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
}

private let localTagsPayload = """
{
  "models": [
    {
      "name": "qwen4-35b-a3b:latest",
      "size": 37138647802,
      "details": {"parameter_size": "56.4B", "quantization_level": "Q4_K_M", "context_length": 1048576},
      "capabilities": ["tools", "thinking", "completion", "vision"]
    },
    {
      "name": "flint:latest",
      "size": 25051773440,
      "details": {"parameter_size": "39.8B", "quantization_level": "Q4_K_M", "context_length": 262144},
      "capabilities": ["tools", "thinking", "completion"]
    }
  ]
}
"""

@Suite("本地 Ollama 模型接入", .serialized)
struct LocalModelTests {
    @Test("发现本机模型: 上下文/能力/显示名/模型 id")
    func discoveryParsesTagsAndShow() async throws {
        let session = localModelSession()
        LocalModelMockURLProtocol.handler = { request in
            let path = request.url?.path ?? ""
            if path == "/api/tags" {
                let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (response, Data(localTagsPayload.utf8))
            }
            if path == "/api/show" {
                let body = requestBody(request)
                let model = body["model"] as? String ?? ""
                let isQwen = model.contains("qwen4")
                let json: [String: Any] = [
                    "capabilities": isQwen ? ["tools", "thinking", "completion", "vision"] : ["tools", "thinking", "completion"],
                    "serving_context_length": 262144,
                    "parameters": "num_ctx                        262144\nnum_predict                    -1",
                    "model_info": [isQwen ? "qwen4exp.context_length" : "flint.context_length": 1048576],
                ]
                let data = try JSONSerialization.data(withJSONObject: json)
                let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (response, data)
            }
            throw URLError(.badURL)
        }
        defer { LocalModelMockURLProtocol.handler = nil }

        let models = try await OllamaModelDiscovery(baseURL: "http://127.0.0.1:11434/v1").discover(session: session)
        #expect(models.count == 2)
        let qwen = try #require(models.first { $0.name == "qwen4-35b-a3b:latest" })
        #expect(qwen.supportsTools)
        #expect(qwen.supportsVision)
        #expect(qwen.capabilityText.contains("视觉"))
        #expect(qwen.contextWindow == 262_144)
        #expect(qwen.maxOutputTokens == 16_384)
        #expect(qwen.suggestedModelID == "ollama-qwen4-35b-a3b")
        #expect(qwen.suggestedDisplayName == "Qwen4 35B-A3B（本地）")
        #expect(qwen.agentCapabilities == ["chat", "tools", "vision"])
        #expect(qwen.parameterSize == "56.4B")

        let flint = try #require(models.first { $0.name == "flint:latest" })
        #expect(flint.supportsTools)
        #expect(!flint.supportsVision)
        #expect(flint.contextWindow == 262_144)
        #expect(flint.suggestedModelID == "ollama-flint")
        #expect(flint.agentCapabilities == ["chat", "tools"])
        #expect(models.first?.name == "flint:latest", "discovery sorts by name")
    }

    @Test("端点规范化与 num_ctx 解析")
    func baseURLNormalization() {
        #expect(OllamaModelDiscovery.normalizedBaseURL("http://127.0.0.1:11434/") == "http://127.0.0.1:11434")
        #expect(OllamaModelDiscovery.normalizedBaseURL("http://127.0.0.1:11434/v1/") == "http://127.0.0.1:11434")
        #expect(OllamaModelDiscovery.normalizedBaseURL("127.0.0.1:11434") == "http://127.0.0.1:11434")
        #expect(OllamaModelDiscovery.normalizedBaseURL("") == nil)
        #expect(OllamaModelDiscovery.parseNumCtx("num_ctx 8192\nnum_predict -1") == 8_192)
        #expect(OllamaModelDiscovery.parseNumCtx("temperature 0.7") == nil)
    }

    @Test("LocalOllamaClient 使用 provider 自定义 localhost 端点与可选 token")
    func localClientUsesProviderHost() async throws {
        let session = localModelSession()
        let box = RequestBox()
        LocalModelMockURLProtocol.handler = { request in
            box.set(request)
            let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (response, Data(#"{"choices":[{"message":{"content":"本地回复"}}]}"#.utf8))
        }
        defer { LocalModelMockURLProtocol.handler = nil }

        let client = LocalOllamaClient(
            model: "flint:latest",
            temperature: 0.2,
            host: "http://127.0.0.1:11435/v1",
            apiKey: "local-test-token",
            session: session
        )
        let response = try await client.chat(messages: [.text(.user, "hi")], tools: nil)
        #expect(response.content == "本地回复")
        let request = try #require(box.get())
        #expect(request.url?.absoluteString == "http://127.0.0.1:11435/v1/chat/completions")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer local-test-token")
        let body = requestBody(request)
        #expect(body["model"] as? String == "flint:latest")
    }

    @Test("本地模型上下文解析: qwen4/flint 262144")
    func contextResolverLocal() {
        #expect(ModelContextResolver.contextWindow(for: "qwen4-35b-a3b:latest") == 262_144)
        #expect(ModelContextResolver.contextWindow(for: "flint") == 262_144)
    }

    @Test("Ollama 不可达时返回可操作错误")
    func unreachableError() async {
        let session = localModelSession()
        LocalModelMockURLProtocol.handler = { _ in throw URLError(.cannotConnectToHost) }
        defer { LocalModelMockURLProtocol.handler = nil }
        do {
            _ = try await OllamaModelDiscovery(baseURL: "http://127.0.0.1:11434").discover(session: session)
            Issue.record("expected discovery to fail")
        } catch let error as OllamaDiscoveryError {
            #expect(error.errorDescription?.contains("无法连接") == true)
        } catch {
            Issue.record("unexpected error: \(error)")
        }
    }
}
