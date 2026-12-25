import Foundation
import Network

public enum ServeHTTPResponse: Sendable {
    case response(HTTPResponse)
    case stream(contentType: String = "application/x-ndjson; charset=utf-8", body: AsyncThrowingStream<String, Error>)
}

public struct HeadlessRunRequest: Codable, Sendable, Equatable {
    public var message: String
    public var persona: String?
    public var threadID: String?
    public var maxRounds: Int?

    public init(message: String, persona: String? = nil, threadID: String? = nil, maxRounds: Int? = nil) {
        self.message = message
        self.persona = persona
        self.threadID = threadID
        self.maxRounds = maxRounds
    }

    private enum CodingKeys: String, CodingKey {
        case message, persona
        case threadID = "thread_id"
        case maxRounds = "max_rounds"
    }
}

/// `hive serve` 路由:只读 chat(默认)或需 Bearer token 的受控 sandbox。
/// 非交互 HTTP 没有审批回调 → approval-gated 工具一律拒绝;沙箱写/白名单命令按 N1 策略执行。
public struct ServeRouter: Sendable {
    public let mode: HeadlessMode
    public let token: String?
    public let workspace: URL
    public let runner: HeadlessRunner

    public init(mode: HeadlessMode, token: String? = nil, workspace: URL, runner: HeadlessRunner) {
        self.mode = mode
        self.token = token?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.workspace = workspace
        self.runner = runner
    }

    public var requiresToken: Bool {
        mode == .sandbox || !(token ?? "").isEmpty
    }

    public func handle(_ request: HTTPRequest) async -> ServeHTTPResponse {
        let path = request.path
        if request.method == "GET", path == "/health" {
            return .response(HTTPResponse.json([
                "ok": true,
                "service": "hive",
                "version": "0.1",
                "mode": mode.rawValue,
                "read_only": mode == .chat,
                "auth_required": requiresToken,
                "workspace": workspace.lastPathComponent,
            ]))
        }
        if path == "/v1/run" || path == "/v1/run/stream" {
            guard request.method == "POST" else {
                return .response(HTTPResponse.error("method not allowed", status: 405, type: "invalid_request_error"))
            }
            guard authorized(request) else {
                let message = (mode == .sandbox && (token ?? "").isEmpty)
                    ? "sandbox serve 需要先配置 --token 或 HIVE_SERVE_TOKEN"
                    : "缺少或无效的 Authorization: Bearer token"
                let status = (mode == .sandbox && (token ?? "").isEmpty) ? 403 : 401
                return .response(HTTPResponse.error(message, status: status, type: "authentication_error"))
            }
            let payload: HeadlessRunRequest
            do {
                payload = try JSONDecoder().decode(HeadlessRunRequest.self, from: request.body)
            } catch {
                return .response(HTTPResponse.error("请求体需为 JSON: {message, persona?, thread_id?, max_rounds?}", status: 400))
            }
            let message = payload.message.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !message.isEmpty, message.count <= 50_000 else {
                return .response(HTTPResponse.error("message 不能为空且不超过 50000 字符", status: 400))
            }
            if let persona = payload.persona, persona.count > 100 {
                return .response(HTTPResponse.error("persona 过长", status: 400))
            }
            if let thread = payload.threadID, thread.count > 100 {
                return .response(HTTPResponse.error("thread_id 过长", status: 400))
            }
            if let rounds = payload.maxRounds, !(1...40).contains(rounds) {
                return .response(HTTPResponse.error("max_rounds 必须在 1...40", status: 400))
            }
            if path == "/v1/run/stream" {
                let body = makeEventStream(payload)
                return .stream(body: body)
            }
            do {
                let outcome = try await runner.run(
                    message: message,
                    persona: payload.persona,
                    threadID: payload.threadID,
                    maxRounds: payload.maxRounds
                )
                return .response(HTTPResponse.json(HeadlessJSON.outcome(outcome)))
            } catch {
                return .response(HTTPResponse.error(error.localizedDescription, status: 500, type: "server_error"))
            }
        }
        return .response(HTTPResponse.error("not found", status: 404))
    }

    private func authorized(_ request: HTTPRequest) -> Bool {
        let configured = token ?? ""
        if configured.isEmpty {
            // 只读 chat 允许无 token 的本机 loopback 访问;sandbox 必须 token。
            return mode == .chat
        }
        let header = request.headers["authorization"] ?? ""
        return header == "Bearer \(configured)"
    }

    private func makeEventStream(_ payload: HeadlessRunRequest) -> AsyncThrowingStream<String, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let outcome = try await runner.run(
                        message: payload.message,
                        persona: payload.persona,
                        threadID: payload.threadID,
                        maxRounds: payload.maxRounds,
                        onEvent: { event in
                            if let object = HeadlessJSON.event(event),
                               let line = HeadlessJSON.line(object) {
                                continuation.yield(line + "\n")
                            }
                        }
                    )
                    if let line = HeadlessJSON.line(HeadlessJSON.outcome(outcome)) {
                        continuation.yield(line + "\n")
                    }
                    continuation.finish()
                } catch {
                    if let line = HeadlessJSON.line(HeadlessJSON.error(error.localizedDescription)) {
                        continuation.yield(line + "\n")
                    }
                    continuation.finish()
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

private enum HeadlessServerEvent: Sendable {
    case ready
    case failed(String)
    case cancelled
}

/// 极简 loopback HTTP/1.1 服务器(仅 127.0.0.1;单请求单连接;NDJSON 流式)。
public actor HeadlessHTTPServer {
    public typealias Handler = @Sendable (HTTPRequest) async -> ServeHTTPResponse

    private var listener: NWListener?
    private let handler: Handler
    private let queue = DispatchQueue(label: "com.hiveharness.headless.server")

    public init(handler: @escaping Handler) {
        self.handler = handler
    }

    public func start(port: UInt16) async throws -> UInt16 {
        if let listener, let bound = listener.port?.rawValue { return bound }
        stop()
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredInterfaceType = .loopback
        let listener: NWListener
        do {
            if port == 0 {
                listener = try NWListener(using: parameters)
            } else {
                guard let nwPort = NWEndpoint.Port(rawValue: port) else {
                    throw GatewayError.invalidPort(port)
                }
                listener = try NWListener(using: parameters, on: nwPort)
            }
        } catch {
            throw GatewayError.startFailed(error.localizedDescription)
        }
        let events = AsyncStream<HeadlessServerEvent> { continuation in
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready: continuation.yield(.ready)
                case .failed(let error): continuation.yield(.failed(error.localizedDescription))
                case .cancelled: continuation.yield(.cancelled)
                default: break
                }
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            Task { await self?.handle(connection) }
        }
        self.listener = listener
        listener.start(queue: queue)
        for await event in events {
            switch event {
            case .ready:
                return listener.port?.rawValue ?? port
            case .failed(let message):
                self.listener = nil
                throw GatewayError.startFailed(message)
            case .cancelled:
                self.listener = nil
                throw GatewayError.startFailed("listener cancelled")
            }
        }
        throw GatewayError.startFailed("listener 结束")
    }

    public func stop() {
        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil
    }

    public var isRunning: Bool { listener != nil }
    public var boundPort: UInt16? { listener?.port?.rawValue }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 1_048_576) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if (try? HTTPRequestParser.parse(buffer)) != nil {
                Task { await self.respond(buffer: buffer, connection: connection) }
                return
            }
            if isComplete || error != nil {
                connection.cancel()
                return
            }
            Task { await self.receive(connection, buffer: buffer) }
        }
    }

    private func respond(buffer: Data, connection: NWConnection) async {
        guard let request = try? HTTPRequestParser.parse(buffer) else {
            sendFull(.error("bad request", status: 400), connection: connection)
            return
        }
        switch await handler(request) {
        case .response(let response):
            sendFull(response, connection: connection)
        case .stream(let contentType, let body):
            await sendStream(contentType: contentType, body: body, connection: connection)
        }
    }

    private func sendFull(_ response: HTTPResponse, connection: NWConnection) {
        connection.send(content: response.serialized(), completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func sendStream(
        contentType: String,
        body: AsyncThrowingStream<String, Error>,
        connection: NWConnection
    ) async {
        let head = [
            "HTTP/1.1 200 OK",
            "Content-Type: \(contentType)",
            "Cache-Control: no-cache",
            "Transfer-Encoding: chunked",
            "Connection: close",
            "Server: HiveHarness",
            "",
            "",
        ].joined(separator: "\r\n")
        guard await send(Data(head.utf8), connection: connection) else {
            connection.cancel()
            return
        }
        do {
            for try await payload in body {
                guard await send(chunked(Data(payload.utf8)), connection: connection) else {
                    connection.cancel()
                    return
                }
            }
            _ = await send(Data("0\r\n\r\n".utf8), connection: connection)
        } catch {
            let line = HeadlessJSON.line(HeadlessJSON.error(error.localizedDescription)) ?? "{\"type\":\"error\"}"
            _ = await send(chunked(Data((line + "\n").utf8)), connection: connection)
            _ = await send(Data("0\r\n\r\n".utf8), connection: connection)
        }
        connection.cancel()
    }

    private func chunked(_ data: Data) -> Data {
        var output = Data("\(String(data.count, radix: 16))\r\n".utf8)
        output.append(data)
        output.append(Data("\r\n".utf8))
        return output
    }

    private func send(_ data: Data, connection: NWConnection) async -> Bool {
        await withCheckedContinuation { continuation in
            connection.send(content: data, completion: .contentProcessed { error in
                continuation.resume(returning: error == nil)
            })
        }
    }
}
