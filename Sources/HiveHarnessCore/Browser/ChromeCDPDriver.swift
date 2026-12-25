import Darwin
import Foundation

/// CDP 消息的 Sendable 包装(内部为 JSON 字典,只在浏览器驱动内消费)。
struct CDPResult: @unchecked Sendable {
    let value: [String: Any]
}

/// 线程安全地记录被 Fetch 拦截的请求。
final class BlockedRequestLog: @unchecked Sendable {
    private let lock = NSLock()
    private var entries: [String] = []

    func record(url: String, reason: String) {
        lock.lock()
        if entries.count < 100 { entries.append("\(url) (\(reason))") }
        lock.unlock()
    }

    var snapshot: [String] {
        lock.lock(); defer { lock.unlock() }
        return entries
    }
}

/// 等待 URLSessionWebSocketTask 真正打开;避免在握手完成前发送导致 "Socket is not connected"。
final class WebSocketOpenDelegate: NSObject, URLSessionWebSocketDelegate, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var opened = false
    private var failure: Error?
    private var continuation: CheckedContinuation<Void, Error>?

    func waitForOpen(timeout: TimeInterval) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            lock.lock()
            if opened {
                lock.unlock()
                continuation.resume()
                return
            }
            if let failure {
                lock.unlock()
                continuation.resume(throwing: failure)
                return
            }
            self.continuation = continuation
            lock.unlock()
            DispatchQueue.global().asyncAfter(deadline: .now() + timeout) { [weak self] in
                self?.timeoutIfPending()
            }
        }
    }

    private func timeoutIfPending() {
        lock.lock()
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(throwing: BrowserError.websocketFailed("连接打开超时"))
    }

    func urlSession(_ session: URLSession, webSocketTask: URLSessionWebSocketTask, didOpenWithProtocol protocol: String?) {
        lock.lock()
        opened = true
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let error else { return }
        lock.lock()
        if failure == nil { failure = BrowserError.websocketFailed(error.localizedDescription) }
        let pending = continuation
        continuation = nil
        lock.unlock()
        pending?.resume(throwing: BrowserError.websocketFailed(error.localizedDescription))
    }
}

/// Chrome DevTools Protocol(CDP) WebSocket 客户端:命令/响应 + 事件等待 + Fetch 拦截。
actor CDPClient {
    private let session: URLSession
    private let task: URLSessionWebSocketTask
    private let openDelegate: WebSocketOpenDelegate
    private var nextID = 0
    private var pending: [Int: CheckedContinuation<CDPResult, Error>] = [:]
    private struct EventWaiter {
        let token: UUID
        let continuation: CheckedContinuation<Void, Error>
    }
    private var eventWaiters: [String: [EventWaiter]] = [:]
    private var eventHandler: (@Sendable (CDPResult) -> Void)?
    private var receiveTask: Task<Void, Never>?
    private var closed = false

    init(webSocketURL: URL) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 120
        configuration.waitsForConnectivity = false
        let delegate = WebSocketOpenDelegate()
        openDelegate = delegate
        session = URLSession(configuration: configuration, delegate: delegate, delegateQueue: nil)
        task = session.webSocketTask(with: webSocketURL)
        task.maximumMessageSize = 32 * 1024 * 1024
    }

    func connect() async throws {
        task.resume()
        try await openDelegate.waitForOpen(timeout: 10)
        receiveTask = Task { [weak self] in
            await self?.receiveLoop()
        }
    }

    func setEventHandler(_ handler: @escaping @Sendable (CDPResult) -> Void) {
        eventHandler = handler
    }

    func send(_ method: String, params: [String: Any] = [:]) async throws -> CDPResult {
        guard !closed else { throw BrowserError.websocketFailed("连接已关闭") }
        nextID += 1
        let id = nextID
        let object: [String: Any] = ["id": id, "method": method, "params": params]
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8)
        else {
            throw BrowserError.cdpError("无法编码 \(method)")
        }
        return try await withCheckedThrowingContinuation { continuation in
            pending[id] = continuation
            Task { [weak self] in
                await self?.write(text, id: id)
            }
        }
    }

    private func write(_ text: String, id: Int) async {
        do {
            // CDP 使用文本帧;二进制帧会被 Chrome 关闭连接。
            try await task.send(.string(text))
        } catch {
            failPending(id: id, error: BrowserError.websocketFailed(error.localizedDescription))
        }
    }

    func waitForEvent(_ method: String, timeout: TimeInterval) async throws {
        let token = UUID()
        _ = try await withCheckedThrowingContinuation { continuation in
            eventWaiters[method, default: []].append(EventWaiter(token: token, continuation: continuation))
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(max(0.05, timeout) * 1_000_000_000))
                await self?.timeoutWaiter(method: method, token: token)
            }
        }
    }

    private func timeoutWaiter(method: String, token: UUID) {
        guard var list = eventWaiters[method], let index = list.firstIndex(where: { $0.token == token }) else { return }
        let waiter = list.remove(at: index)
        eventWaiters[method] = list
        waiter.continuation.resume(throwing: BrowserError.timeout)
    }

    private func receiveLoop() async {
        while !closed {
            do {
                let message = try await task.receive()
                let data: Data
                switch message {
                case .data(let value): data = value
                case .string(let value): data = Data(value.utf8)
                @unknown default: continue
                }
                guard let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] else { continue }
                await dispatch(object)
            } catch {
                if !closed { failAll(BrowserError.websocketFailed(error.localizedDescription)) }
                return
            }
        }
    }

    private func dispatch(_ object: [String: Any]) async {
        if let id = object["id"] as? Int, let continuation = pending.removeValue(forKey: id) {
            if let error = object["error"] as? [String: Any] {
                continuation.resume(throwing: BrowserError.cdpError(error["message"] as? String ?? "CDP error"))
            } else {
                continuation.resume(returning: CDPResult(value: object["result"] as? [String: Any] ?? [:]))
            }
            return
        }
        guard let method = object["method"] as? String else { return }
        if var list = eventWaiters[method], !list.isEmpty {
            let waiter = list.removeFirst()
            eventWaiters[method] = list
            waiter.continuation.resume()
            return
        }
        if let eventHandler {
            eventHandler(CDPResult(value: object))
        }
    }

    private func failPending(id: Int, error: Error) {
        if let continuation = pending.removeValue(forKey: id) {
            continuation.resume(throwing: error)
        }
    }

    private func failAll(_ error: Error) {
        let pendingContinuations = pending
        pending.removeAll()
        for (_, continuation) in pendingContinuations {
            continuation.resume(throwing: error)
        }
        let waiters = eventWaiters
        eventWaiters.removeAll()
        for (_, list) in waiters {
            for waiter in list { waiter.continuation.resume(throwing: error) }
        }
    }

    func close() {
        guard !closed else { return }
        closed = true
        receiveTask?.cancel()
        task.cancel(with: .goingAway, reason: nil)
        failAll(BrowserError.websocketFailed("已关闭"))
        session.invalidateAndCancel()
    }
}

/// 真实受控浏览器驱动:Chrome headless + CDP Fetch 拦截。
///
/// 安全边界:
/// - 导航前校验 allowlist + 公网地址;并将初始 host 固定到已校验 IP(`--host-resolver-rules`)
/// - `Fetch.enable` 拦截 **所有** 网络请求(导航、重定向、子资源):仅允许 allowlist 内公网地址;
///   其余 failRequest(包括 localhost/私网/IP 直连/未知协议)
/// - 每次运行独立临时 profile(无用户 cookie/登录态/扩展);结束删除 profile
/// - 禁止下载(Browser/Page.setDownloadBehavior=deny);不打开/不保存下载
/// - 返回标题/可见文本(截断)/最终 URL/截图;不返回原始 HTML/cookie
public struct ChromeCDPDriver: BrowserDriver {
    public static let defaultChromePath = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
    public let chromePath: String

    public init(chromePath: String = ChromeCDPDriver.defaultChromePath) {
        self.chromePath = chromePath
    }

    public func open(
        url: URL,
        policy: BrowserPolicy,
        configuration: BrowserConfiguration,
        artifactsDirectory: URL
    ) async throws -> BrowserPage {
        try await perform(
            url: url, policy: policy, configuration: configuration,
            artifactsDirectory: artifactsDirectory, steps: []
        )
    }

    public func interact(
        url: URL,
        policy: BrowserPolicy,
        configuration: BrowserConfiguration,
        artifactsDirectory: URL,
        steps: [BrowserStep]
    ) async throws -> BrowserPage {
        try await perform(
            url: url, policy: policy, configuration: configuration,
            artifactsDirectory: artifactsDirectory, steps: steps
        )
    }

    private func perform(
        url: URL,
        policy: BrowserPolicy,
        configuration: BrowserConfiguration,
        artifactsDirectory: URL,
        steps: [BrowserStep]
    ) async throws -> BrowserPage {
        if !steps.isEmpty { _ = try BrowserStepValidator.validate(steps) }
        guard FileManager.default.isExecutableFile(atPath: chromePath) else {
            throw BrowserError.chromeUnavailable(chromePath)
        }
        try await policy.validateNavigation(url)
        let addresses = try await URLSafety.validateAndResolve(url)
        guard let pinned = addresses.first(where: { !$0.contains(":") }) ?? addresses.first else {
            throw BrowserError.navigationFailed("无法解析目标主机")
        }
        let profile = FileManager.default.temporaryDirectory
            .appendingPathComponent("hive-browser-profile-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: profile, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: artifactsDirectory, withIntermediateDirectories: true)

        let process = Process()
        process.executableURL = URL(fileURLWithPath: chromePath)
        var args: [String] = [
            "--headless=new", "--disable-gpu", "--no-first-run", "--no-default-browser-check",
            "--disable-extensions", "--disable-background-networking", "--disable-sync",
            "--disable-component-update", "--disable-default-apps", "--metrics-recording-only",
            "--mute-audio", "--hide-scrollbars", "--window-size=1200,900",
            "--remote-debugging-port=0", "--remote-allow-origins=*",
            "--user-data-dir=\(profile.path)",
            "--disable-features=Translate,MediaRouter,OptimizationHints,InterestFeedContentSuggestions,AutofillServerCommunication",
        ]
        let host = url.host?.lowercased() ?? ""
        let port = url.port ?? (url.scheme?.lowercased() == "https" ? 443 : 80)
        let isIPLiteral = host.contains(":") || (host.split(separator: ".").count == 4
            && host.split(separator: ".").allSatisfy { Int($0).map { (0...255).contains($0) } ?? false })
        if !isIPLiteral {
            let encoded = pinned.contains(":") ? "[\(pinned)]" : pinned
            args.append("--host-resolver-rules=MAP \(host) \(encoded)")
        }
        args.append("about:blank")
        process.arguments = args
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.currentDirectoryURL = artifactsDirectory

        defer {
            if process.isRunning {
                process.terminate()
                let deadline = Date().addingTimeInterval(1)
                while process.isRunning, Date() < deadline { usleep(20_000) }
                if process.isRunning { kill(process.processIdentifier, SIGKILL) }
            }
            try? FileManager.default.removeItem(at: profile)
        }
        do {
            try process.run()
        } catch {
            throw BrowserError.launchFailed(error.localizedDescription)
        }

        let timeout = TimeInterval(configuration.timeoutSeconds)
        let deadline = Date().addingTimeInterval(max(5, timeout))
        let devToolsPort = try waitForDevToolsPort(profile: profile, process: process, deadline: deadline)
        let pageWS = try await waitForPageWebSocket(port: devToolsPort, deadline: deadline)

        let client = CDPClient(webSocketURL: pageWS)
        try await client.connect()
        do {
            let blocked = BlockedRequestLog()
            await client.setEventHandler { event in
                let payload = event.value
                guard (payload["method"] as? String) == "Fetch.requestPaused",
                      let params = payload["params"] as? [String: Any],
                      let requestId = params["requestId"] as? String,
                      let request = params["request"] as? [String: Any],
                      let requestURL = request["url"] as? String
                else { return }
                Task {
                    let decision = await policy.decision(for: requestURL)
                    switch decision {
                    case .allow:
                        _ = try? await client.send("Fetch.continueRequest", params: ["requestId": requestId])
                    case .block(let reason):
                        blocked.record(url: requestURL, reason: reason)
                        _ = try? await client.send("Fetch.failRequest", params: [
                            "requestId": requestId,
                            "errorReason": "BlockedByClient",
                        ])
                    }
                }
            }
            _ = try await client.send("Page.enable")
            _ = try await client.send("Runtime.enable")
            _ = try? await client.send("Emulation.setDeviceMetricsOverride", params: [
                "width": 1200, "height": 900, "deviceScaleFactor": 1, "mobile": false,
            ])
            // 下载隔离:浏览器级/页面级均拒绝下载;即使页面触发下载也不会落盘或被打开。
            _ = try? await client.send("Browser.setDownloadBehavior", params: ["behavior": "deny", "eventsEnabled": false])
            _ = try? await client.send("Page.setDownloadBehavior", params: ["behavior": "deny"])
            _ = try await client.send("Fetch.enable", params: [
                "patterns": [["urlPattern": "*", "requestStage": "Request"]],
            ])

            let loadTask = Task { try await client.waitForEvent("Page.loadEventFired", timeout: timeout) }
            let navigate = try await client.send("Page.navigate", params: ["url": url.absoluteString])
            if let errorText = navigate.value["errorText"] as? String, !errorText.isEmpty {
                throw BrowserError.navigationFailed(errorText)
            }
            _ = try await loadTask.value
            // 给异步 DOM 更新一点时间(仍受总超时约束)。
            try? await Task.sleep(nanoseconds: 250_000_000)

            // N8b: 在已加载页面内执行受控交互步骤(同一隔离 profile/同一页面)。
            for (index, step) in steps.enumerated() {
                try await performStep(step, index: index, client: client)
            }
            if !steps.isEmpty {
                try? await Task.sleep(nanoseconds: 600_000_000)
            }

            let script = """
            (() => ({
              title: document.title || '',
              text: document.body ? (document.body.innerText || '') : '',
              url: location.href || ''
            }))()
            """
            let evaluated = try await client.send("Runtime.evaluate", params: [
                "expression": script, "returnByValue": true, "awaitPromise": false,
            ])
            if let details = evaluated.value["exceptionDetails"] as? [String: Any] {
                throw BrowserError.cdpError(details["text"] as? String ?? "页面脚本错误")
            }
            guard let remote = evaluated.value["result"] as? [String: Any],
                  let value = remote["value"] as? [String: Any]
            else {
                throw BrowserError.cdpError("无法读取页面 DOM")
            }
            let title = (value["title"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let rawText = value["text"] as? String ?? ""
            let finalString = value["url"] as? String ?? url.absoluteString
            guard let finalURL = URL(string: finalString), policy.isAllowedNavigation(finalURL) else {
                throw BrowserError.navigationFailed("最终 URL 不在 allowlist: \(finalString)")
            }
            let text = String(rawText.trimmingCharacters(in: .whitespacesAndNewlines).prefix(configuration.maxTextChars))

            var screenshotPath: String?
            if let shot = try? await client.send("Page.captureScreenshot", params: ["format": "png", "fromSurface": true]),
               let base64 = shot.value["data"] as? String,
               let png = Data(base64Encoded: base64) {
                let file = artifactsDirectory.appendingPathComponent("screenshot.png")
                try? png.write(to: file, options: .atomic)
                if FileManager.default.fileExists(atPath: file.path) { screenshotPath = file.path }
            }

            let page = BrowserPage(
                finalURL: finalURL,
                title: title,
                text: text,
                screenshotPath: screenshotPath,
                blockedRequests: blocked.snapshot
            )
            await client.close()
            return page
        } catch {
            await client.close()
            throw error
        }
    }

    // MARK: - N8b 受控交互步骤

    private func actionExpression(step: BrowserStep) throws -> String {
        let payload: [String: Any] = [
            "kind": step.type.lowercased(),
            "selector": step.selector ?? "",
            "text": step.text ?? "",
            "clear": step.clear ?? true,
            "amount": step.amount ?? 600,
        ]
        let data = try JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])
        let json = String(data: data, encoding: .utf8) ?? "{}"
        return """
        (() => { try {
          const p = \(json);
          if (p.kind === 'scroll') { window.scrollBy(0, p.amount); return {ok:true}; }
          const el = document.querySelector(p.selector);
          if (!el) return {ok:false, error:'selector not found'};
          if (typeof el.scrollIntoView === 'function') el.scrollIntoView({block:'center'});
          if (p.kind === 'click') {
            if (el.disabled) return {ok:false, error:'element disabled'};
            if (typeof el.focus === 'function') el.focus();
            el.click();
            return {ok:true};
          }
          if (p.kind === 'type') {
            if (typeof el.focus === 'function') el.focus();
            const value = p.clear ? p.text : ((el.value || '') + p.text);
            const proto = Object.getPrototypeOf(el);
            const desc = proto ? Object.getOwnPropertyDescriptor(proto, 'value') : null;
            if (desc && desc.set) desc.set.call(el, value); else el.value = value;
            el.dispatchEvent(new Event('input', {bubbles:true}));
            el.dispatchEvent(new Event('change', {bubbles:true}));
            return {ok:true};
          }
          return {ok:false, error:'unsupported action'};
        } catch (e) { return {ok:false, error:String(e)}; } })()
        """
    }

    private func performStep(_ step: BrowserStep, index: Int, client: CDPClient) async throws {
        let number = index + 1
        switch step.type.lowercased() {
        case "wait":
            let ms = min(5_000, max(0, step.ms ?? 500))
            try? await Task.sleep(nanoseconds: UInt64(ms) * 1_000_000)
        case "press":
            let key = step.key ?? "Enter"
            let mapping: [String: (code: String, vk: Int, text: String?)] = [
                "Enter": ("Enter", 13, "\r"),
                "Tab": ("Tab", 9, nil),
                "Escape": ("Escape", 27, nil),
                "Backspace": ("Backspace", 8, nil),
                "ArrowUp": ("ArrowUp", 38, nil),
                "ArrowDown": ("ArrowDown", 40, nil),
                "ArrowLeft": ("ArrowLeft", 37, nil),
                "ArrowRight": ("ArrowRight", 39, nil),
            ]
            guard let mapped = mapping[key] else {
                throw BrowserError.actionFailed("步骤 \(number) press 不支持按键 \(key)")
            }
            var down: [String: Any] = [
                "type": "keyDown", "key": key, "code": mapped.code,
                "windowsVirtualKeyCode": mapped.vk, "nativeVirtualKeyCode": mapped.vk,
            ]
            if let text = mapped.text { down["text"] = text }
            _ = try? await client.send("Input.dispatchKeyEvent", params: down)
            _ = try? await client.send("Input.dispatchKeyEvent", params: [
                "type": "keyUp", "key": key, "code": mapped.code,
                "windowsVirtualKeyCode": mapped.vk, "nativeVirtualKeyCode": mapped.vk,
            ])
            try? await Task.sleep(nanoseconds: 200_000_000)
        default:
            let expression = try actionExpression(step: step)
            let evaluated = try await client.send("Runtime.evaluate", params: [
                "expression": expression, "returnByValue": true, "awaitPromise": false,
            ])
            if let details = evaluated.value["exceptionDetails"] as? [String: Any] {
                throw BrowserError.actionFailed("步骤 \(number) \(step.type) 脚本异常: \(details["text"] as? String ?? "unknown")")
            }
            guard let remote = evaluated.value["result"] as? [String: Any],
                  let value = remote["value"] as? [String: Any]
            else {
                throw BrowserError.actionFailed("步骤 \(number) \(step.type) 无返回")
            }
            if (value["ok"] as? Bool) != true {
                throw BrowserError.actionFailed("步骤 \(number) \(step.type) 失败: \(value["error"] as? String ?? "unknown")")
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
    }

    private func waitForDevToolsPort(profile: URL, process: Process, deadline: Date) throws -> Int {
        let file = profile.appendingPathComponent("DevToolsActivePort")
        while Date() < deadline {
            if let text = try? String(contentsOf: file, encoding: .utf8),
               let first = text.split(separator: "\n").first,
               let port = Int(first.trimmingCharacters(in: .whitespacesAndNewlines)), port > 0 {
                return port
            }
            if !process.isRunning {
                throw BrowserError.launchFailed("Chrome 提前退出(exit \(process.terminationStatus))")
            }
            usleep(100_000)
        }
        throw BrowserError.devToolsTimeout
    }

    private func waitForPageWebSocket(port: Int, deadline: Date) async throws -> URL {
        let listURL = URL(string: "http://127.0.0.1:\(port)/json/list")!
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 3
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        var lastError: String?
        while Date() < deadline {
            do {
                let (data, _) = try await session.data(from: listURL)
                if let targets = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
                    if let page = targets.first(where: { ($0["type"] as? String) == "page" }),
                       let ws = page["webSocketDebuggerUrl"] as? String,
                       let url = URL(string: ws.replacingOccurrences(of: "://localhost:", with: "://127.0.0.1:")) {
                        return url
                    }
                    lastError = "没有 page target"
                }
            } catch {
                lastError = error.localizedDescription
            }
            try? await Task.sleep(nanoseconds: 150_000_000)
        }
        throw BrowserError.websocketFailed(lastError ?? "等待 /json/list 超时")
    }
}
