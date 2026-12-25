import Foundation

/// N8b: 受控浏览器多步交互(click/type/press/wait/scroll)。仍走同一 allowlist/CDP Fetch 拦截/强制审批。
public struct BrowserInteractTool: Tool {
    public var name: String { "browser_interact" }
    public let spec: ToolSpec = {
        ToolSpec(
            name: "browser_interact",
            description: "Open an allowlisted public URL in isolated headless Chrome, then run up to 12 controlled steps in one page session (click/type/press/wait/scroll) and return final title/text/URL/screenshot. Every call needs fresh approval; all requests are allowlist/DNS checked; downloads denied; typed text is not echoed in step summary.",
            parameters: [
                "type": AnyCodable("object"),
                "properties": AnyCodable([
                    "url": ["type": "string", "description": "http/https URL; host must be in .hive/browser.json allowed_domains"],
                    "steps": [
                        "type": "array",
                        "description": "步骤数组: {type:'click',selector}; {type:'type',selector,text,clear}; {type:'press',key}; {type:'wait',ms}; {type:'scroll',direction,amount}",
                        "items": ["type": "object"],
                    ],
                ]),
                "required": AnyCodable(["url", "steps"]),
            ]
        )
    }()
    private let workspace: URL
    private let globallyEnabled: Bool
    private let driver: any BrowserDriver
    private let artifactsRoot: URL

    public init(
        workspace: URL,
        globallyEnabled: Bool,
        driver: any BrowserDriver = ChromeCDPDriver(),
        artifactsRoot: URL? = nil
    ) {
        self.workspace = workspace
        self.globallyEnabled = globallyEnabled
        self.driver = driver
        self.artifactsRoot = artifactsRoot ?? BrowserOpenTool.defaultArtifactsRoot()
    }

    public func run(arguments: [String: AnyCodable]) async throws -> ToolResult {
        guard globallyEnabled else {
            throw ToolError.permissionDenied("受控浏览器未启用:请在 设置 → Agent 打开「受控浏览器(N8)」,并在工作区 .hive/browser.json 启用与配置 allowed_domains。")
        }
        let configuration: BrowserConfiguration
        do {
            configuration = try BrowserConfigurationStore(workspace: workspace).load()
        } catch {
            throw ToolError.permissionDenied(error.localizedDescription)
        }
        guard configuration.enabled else {
            throw ToolError.permissionDenied("工作区未启用受控浏览器:请在 .hive/browser.json 设置 \"enabled\": true 并配置 allowed_domains。")
        }
        let raw = (arguments["url"]?.value as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: raw), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https", url.host != nil
        else {
            throw ToolError.invalidArguments("browser_interact 需要完整的 http/https URL")
        }
        let rawSteps = arguments["steps"]?.value
        guard let rawSteps, JSONSerialization.isValidJSONObject(rawSteps),
              let stepData = try? JSONSerialization.data(withJSONObject: rawSteps),
              let steps = try? JSONDecoder().decode([BrowserStep].self, from: stepData)
        else {
            throw ToolError.invalidArguments("browser_interact 需要 steps 数组,例如 [{\"type\":\"click\",\"selector\":\"button\"}]")
        }
        let summaries: [String]
        do {
            summaries = try BrowserStepValidator.validate(steps)
        } catch {
            throw ToolError.invalidArguments(error.localizedDescription)
        }
        let policy = BrowserPolicy(configuration: configuration)
        do {
            try await policy.validateNavigation(url)
        } catch {
            throw ToolError.permissionDenied(error.localizedDescription)
        }
        let artifacts = artifactsRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            let page = try await driver.interact(
                url: url, policy: policy, configuration: configuration,
                artifactsDirectory: artifacts, steps: steps
            )
            let blockedSummary: String
            if page.blockedRequests.isEmpty {
                blockedSummary = "0"
            } else {
                blockedSummary = "\(page.blockedRequests.count) (已拦截: " + page.blockedRequests.prefix(5).joined(separator: "; ") + ")"
            }
            let stepLines = summaries.enumerated().map { "\($0.offset + 1). \($0.element)" }
            let text = [
                "Browser: \(page.title.isEmpty ? "(无标题)" : page.title)",
                "URL: \(page.finalURL.absoluteString)",
                "Screenshot: \(page.screenshotPath ?? "(未生成)")",
                "Blocked requests: \(blockedSummary)",
                "Steps: \(summaries.count)/\(steps.count)",
                stepLines.joined(separator: "\n"),
                "",
                page.text.isEmpty ? "(页面无可读文本)" : page.text,
            ].joined(separator: "\n")
            return ToolResult(text: text)
        } catch let error as BrowserStepError {
            throw ToolError.invalidArguments(error.localizedDescription)
        } catch let error as BrowserError {
            throw ToolError.execution(error.localizedDescription)
        } catch {
            throw ToolError.execution("browser_interact 失败: \(error.localizedDescription)")
        }
    }
}
