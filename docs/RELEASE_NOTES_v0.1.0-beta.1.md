# HIVE's Harness v0.1.0-beta.1 — 首个公开测试版

> 发布日期：2026-12-26 · macOS 14+ · Apple Silicon (arm64) · GPL-3.0
> 这是 Beta，不是稳定生产版。请先备份数据并使用独立工作区试用。

![HIVE's Harness](assets/icon-256.png)

## 下载

- **推荐**：`HIVE-Harness-0.1.0-beta.1-macOS-arm64.zip`
- 可选：`HIVE-Harness-0.1.0-beta.1-macOS-arm64.dmg`
- 校验：`SHA256SUMS.txt`（Release 资产）
- 也可从源码构建：`./scripts/build.sh && ./scripts/make_app.sh release && open build/HiveHarness.app`

## 安装（未公证说明）

- 本版本使用本地签名（`HIVE's Harness Local Signing`），**未做 Apple Developer ID 签名与公证**。
- 首次打开如被 Gatekeeper 阻止：在 Finder 中右键 App →「打开」；或到「系统设置 → 隐私与安全性」选择「仍要打开」。只从本仓库 Release 下载并核对 SHA256 后再操作。
- 可在确认来源并校验后移除 quarantine：`xattr -dr com.apple.quarantine "/Applications/HIVE's Harness.app"`（仅在信任本 Release 时使用）。
- 首次读取已保存的 Provider API Key 会触发 macOS Keychain 授权弹窗，请点「始终允许」并确认应用是 HIVE's Harness。Key 只存 Keychain，不写入配置文件。
- 没有云账号体系；模型费用由你自己的 Key 或本机 Ollama 承担。

## 本次亮点

- **首次启动引导 + 可选本地账号 + 条款/隐私确认**：3 步视觉引导；本地账号存 `~/Documents/HiveHarness/.hive/local-account/account.json`（显示名 + 非敏感设置快照，不含 API Key）；卸载重装可一键恢复；可跳过本地账号；设置→本地账号管理；完整 `docs/TERMS.md` / `docs/PRIVACY.md`。侧栏显示账号名，否则 HIVE User（不再暴露系统用户名）。
- **更多实用工具 + 可选在线增强**：设置→工具，新增 `calc` / `json_query` / `datetime` / `hash_text` / `diff_text` / `regex`（总开关+单项开关，按需暴露）；可选在线 `web_extract`（Jina Reader / Tavily）与 `online_search`（Tavily），默认关闭、按 provider 分槽 Keychain、官方固定 HTTPS 端点、完全控制+审批、taint 重审；调研见 `docs/TOOLS_RESEARCH.md`。
- **UI 修复**：折叠侧栏会话图标箭头对齐（隐藏 Menu 指示器，统一 40×36）；折叠侧栏底部用户头像与上方图标同一中线（修复偏左）；开发者选项默认折叠、点击展开；设置→工具/本地账号。
- **HTML 帮助与完整双语**：`docs/help/{en,zh}/index.html` 专业静态帮助站（24 节；离线内置 + GitHub Pages，中英互链）；软件内帮助精简，新增「打开完整帮助」入口、话题直达，以及工具/在线/账号/语言/外观/模型/团队/成本/引导选项旁的 `?` 深链到 HTML anchor（Safari file:// 下以同目录 anchor 页 + `#id` 跳转，CUA 实测 `#tools`）。默认 English；首次引导顶部可选 English/中文；设置→外观→语言切换即时生效；**App 全界面双语**（全部设置页/主题切换/安全模式/模型切换/审批/任务看板/菜单/占位符/错误提示/帮助落地页；模型指令型人格正文、第三方目录数据、用户内容除外）；README/HTML 中英互链。

- **M1 + M2 全部主线**：可信编码闭环（沙箱/审批/检查点/规则/Git/安全收尾）+ 自动化与可观测（Hooks、Automations、仓库索引、SourceKit-LSP、受控浏览器、CLI/Headless、成本 Governor、Eval 2.0、产物台账/Handoff、供应链安全、worktree 团队）。
- **UX-1 自适应任务看板**：Header「任务」入口（checklist + done/total）→ 紧凑 popover 看板；无任务不显示、不占顶部、不遮消息；已取消隐藏；更多菜单收敛低频操作。
- **OBS-1 可观测性/CI**：`hive trace export` 导出 OTLP JSON/JSONL（gen_ai/tool/cost/approval 属性、确定性 trace/span、脱敏）；`hive cost report|gate` 成本 CI 门禁。
- **COST-2 超限自动降级**：`cost.on_budget_exceeded=pause|switch` + `fallback_model_id`；自动切换后继续任务并正确累计成本；设置→成本可配。
- **开发者选项**：常用 11 项（含本地账号）/ 开发者选项 7 项（默认折叠）（规则、自动化、产物台账、供应链、MCP、技能、网关），默认设置页改为「外观」。
- **新 App 图标**：「蜂巢之门 / The Hive Gate」——深石墨圆角底 + 暖琥珀蜂巢 H 门洞；1024/icns/256/品牌标记；见 [DESIGN_ICON.md](DESIGN_ICON.md)。
- **文档与素材**：完整 [用户指南](USER_GUIDE.md)（15 章）、[功能矩阵](FEATURES.md)、[Beta QA 报告](BETA_QA_REPORT.md)、[日用就绪评估](DAILY_USE_READINESS.md)、[开发者选项](DEVELOPER_OPTIONS.md)、README 重构、窗口级截图与 17.7s 演示视频。
- **GPL-3.0 LICENSE 补齐**。

## Beta 前真实 QA 发现并修复（摘要）

通过 Computer Use 在隔离 QA 环境（独立 bundle、空 Keychain、本地 Ollama Flint）真实点击、输入、重启、窗口级截图；发现并修复：

- **P0**：存在团队会话时打开「设置→团队」因在 SwiftUI body 同步跑 git 导致 `AttributeGraph precondition failure` 崩溃 → 审查/Git 检测改后台异步缓存，已复测不崩溃。
- **P1**：重启后工具循环的 checkpoint 中间消息被逐条渲染为「正在思考…」→ 加载展示过滤中间 assistant 占位/tool 结果（存储与 Agent 历史不变），加回归测试。
- **P1**：任务看板早期浮层遮挡消息、默认展开、半透明、行内控件挤压标题、>2 项 popover 塌缩 → Header popover + 实底 + 更多菜单 + 固定滚动高度 208pt；已 CUA 复测 3 任务可浏览。
- **P1**：Header 任务入口 SF Symbol 空白 → 可用 `checklist` + 任务/进度；任务入口可见。
- **P1**：默认设置页为「模型」会一开设置就读全部 Keychain 项并弹授权阻塞 → 默认改「外观」；系统授权仍由用户确认。
- P2：成本页重复标签、空状态文案、About Alpha→Beta、外观推荐值、GitHub 链接色调。
- 全量最终基线：**408 tests in 83 suites passed**（live 测试默认跳过）；Secret scan 当前树 + 历史通过；Build 通过。
- 在线工具：Jina/Tavily 协议、鉴权、SSRF、Key 分槽与 taint 由单测/mock 覆盖；**live Jina 在当前 QA 网络超时**，Tavily 无真实 Key；不声称在线链路已真实成功。

详见 [BETA_QA_REPORT.md](BETA_QA_REPORT.md) 与 [DAILY_USE_READINESS.md](DAILY_USE_READINESS.md)。

## 已知限制 / 不要在 Beta 中依赖

- 未做 Mac 桌面 Computer Use；未做 Developer ID 公证 / 自动更新；未做第三方安全审计。
- 真实 CUA 模型测试仅本机 Ollama；**未验证真实付费云端模型**（费用/限流/错误恢复请自行评估）。
- 在线工具默认关闭；Jina live 在 QA 网络超时、Tavily 未用真实 Key 验证；未做自动回退/在线单项开关/SearXNG/OAuth 远程 MCP（见 TOOLS_RESEARCH）。
- 团队/后台任务重启不自动续跑；worktree 不自动清理；合并后不自动跑测试/CI；Automations 仅 App 运行时轮询、错过 cron 不补跑；失败运行不记账；并发预算可能小幅超出。
- 任务面板/Git 审查等 SwiftUI 无自动化 UI 测试；只系统验证深色跟随系统外观与默认窗口；浅色/缩放/VoiceOver 未系统测试。
- 浏览器/automations/供应链/MCP 等高级能力默认关闭或需显式配置；见 [USER_GUIDE](USER_GUIDE.md) 与 [FEATURES](FEATURES.md) 已知限制。
- 测试版界面/配置格式/API 可能变化；升级前请手动备份数据目录与工作区。

## 反馈

- Issues：https://github.com/JohnWick6999/HIVEs-Harness/issues
- 附 macOS 版本、复现步骤、脱敏日志；**不要在 Issue 粘贴 API Key、Token、私人内容或未脱敏截图**。
- 安全相关问题请勿公开披露可利用细节，优先通过维护者私下渠道联系。

## 验证记录

```text
Build complete
408 tests in 83 suites passed
Secret scan passed（当前树 + 历史）
HIVE App running
```

完整文档：[README](../README.md) · [用户指南](USER_GUIDE.md) · [功能矩阵](FEATURES.md) · [路线图](../ROADMAP.md) · [M2 验收](M2_ACCEPTANCE.md)
