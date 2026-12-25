# 受控浏览器（N8a + N8b）

> 实现：`Sources/HiveHarnessCore/Browser/BrowserPolicy.swift`、`ChromeCDPDriver.swift`、`Tools/BrowserTool.swift`
> 测试：`Tests/HiveHarnessCoreTests/BrowserTests.swift`
> 路线图：M2 / N8a（只读打开）+ N8b（多步交互）；Mac CUA 与跨调用持久会话尚未实现

## 当前能力（N8a + N8b）

- `browser_open(url)`：隔离 headless Chrome 打开 URL，返回标题、可见文本（截断）、最终 URL、PNG 截图路径、被拦截请求摘要
- `browser_interact(url, steps)`：同一页面会话内执行最多 12 步受控交互（click/type/press/wait/scroll），返回交互后的标题/文本/最终 URL/截图/拦截摘要
- 双重默认关闭 + 域名 allowlist + **每次工具调用强制审批** + 全部网络请求 CDP Fetch 拦截 + 私网/DNS 校验
- 独立临时 Chrome profile；禁止下载；不返回原始 HTML/cookie
- 交互仅为**单次调用内多步**；跨工具调用的持久会话/cookie 尚未实现；Mac CUA 待续

## 配置

### 全局开关

设置 → Agent →「受控浏览器（browser_open）」`AppConfig.Agent.browserEnabled`，默认 `false`。

### `.hive/browser.json`

```json
{
  "version": 1,
  "enabled": true,
  "allowed_domains": ["example.com", "*.wikipedia.org"],
  "timeout_seconds": 30,
  "max_text_chars": 6000
}
```

- 双重开关：全局 `browserEnabled` + 工作区 `enabled` 都为 true 才生效
- `allowed_domains`：最多 50；精确域（`example.com`）或子域通配（`*.example.com`，**不匹配裸域**）；不支持 `"*"`、URL、端口、路径、IP 字面量
- `timeout_seconds` 1...120（默认 30）；`max_text_chars` 500...20000（默认 6000）
- 缺失 → 关闭；非法 JSON/字段 → fail-closed，工具返回配置错误
- 示例：[browser.example.json](browser.example.json)

## 工具与审批

- `browser_open`：参数 `url`（必填）
- `browser_interact`：参数 `url` + `steps`（必填，1...12 步）
- 仅在 **完全控制 (full)** 模式可用（`externalExecutionTools`）；chat/sandbox 不可见；不加入 gateway 白名单
- `ToolSelector`：问题含联网/浏览器/截图词时暴露
- **逐动作审批**：`EgressGuard.alwaysFreshApprovalTools = ["browser_open", "browser_interact"]` → `forcePrompt=true`，永远不复用 10 分钟审批租约；审批 detail 含 `[browser policy]`；metadata `policy=browser_each_action`
- 输入文本脱敏：`browser_interact` 审批 detail 把 `type` 步骤的 `text` 替换为 `*** (N chars)`；工具结果/步骤摘要也不回显输入文本；**但运行台账的 tool trace 仍记录原始参数**，不要用浏览器输入真实密码/密钥
- 读取不可信浏览器内容后 `RunEgressTaint` 标记；后续 `http_get`/`web_search`/`browser_open` 需强制新鲜审批（taint guard）
- 审批后工具仍自行做配置/allowlist/公网校验，绕过审批也不能访问白名单外域

## 安全边界（ChromeCDPDriver）

1. **导航预检**：`BrowserPolicy.validateNavigation` 校验 http/https、禁止 userinfo、host 在 allowlist、`URLSafety.validateAndResolve` 解析地址全部公网
2. **CDP Fetch 拦截所有请求**：`Fetch.enable` pattern `*` Request 阶段；每个导航/重定向/子资源/JS fetch 都执行 `policy.decision`：
   - 允许：allowlist 内且 DNS 解析全为公网的 http/https
   - 允许：`about:` / `data:` / `blob:` 内部资源（不发起网络）
   - 阻断：非 http(s)（file/chrome 等）、userinfo、非 allowlist 域、localhost/私网/IP 直连、解析到私网
   - 阻断通过 `Fetch.failRequest(errorReason=BlockedByClient)`；记录 `blockedRequests` 摘要
3. **初始 host DNS pin**：`--host-resolver-rules=MAP host pinnedIP`，用已校验公网 IP 固定初始 host
4. **隔离 profile**：每次运行独立临时 `--user-data-dir`，无用户 cookie/登录/扩展/书签；结束删除
5. **禁止下载**：`Browser.setDownloadBehavior=deny` + `Page.setDownloadBehavior=deny`；不打开、不保存下载（N8a 无交互动作，理论上不触发下载）
6. **最小输出**：只返回 title、`body.innerText`（截断）、最终 URL（再次校验 allowlist）、截图；不返回原始 HTML、响应头、cookie
7. **进程与清理**：Chrome 无头 + `--disable-gpu --no-first-run --disable-extensions --disable-background-networking --disable-sync --disable-component-update --mute-audio`；结束 terminate（超时 SIGKILL）
8. **截图位置**：`~/Library/Application Support/HiveHarness/browser/artifacts/<uuid>/screenshot.png`（应用支持目录，非工作区；本次保留供查看）

## browser_interact 步骤（N8b）

工具参数 `steps` 为对象数组（最多 12 步；顺序执行；每步后短暂等待）：

| type | 字段 | 说明 |
|---|---|---|
| `click` | `selector` | `document.querySelector(selector)` → scrollIntoView/focus/click；不存在/disabled 时该步失败并中止 |
| `type` | `selector`, `text`, `clear?`(默认 true) | 聚焦并用原生 value setter 写入；派发 `input`/`change` 事件（兼容 React 受控输入） |
| `press` | `key` | 允许 `Enter`/`Tab`/`Escape`/`Backspace`/`ArrowUp`/`ArrowDown`/`ArrowLeft`/`ArrowRight`；CDP `Input.dispatchKeyEvent` 真实按键 |
| `wait` | `ms` (0...5000) | 等待；用于等待提交/跳转/异步 UI |
| `scroll` | `direction` (up/down), `amount` (0...4000, 默认 600) | `window.scrollBy` |

- 只允许这 5 种声明式动作；**不执行任意 JS**（selector 由 `querySelector` 解释，失败返回明确错误）
- 步骤校验在工具与驱动两层进行；非法 selector/按键/长度/数量 fail-closed
- 每步执行失败 → `BrowserError.actionFailed("步骤 N <type> 失败: ...")`，工具返回错误；已完成步骤/被拦截请求保留在 Chrome 临时 profile 中并随结束清理
- 交互后等待约 600ms 再读取页面摘要；跨多页跳转请给 `wait` 步骤（如 800-1500ms）
- 支持表单输入/提交、点击链接/按钮、滚动；不直接支持 contenteditable/文件上传/拖拽/iframe 内元素（selector 只在主文档）

## 实现流程

1. 启动 Chrome `--headless=new --remote-debugging-port=0 --remote-allow-origins=*` + 临时 profile
2. 轮询 `DevToolsActivePort` → `/json/list` 取 page target 的 `webSocketDebuggerUrl`
3. `URLSessionWebSocketTask` 连接；等待 WebSocket 真正 open 后再发（避免 "Socket is not connected"）；CDP 使用**文本帧**（二进制帧会被 Chrome 关闭连接）
4. `Page.enable` / `Runtime.enable` / `Emulation.setDeviceMetricsOverride 1200x900` / 下载 deny / 设置 Fetch event handler / `Fetch.enable`
5. 先注册 `Page.loadEventFired` 等待再 `Page.navigate`；等待 load + 250ms
6. N8b：顺序执行 steps（click/type/scroll 经 `Runtime.evaluate` 受控表达式；press 经 `Input.dispatchKeyEvent`；wait 睡眠）；等待 600ms
7. `Runtime.evaluate` 读取 title/text/location.href；校验最终 URL 在 allowlist；`Page.captureScreenshot(png)` base64 写文件
7. 收集 blocked 请求；关闭 WebSocket、终止 Chrome、删除 profile

## 验证

- **配置**：缺失默认关闭；allowlist/version/timeout/maxTextChars/IP/重复/通配校验
- **allowlist**：精确、子域通配（含多级）、裸域不匹配通配、后缀伪装拒绝、凭据/file 拒绝；allowlist 内解析到私网被阻断
- **工具**：全局关闭/工作区关闭/未 allowlist/私网/凭据/非法 URL/driver 错误均拒绝或报错；正常返回 title/URL/文本/截图路径/blocked 摘要；full 可用、chat/sandbox 不可用、gateway 不在白名单、ToolSelector 选中
- **审批**：AgentLoop fake 工具两次 browser_open + 一次 http_get → 3 次审批全部 `forcePrompt`；browser 含 `[browser policy]`，后续 http_get 含 `[taint guard]`；metadata `browser_each_action` / `taint`
- **交互步骤校验**：5 种动作摘要、输入文本不出现、非法/超限/未知动作拒绝
- **browser_interact 工具**：mock 驱动记录 steps、结果摘要脱敏、Steps N/N、双开关/allowlist/错误映射；full 可用、sandbox 不可用、逐动作审批/ToolSelector
- **审批脱敏**：AgentLoop fake `browser_interact` 含 `text:"secret123"` → 审批 detail 为 `*** (9 chars)`、不含明文；forcePrompt/metadata 正确
- **真实 Chrome（`HIVE_BROWSER_LIVE=1`）**：
  - N8a：`https://example.com/` → title `Example Domain`、text 含 Example Domain、screenshot PNG >1000 字节（签名 `89 50 4E 47`）；约 1.7s
  - N8b：`https://httpbin.org/forms/post` → type `custname=HIVE Browser`、click size medium、click submit、wait → 最终 URL `https://httpbin.org/post`、文本含 HIVE Browser、PNG 截图；约 4.1s

全量：`352 tests in 70 suites passed`（live tests 默认跳过；`HIVE_BROWSER_LIVE=1 ./scripts/test.sh --filter Browser` 9/9 通过，约 4.1s）。

## 已知限制 / 后续

- 交互仅**单次 `browser_interact` 调用内多步**；无跨工具调用持久会话/cookie/登录态（每次调用独立隔离 profile）；不接用户日常 Chrome profile
- 无文件上传/拖拽/contenteditable/iframe 内交互；无视觉理解/accessibility tree 摘要（仅截图路径 + 可见文本）
- 输入文本在审批/结果中脱敏，但 tool trace 运行台账仍保存原始 arguments；不要输入真实密码/密钥
- Mac CUA（控制本机 App）尚未接入，后续单独实现（复用审批/审计边界）
- Fetch 拦截覆盖所有请求，但**重定向/子资源 host 的 DNS rebinding** 仅靠"校验时解析 + 请求前拦截"；初始 host 已 pin IP，其余 host 的 DNS pin 待后续用 CDP 解析或代理加强
- Chrome 自身未放入 Seatbelt 沙箱（依赖 Chrome 自身 sandbox + 隔离 profile + Fetch 拦截）；未禁用 JS（DOM 需要）；页面可从 allowlist 域加载脚本，脚本内 fetch 仍受 Fetch 拦截
- 下载全部拒绝，无下载隔离区/扫描（如需下载可后续做隔离区 + 不自动打开）
- 无截图内容理解（仅保存路径；模型可后续用 read_file/视觉读取）；无 accessibility tree 摘要
- Mac CUA（控制本机 App）尚未接入；先在 N8b 完成浏览器交互动作再评估
