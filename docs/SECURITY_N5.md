# N5 安全收尾

> 路线图 M1 / N5。实现：`GatewayTokenStore.swift`、`EgressGuard.swift`、`PinnedHTTPClient.swift`、`URLSafety.swift`、`HTTPGetTool.swift`、`AgentLoop.swift`、`AppState.swift`。
> 测试：`GatewayTokenStoreTests`、`EgressGuardTests`、`PinnedHTTPTests`。

## 1. 网关 Token 移入 Keychain

- Keychain service：`com.hiveharness.app`，account：`gateway.bearer_token`
- 运行时 `AppState.gatewayToken` 优先读 Keychain；旧 `config.gateway.token` 仅作迁移来源
- 迁移触发：
  - 打开设置 → 网关（`GatewaySettingsView.onAppear`）
  - 启动网关 `startGateway`
  - 保存配置 `saveConfig`
- 迁移成功：写入 Keychain 并清空 config 字段；保存时不再写明文
- 迁移失败：**保留旧字段 + 设置 `gatewayError` 提示**，不静默丢 Token；本次仍可用旧值
- UI：SecureField 使用草稿 `tokenDraft`；「启动网关」「保存配置」「关闭设置」时提交到 Keychain；config.json 不再新增明文 token
- 测试：Keychain 读写/trim/空值删除、旧 config token 迁移、Keychain 失败不谎报迁移

> 首次读写 Keychain 可能触发 macOS 授权/签名提示；Token 只在需要时读取（设置/启动），不在 App 启动时无条件扫描。

## 2. `http_get` DNS pinning（连接固定 IP）

默认 `HTTPGetTool()` 不再用普通 URLSession 解析域名，而是 `PinnedHTTPClient`：

1. `URLSafety.validateAndResolve` 解析 host 的全部地址并校验（拒绝私网/IPv6 绕过/数字 IP）
2. 选一个公网 IP（优先 IPv4），用 `/usr/bin/curl --resolve host:port:ip` 把 URL host 固定到该 IP
3. 保留原始 URL host 用于 Host / TLS SNI / 证书校验，因此不是“连 IP 后关校验”
4. **每个重定向目标都重新校验 + 重新解析/固定**；手动处理 301/302/303/307/308，最多 5 跳；不依赖 `curl -L`
5. 禁用代理：`--noproxy *` 且清除 `http_proxy/https_proxy/all_proxy` 环境变量，避免绕过固定目标
6. 额外拒绝 URL 内嵌 `user:pass@` 凭据；只允许 `http/https`；`--proto =http,https`
7. 不使用 `--insecure`；超时 20s；重定向到私网会在发第二跳前被拒绝

测试：
- `curlArguments` 断言 `--resolve`、`--noproxy *`、`--proto =http,https`、无 `-L/--insecure`
- mock curl：断言实际传给 curl 的 `--resolve example.com:443:93.184.216.34`
- 302 到 `http://127.0.0.1/`：只发首跳，重定向校验直接拒绝
- live（`HIVE_PINNED_HTTP_LIVE=1`）：默认 HTTPGetTool 拉取 `https://example.com/` → HTTP 200 / Example Domain

限制：
- 依赖 macOS 自带 `/usr/bin/curl`；缺失时报可操作错误
- 不支持需要环境代理的网络；企业代理环境需后续加入显式代理策略（必须同时保留 pinning）
- 测试注入 `URLSession`(mock URLProtocol) 仍走原 URLSession 路径，仅用于测试，不用于 App
- 重定向到另一个公网 host 允许（重新校验/固定）；如需域名 allowlist 可在后续加入
- curl 下载完整响应后再由工具截断 16k 展示/256k 文本；后续可加 `--max-filesize`

## 3. `http_get` taint 外发守卫

- 每次 run 创建内存 `RunEgressTaint`；当 `http_get`/`web_search` **成功返回**内容后标记 tainted
- 之后同一 run 内再次调用 `http_get`/`web_search`：
  - `EgressGuard.requiresFreshApproval(tainted: true, tool:)` → true
  - 审批请求带 `forcePrompt: true`
  - `ApprovalLeaseStore.isAllowed(request:)` 对 `forcePrompt` 永远返回 false → **不复用 10 分钟审批租约**
  - 审批 detail 追加 `[taint guard]` 说明；运行台账 `approval` 事件 metadata `taint=1`
- 非联网工具（read/write/git/run_command 等）不因 taint 强制重审；run 结束 taint 清零
- 测试：
  - AgentLoop 用 fake web tools：两次 http_get，第二次 `forcePrompt == true`，approval 事件 `taint=0/1`
  - 已存在的 always 租约对 forcePrompt 请求无效；普通请求仍可复用
  - 无 taint 时第二次请求仍可复用租约（由 forcePrompt=false 表示）

限制：
- 这是**保守的审批强化**，不是内容级 DLP：不判断请求是否真的携带网页内容；只要本轮读过网页，后续联网一律重新确认
- 不覆盖 `shell` / `run_command` 的网络外发（`run_command` 默认禁网；full `shell` 本身已有审批）；后续可将 taint 接入 egress allowlist
- 只标记成功返回的 `http_get`/`web_search`；错误响应不会标记

## 验收清单

- [x] `GatewayTokenStoreTests`: 2 tests
- [x] `EgressGuardTests`: 4 tests（含 AgentLoop 集成）
- [x] `PinnedHTTPTests`: 5 tests（4 deterministic + 1 live）
- [x] `HIVE_PINNED_HTTP_LIVE=1 ./scripts/test.sh --filter PinnedHTTPTests` → HTTP 200 example.com
- [x] 全量 `./scripts/test.sh` → 322 tests / 64 suites
- [x] `./scripts/check_secrets.sh` + `--history`
- [x] HIVE App 重建并运行
