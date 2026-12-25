# HIVE's Harness 隐私说明（Beta）
> 语言：**中文** ｜ [English HTML Help](https://johnwick6999.github.io/HIVEs-Harness/help/en/index.html)（含 Terms / Privacy 英文说明）｜ [中文 HTML 帮助](https://johnwick6999.github.io/HIVEs-Harness/help/zh/index.html)


> 生效日期：2026-12-26 · 适用版本：v0.1.0-beta.1 及后续 Beta 版本
> 核心原则：**本地优先（local-first）**。没有云账号、没有遥测上报、不默认联网；只有你主动配置/触发的模型与在线工具会让数据离开本机。

## 1. 我们收集什么？

**HIVE 本身不收集、不上传任何个人数据，也没有分析/追踪/崩溃遥测 SDK。** 没有账号注册服务器；本地账号完全可选且只在本机。

## 2. 本地保存的数据与位置

| 数据 | 默认位置 | 说明 |
|---|---|---|
| 会话、记忆、运行记录、任务计划、上下文检查点 | `~/Library/Application Support/HiveHarness/agent.db`（SQLite） | 本机；不上传 |
| 配置 | `~/Library/Application Support/HiveHarness/config.json` | 模型/提供商/Agent/成本/外观设置；**不含 API Key** |
| 成本账本 | `~/Library/Application Support/HiveHarness/costs/ledger.jsonl` | 本机统计；不含 Key |
| 产物台账、检查点快照 | Application Support/HiveHarness/{artifacts,checkpoints} | 本机 |
| 团队 worktree/分支 | 工作区内 `.hive/worktrees/` + Git 分支 | 本机 Git 仓库 |
| 本地账号快照 | `<工作区>/.hive/local-account/account.json` | 仅显示名 + 非敏感设置；可选 |
| 工作区文件（含 Skills/MCP 配置等） | `~/Documents/HiveHarness/`（可被环境变量覆盖） | 用户文件；不上传 |

- 成本账本、运行日志、产物、记忆与工作区文件可能含敏感业务内容；请按本机数据保护。
- 本地账号 profile 中不包含 API Key、Gateway Token、聊天记录、记忆、工作区文件、成本账本、运行日志或产物；`LocalAccountStore` 在写入前会清空 Gateway Token。**API Key 永远只存 macOS Keychain**。

## 3. 数据何时离开本机？

以下操作由你主动配置或触发；HIVE 会直接连接对应服务，不经过项目维护者的服务器：

1. **云端模型**：你选择 OpenAI 兼容 / Responses / Anthropic 等 Provider 并发送消息时，提示词、对话上下文、必要的工具结果与附件会发送给该 Provider（受其隐私政策约束）。
2. **本地模型（Ollama）**：默认 `127.0.0.1:11434` 本机运行；不离开本机（除非你把它指向远端地址）。
3. **联网工具**：`web_search`、`web_fetch`、`http_get` 等会向目标搜索引擎/网站发送查询；HIVE 会做固定 IP/DNS 校验与必要的审批。
4. **受控浏览器**：访问你配置/审批的目标网站；默认禁止下载、隔离 profile、逐动作审批。
5. **在线工具/搜索增强（若启用）**：若你启用可选的在线 provider（如 Tavily/Jina Reader/SearXNG 等），查询词/目标 URL/必要上下文会发送给所选 provider；**默认关闭**，需你填写自己的 Key/端点并显式开启。
6. **MCP / 网关**：你启用的 MCP 服务器（stdio 或 Streamable HTTP）或本地 OpenAI 兼容网关会按其配置接收相应数据；网关默认仅 loopback 并需 Bearer Token。
7. **你主动导出的内容**：`hive capsule`、trace 导出、复制/分享截图、Git push、Issue 反馈等由你主动发起。

> 首次启动引导与设置会提醒这一点；使用云端/在线服务前请评估其隐私条款，不要把敏感数据发送给不信任的服务商。

## 4. 密钥与凭据

- Provider API Key、Gateway Token 等存 macOS Keychain；不同环境可用 `HIVE_KEYCHAIN_SERVICE` 隔离。
- 本仓库发布流程运行 `scripts/check_secrets.sh`（当前树 + 历史）；不提交真实 Key。
- HIVE 的脱敏器会尽量隐藏明显凭据（Bearer、`sk-`、`ghp_` 等），但不保证覆盖所有格式；请不要在工具输出/日志/截图中暴露真实 Key。
- 重装或重签名后读取已存 Key 时，macOS 可能弹出 Keychain 授权弹窗；由你本人选择是否允许；HIVE 不会绕过系统授权。

## 5. 本地账号（可选）

- 不收集邮箱/手机号/密码；无服务器上传；显示名与设置快照仅存本机 `.hive/local-account/account.json`。
- 你可跳过、重命名、删除；删除不影响 Keychain 中的 Key 或工作区文件。
- 卸载 App 通常不会删除 `~/Documents/HiveHarness/`；重装后可恢复设置。**请勿把账号文件或含私有 Base URL 的配置提交到公开仓库**。

## 6. 可用你的数据做的操作

- 导出/备份：复制数据目录、工作区、`.hive/local-account/account.json`；`hive capsule export`；`hive trace export`。
- 删除：设置中清空会话/删除技能等；退出 App 后删除对应本地文件/目录；删除本地账号。
- 撤回联网权限：关闭相关开关、清空/删除 Provider Key、停用 MCP/浏览器/在线工具。

## 7. 数据保留与安全

- 数据保留时长由你控制；HIVE 不会自动上传或云备份。检查点/产物可能有保留上限（见各文档）；请自行定期备份。
- 安全边界包括审批、Seatbelt、allowlist、Keychain、脱敏、供应链哈希/签名等，但**没有绝对安全**；Beta 未做第三方安全审计。

## 8. 测试与截图

- 仓库中的截图/视频来自隔离 QA 环境（独立 Bundle、空 Keychain、`/tmp` 数据、本机 Ollama）；不含真实 API Key、真实用户会话或用户名。
- 成本截图含 3 条 QA 演示 fixture（仅本机 QA 数据，用于展示按模型/未定价 UI），不是真实账单。

## 9. 第三方链接与变更

- 本说明中的链接指向第三方（如 Apple、模型/搜索服务商），其隐私实践适用其各自政策。
- 条款可能更新；重大变化会在 Release Notes/文档标注。问题请联系 GitHub Issues（脱敏）或维护者私下渠道。
