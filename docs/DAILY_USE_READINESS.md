# 日用就绪度评估（Beta 0.1.0）

> 结论：**可以作为首个公开测试版发布给愿意尝鲜的开发者/高级用户试用；还不是「装上就用」的成熟日用产品**。
> 本次把「P0 会直接挡住日用可信度」的问题尽可能在 Beta 前处理，并如实保留未做项。

## 评分（主观，基于本会话可复现证据）

| 维度 | 现状 | 说明 |
|---|---|---|
| 功能广度 | 高 | M1 N1–N5 + M2 N6–N12、UX-1、OBS-1、COST-2；对话/工具/沙箱/任务/团队/成本/可观测/供应链齐全 |
| 工程基线 | 中高 | Build + 408 tests/83 suites + secret scan 当前/历史 + 若干 live smoke；**UI 无自动化测试** |
| 真实链路 | 中 | 本机 Ollama 真实工具循环通过；**未用真实付费云端 Key 做 CUA E2E**；Chrome/SourceKit/sandbox 有 live 测试 |
| 可日用性（UI/UX） | 中 | CUA 真实点击发现并修了 12 类问题（含 1 个 P0 崩溃）；只验证深色系统外观；无浅色/可访问性/不同尺寸矩阵 |
| 安装/升级/恢复 | 中低 | Beta zip + DMG + SHA256 + 未公证提示已准备；**未 Developer ID 公证/自动更新**；备份恢复为手动文档流程 |
| 安全/隐私 | 中高（尚未第三方审计） | Keychain、审批/Seatbelt、默认关闭、secret scan、脱敏；系统 Keychain 授权弹窗由用户确认；QA 全程隔离无真实 Key |
| 可靠性 | 中 | 重启恢复/工具历史/团队崩溃已修；**团队重启不自动恢复、worktree 不自动清理、Automations 仅运行时轮询、失败运行不记账** 等仍为已知限制 |
| 文档/品牌 | 高 | 完整用户指南、功能矩阵、QA 报告、图标、README、演示视频/截图、许可证 |

## 本轮已完成的 P0/P1（详见 BETA_QA_REPORT）

- [x] 隔离 QA 环境（`HIVE_DATA_DIR` / `HIVE_WORKSPACE` / `HIVE_KEYCHAIN_SERVICE`）+ fresh QA bundle，避免真实 Key/数据
- [x] 真实本机模型 E2E（Ollama Flint）：对话、工具调用、用量、运行日志、重启恢复
- [x] **P0 修复**：设置→团队同步 git 触发 AttributeGraph 崩溃 → 异步缓存审查/Git 检测
- [x] **P1 修复**：重启后工具循环中间消息显示为大量「正在思考…」→ 加载展示过滤 + 回归测试
- [x] **P1 修复**：任务看板遮挡/默认展开/透明度/行挤压/>2 项 popover 塌缩 → header popover、实底、更多菜单、固定滚动高度
- [x] **P1 修复**：任务入口 SF Symbol 空白 → 可用 checklist + 任务/进度
- [x] **P1 修复**：设置默认打开模型触发 Keychain 授权阻塞 → 默认外观；文档说明首次授权
- [x] P2 文案/视觉：成本重复标签、空状态提示、About Alpha→Beta、GitHub 链接品牌色、外观推荐值
- [x] 开发者选项分组：常用 11 / 开发者 7（默认折叠）；设置页 700pt 全部可见
- [x] 首次启动 3 步引导 + 可选本地账号（非敏感设置快照/重装恢复，CUA 实测）+ 条款与隐私确认 + TERMS/PRIVACY
- [x] 折叠侧栏会话图标对齐；开发者选项默认折叠；工具页 6 个本地实用工具开关 + 可选 Jina/Tavily 在线增强（默认关闭）
- [x] 完整用户指南 `docs/USER_GUIDE.md`（16 章）+ 内置帮助新增 Beta/本地账号/条款/工具主题
- [x] App 图标「蜂巢之门 / The Hive Gate」（1024/icns/256/品牌标记，HIG 参考）+ bundle 接入
- [x] README 重构（286 行；截图 6 张 + 视频 + 图标 + 路线/限制/许可）+ `docs/FEATURES.md`
- [x] 窗口级截图（`screencapture -l`）与 17.7s 演示视频；QA 报告
- [x] LICENSE GPL-3.0、版本 `0.1.0-beta.1`、Release Notes、SHA256、Beta zip/DMG、GitHub prerelease

## 仍未达到「普通用户日用」的 P0（Beta 必须标注）

1. **没有 Developer ID 签名与 Apple 公证 / 自动更新**：其他 Mac 首次打开需要按 Release 说明绕过 quarantine；团队分发/自动升级不适用。
2. **真实付费云模型 E2E 未验证**：只用本地 Ollama 做了真实工具循环；云端错误/限流/费用以用户自测为准。
3. **首次 Keychain 授权是系统弹窗**：签名更新后读取旧 Key 可能要求用户点「始终允许」；无法自动化替代。
4. **备份/恢复是手动流程**（用户指南第 11 章）；无内置自动备份/一键恢复/版本迁移。
5. **UI 覆盖有限**：仅深色系统外观、默认窗口 1040×720；未测浅色/小窗口/缩放/VoiceOver；无自动 UI 回归。
6. **可靠性限制**：团队/后台任务重启不自动续跑；worktree 不自动清理；Automations 不补跑错过 cron；失败运行不计费；并发预算可能小幅超出。

## 建议的日用化下一步（Beta 之后）

- P0：Developer ID + 公证 + Sparkle/自动更新；真实付费云端 E2E 与错误恢复；内置备份/迁移；关键 UI 的 XCUITest/截图回归；浅色/多尺寸/VoiceOver。
- P1：团队恢复/清理/合并后测试门禁；Automations 补跑/常驻；Mac CUA（审批/同意边界）；OTLP 推送 + UI trace viewer；供应链自动盖章；DSH 自动发现。
- 建议让 5–10 位 willing beta testers 使用 1–2 周，按 BETA_QA_REPORT 的流程收集问题。

## 本次发布决策

**Go for public Beta**（with explicit limitations）：目标用户是愿意尝鲜的开发者/高级用户，使用独立工作区并先备份数据；不属于稳定生产/普通用户默认日用版本。发布说明、README、帮助与关于页都明确标注 Beta 风险。
