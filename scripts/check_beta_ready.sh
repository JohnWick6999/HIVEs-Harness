#!/bin/bash
# Beta 发布前静态检查：素材/文档/图标/版本/密钥/公开面隐私/本地链接。
set -uo pipefail
cd "$(dirname "$0")/.."
FAIL=0
fail(){ echo "❌ $*"; FAIL=1; }
ok(){ echo "✅ $*"; }

required=(
  README.md LICENSE ROADMAP.md design/icon/AppIcon.icns design/icon/app-icon-1024.png
  docs/USER_GUIDE.md docs/FEATURES.md docs/BETA_QA_REPORT.md docs/DAILY_USE_READINESS.md
  docs/DEVELOPER_OPTIONS.md docs/DESIGN_ICON.md docs/RELEASE_NOTES_v0.1.0-beta.1.md
  docs/TERMS.md docs/PRIVACY.md docs/TOOLS_RESEARCH.md README.en.md
  docs/help/index.html docs/help/en/index.html docs/help/zh/index.html
  docs/assets/icon-256.png
  docs/assets/screenshots/01-chat.png docs/assets/screenshots/02-task-capsule.png
  docs/assets/screenshots/03-task-board.png docs/assets/screenshots/04-models.png
  docs/assets/screenshots/05-team.png docs/assets/screenshots/06-cost.png
  docs/assets/screenshots/07-onboarding.png docs/assets/screenshots/08-local-account.png
  docs/assets/screenshots/09-tools.png docs/assets/screenshots/10-onboarding-restore.png
  docs/assets/screenshots/11-appearance.png docs/assets/screenshots/12-chat-en.png
  docs/assets/screenshots/13-help-en.png docs/assets/screenshots/14-sidebar-collapsed.png
  docs/assets/screenshots/15-html-help.png
  docs/assets/media/hive-beta-demo.mp4 docs/assets/media/hive-beta-demo-poster.png
  scripts/make_beta_media.py scripts/release_beta.sh
)
for f in "${required[@]}"; do [ -s "$f" ] || fail "缺少或空文件: $f"; done
[ "$FAIL" = 0 ] && ok "发布素材/文档/图标齐全"

echo '--- secret scans (current + history)'
./scripts/check_secrets.sh || fail "当前树 secret scan 失败"
./scripts/check_secrets.sh --history || fail "历史 secret scan 失败"

echo '--- 公开文档隐私扫描（真实用户路径/Key 模式）'
if grep -RInE '/Users/[A-Za-z0-9._-]+' README.md docs/*.md 2>/dev/null | grep -vE '(/Users/<|/Users/you|/Users/example|/Users/yourname)' ; then
  fail "README/docs 出现 /Users/<真实用户> 路径（请改为 ~ 或占位符）"
else ok "公开文档未出现真实 /Users 路径"; fi
if grep -RInE '(^|[^A-Za-z0-9_])pes([^A-Za-z0-9_]|$)' README.md docs/*.md scripts/Info.plist docs/assets 2>/dev/null | grep -vE 'README.*(response|types|Paste|describe|escape)' ; then
  fail "公开文档/素材出现用户名 pes"
else ok "公开文档/素材未出现用户名 pes"; fi
if [ -e .hive/local-account/account.json ] || git ls-files | grep -qE '(^|/)\.hive/local-account/account\.json$'; then fail "本地账号 profile 不应入库"; else ok "本地账号 profile 未入库"; fi
if grep -RInE '(sk-[A-Za-z0-9_-]{20,}|ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,}|AIza[0-9A-Za-z_-]{20,})' README.md docs/*.md 2>/dev/null | grep -vE 'example|xxxxxxxx|REDACTED|sk-example|sk-xxx|sk-your|placeholder'; then
  fail "公开文档疑似包含真实 Key"
else ok "公开文档未发现真实 Key 模式"; fi
if strings docs/assets/screenshots/*.png docs/assets/media/*.mp4 2>/dev/null | grep -E '(sk-[A-Za-z0-9_-]{20,}|ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})' | grep -vE 'example|xxxxxxxx|REDACTED'; then
  fail "截图/视频字符串中发现疑似真实 Key"
else ok "截图/视频未发现真实 Key 模式"; fi

echo '--- 公开文档本地链接检查'
python3 - <<'PY' || FAIL=1
import re, pathlib, sys
root=pathlib.Path('.')
files=[root/'README.md']+sorted((root/'docs').glob('*.md'))
missing=[]
for f in files:
    text=f.read_text(encoding='utf-8')
    for m in re.finditer(r'\[[^\]]*\]\(([^)]+)\)', text):
        target=m.group(1).split('#')[0].strip()
        if not target or target.startswith(('http://','https://','mailto:','#')): continue
        target=target.strip('<>')
        p=(f.parent/target).resolve()
        if not p.exists(): missing.append(f"{f}: {target}")
if missing:
    print('❌ 缺失链接:'); [print('  ', x) for x in missing]; sys.exit(1)
print('✅ 文档相对链接均可解析（README + docs/*.md）')
PY

echo '--- Beta 版本一致性'
grep -q '<string>0.1.0-beta.1</string>' scripts/Info.plist && ok "Info.plist 版本 0.1.0-beta.1" || fail "Info.plist 版本不是 0.1.0-beta.1"
grep -q '<string>AppIcon</string>' scripts/Info.plist && ok "Info.plist 含 CFBundleIconFile=AppIcon" || fail "Info.plist 缺少 CFBundleIconFile"
grep -q 'public static let version = "0.1.0-beta.1"' Sources/HiveHarnessCore/HiveHarnessCore.swift && ok "Core version = 0.1.0-beta.1" || fail "Core version 不一致"
grep -q '408 tests in 83 suites' README.md && ok "README 测试计数 408/83" || fail "README 测试计数不是 408/83"


echo '--- 双语 / HTML 帮助'
if [ -f README.en.md ] && grep -q 'README.md' README.en.md && grep -q 'README.en.md' README.md; then ok "README 中英互链"; else fail "README 中英互链缺失"; fi
if [ -f docs/help/en/index.html ] && [ -f docs/help/zh/index.html ]; then
  missing=""
  for a in overview install onboarding local-account language chat task-board models tools online-tools settings appearance agent team cost developer-options help keychain privacy terms backup troubleshooting faq limitations; do
    grep -q "id=\"$a\"" docs/help/en/index.html && grep -q "id=\"$a\"" docs/help/zh/index.html || missing="$missing $a"
  done
  if [ -n "$missing" ]; then fail "HTML 帮助缺少 anchors:$missing"; else ok "HTML 帮助双语 anchors 完整"; fi
  if grep -qE '(../zh/index.html|help/zh/index.html)' docs/help/en/index.html && grep -qE '(../en/index.html|help/en/index.html)' docs/help/zh/index.html; then ok "HTML 帮助中英互链"; else fail "HTML 帮助中英互链缺失"; fi
  if grep -q 'help/en/index.html' README.md && grep -q 'help/zh/index.html' README.md; then ok "README 链接双语 HTML 帮助"; else fail "README 缺 HTML 帮助链接"; fi
else fail "HTML 帮助文件缺失"; fi
if grep -q 'HelpHintButton' Sources/HiveHarness/Views/ToolsSettingsView.swift && grep -q 'HelpHintButton' Sources/HiveHarness/Views/LocalAccountView.swift && grep -q 'HelpDocumentation.open' Sources/HiveHarness/Views/HelpSettingsView.swift; then ok "软件内帮助入口/问号深链代码存在"; else fail "软件内帮助入口/问号代码缺失"; fi
if /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' scripts/Info.plist >/dev/null 2>&1; then :; fi

echo '--- App bundle（若已构建）'
APP=build/HiveHarness.app
if [ -d "$APP" ]; then
  [ -s "$APP/Contents/Resources/AppIcon.icns" ] && ok "App 内含 AppIcon.icns" || fail "App 缺 AppIcon.icns"
  [ -s "$APP/Contents/Resources/Help/en/index.html" ] && [ -s "$APP/Contents/Resources/Help/zh/index.html" ] && ok "App 内置双语 HTML 帮助" || fail "App 缺内置 HTML 帮助"
  [ -s "$APP/Contents/Resources/Help/en/assets/help.css" ] && [ -s "$APP/Contents/Resources/Help/en/anchor-tools.html" ] && [ -s "$APP/Contents/Resources/Help/en/assets/icon-256.png" ] && ok "内置帮助 Safari 兼容资源/深链跳转页齐全" || fail "内置帮助 Safari 资源/深链跳转页缺失"
  /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist" 2>/dev/null | grep -q '0.1.0-beta.1' && ok "App 版本 0.1.0-beta.1" || fail "App 版本不一致"
  codesign --verify --deep --strict "$APP" >/dev/null 2>&1 && ok "App 签名结构有效" || fail "App 签名校验失败"
  if find "$APP" -type f \( -name 'agent.db' -o -name 'config.json' -o -name '*.sqlite' -o -name 'ledger.jsonl' -o -name '*.env' \) | grep -q .; then fail "App bundle 混入数据/配置文件"; else ok "App bundle 未混入用户数据/配置"; fi
else echo "(跳过：$APP 尚未构建)"; fi

if [ "$FAIL" = 0 ]; then echo "🎉 Beta readiness checks passed."; else echo "⚠️ Beta readiness checks FAILED."; fi
exit "$FAIL"
