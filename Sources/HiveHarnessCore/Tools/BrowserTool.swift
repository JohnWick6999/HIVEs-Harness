import Foundation

/// N8a: 受控浏览器打开工具(Chrome headless + CDP)。仅完全控制模式 + 每次动作审批 + 域名 allowlist。
public struct BrowserOpenTool: Tool {
    public var name: String { "browser_open" }
    public let spec: ToolSpec = {
        ToolSpec(
            name: "browser_open",
            description: "Open an allowlisted public URL in an isolated headless Chrome; returns title, visible text, final URL and a screenshot path. Every call needs fresh approval; all requests are allowlist/DNS checked and downloads are denied.",
            parameters: [
                "type": AnyCodable("object"),
                "properties": AnyCodable([
                    "url": ["type": "string", "description": "http/https URL; host must be in .hive/browser.json allowed_domains"],
                ]),
                "required": AnyCodable(["url"]),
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
        self.artifactsRoot = artifactsRoot ?? Self.defaultArtifactsRoot()
    }

    public static func defaultArtifactsRoot() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("HiveHarness/browser/artifacts", isDirectory: true)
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
            throw ToolError.invalidArguments("browser_open 需要完整的 http/https URL")
        }
        let policy = BrowserPolicy(configuration: configuration)
        do {
            try await policy.validateNavigation(url)
        } catch {
            throw ToolError.permissionDenied(error.localizedDescription)
        }
        let artifacts = artifactsRoot.appendingPathComponent(UUID().uuidString, isDirectory: true)
        do {
            let page = try await driver.open(
                url: url, policy: policy, configuration: configuration, artifactsDirectory: artifacts
            )
            let blockedSummary: String
            if page.blockedRequests.isEmpty {
                blockedSummary = "0"
            } else {
                blockedSummary = "\(page.blockedRequests.count) (已拦截: " + page.blockedRequests.prefix(5).joined(separator: "; ") + ")"
            }
            let text = [
                "Browser: \(page.title.isEmpty ? "(无标题)" : page.title)",
                "URL: \(page.finalURL.absoluteString)",
                "Screenshot: \(page.screenshotPath ?? "(未生成)")",
                "Blocked requests: \(blockedSummary)",
                "",
                page.text.isEmpty ? "(页面无可读文本)" : page.text,
            ].joined(separator: "\n")
            return ToolResult(text: text)
        } catch let error as BrowserError {
            throw ToolError.execution(error.localizedDescription)
        } catch {
            throw ToolError.execution("browser_open 失败: \(error.localizedDescription)")
        }
    }
}
