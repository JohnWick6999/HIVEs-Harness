#!/bin/bash
# 构建首个 Beta 并打包（不自动上传；上传/打标签见 README 发布记录或 --upload）。
# 用法: scripts/release_beta.sh [--upload]
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="0.1.0-beta.1"
TAG="v$VERSION"
DIST="dist"
APP="build/HiveHarness.app"
ZIP="$DIST/HIVE-Harness-$VERSION-macOS-arm64.zip"
DMG="$DIST/HIVE-Harness-$VERSION-macOS-arm64.dmg"
UPLOAD=0
[ "${1:-}" = "--upload" ] && UPLOAD=1

echo "== 1/6 检查工作区（发布构建应基于已提交版本）"
if [ -n "$(git status --porcelain)" ]; then
  echo "⚠️ 工作区有未提交改动：仍继续打包，但 Release 标签不会包含未提交文件。"
fi
CURRENT_COMMIT="$(git rev-parse --short HEAD)"

echo "== 2/6 build + tests + beta checks"
./scripts/build.sh
./scripts/test.sh
./scripts/check_beta_ready.sh

echo "== 3/6 release build + app bundle"
./scripts/make_app.sh release
[ -s "$APP/Contents/Resources/AppIcon.icns" ] || { echo "missing AppIcon.icns"; exit 1; }
codesign --verify --deep --strict "$APP"
/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist"

echo "== 4/6 打包 zip + dmg + SHA256"
rm -rf "$DIST"; mkdir -p "$DIST"
ditto -c -k --keepParent --sequesterRsrc "$APP" "$ZIP"
hdiutil create -volname "HIVE's Harness Beta" -srcfolder "$APP" -ov -format UDZO "$DMG" >/dev/null
( cd "$DIST" && shasum -a 256 "HIVE-Harness-$VERSION-macOS-arm64.zip" "HIVE-Harness-$VERSION-macOS-arm64.dmg" > SHA256SUMS.txt )
cat "$DIST/SHA256SUMS.txt"

echo "== 5/6 归档审计（不得含用户数据/凭据/工作区）"
if unzip -l "$ZIP" | grep -E '(^|/)(agent\.db|config\.json|ledger\.jsonl|costs/|checkpoints/|teams/|capsules/|evals/|\.env)( |$|/)'; then
  echo "❌ 发布 zip 混入用户数据/配置"; exit 1
else echo "✅ zip 未包含用户数据/配置"; fi
# 不用 grep -q：pipefail 下 unzip 可能因 SIGPIPE(141) 让已验证通过的管道误判失败。
if unzip -l "$ZIP" | grep -E 'Contents/MacOS/HiveHarness$' >/dev/null; then echo "✅ zip 含 HiveHarness 可执行文件"; else echo "❌ zip 缺可执行文件"; exit 1; fi
strings "$ZIP" 2>/dev/null | grep -E '(sk-[A-Za-z0-9_-]{20,}|ghp_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{20,})' | grep -vE 'example|xxxxxxxx|REDACTED' && { echo "❌ zip 字符串疑似含 Key"; exit 1; } || echo "✅ zip 字符串未发现真实 Key 模式"
ls -lh "$ZIP" "$DMG" "$DIST/SHA256SUMS.txt"

echo "== 6/6 完成"
echo "Commit: $CURRENT_COMMIT · Version: $VERSION"
echo "下一步（手动/可复现）:"
echo "  git tag -a $TAG -m \"HIVE's Harness $TAG\" && git push origin $TAG"
echo "  gh release create $TAG dist/HIVE-Harness-$VERSION-macOS-arm64.zip dist/HIVE-Harness-$VERSION-macOS-arm64.dmg dist/SHA256SUMS.txt --prerelease --title \"HIVE's Harness $TAG\" --notes-file docs/RELEASE_NOTES_v$VERSION.md"
if [ "$UPLOAD" = "1" ]; then
  echo "== upload (prerelease)"
  git tag -a "$TAG" -m "HIVE's Harness $TAG" 2>/dev/null || true
  git push origin "$TAG"
  gh release create "$TAG" "$ZIP" "$DMG" "$DIST/SHA256SUMS.txt" --prerelease --title "HIVE's Harness $TAG" --notes-file "docs/RELEASE_NOTES_v$VERSION.md"
fi
