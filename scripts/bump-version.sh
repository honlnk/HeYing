#!/bin/sh
# 一键同步鹤影应用版本号（Resources/Info.plist）。
#
# 用法：
#   scripts/bump-version.sh 0.1.0
#   scripts/bump-version.sh 0.2.0-beta.1
#
# 同步内容：
#   1. CFBundleShortVersionString → 目标语义化版本号
#   2. CFBundleVersion            → 自动递增（首次设置时若指定 --build 可覆盖）

set -eu

cd "$(dirname "$0")/.."

fail() { printf '✖ %s\n' "$1" >&2; exit 1; }

VERSION="${1:-}"
[ -n "$VERSION" ] || fail "用法：scripts/bump-version.sh <x.y.z[-pre]>（例如 0.1.0）"
printf '%s' "$VERSION" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$' \
  || fail "版本号必须符合 semver（x.y.z 或 x.y.z-beta.1），收到：${VERSION}"

TAG="v${VERSION}"
if git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null 2>&1; then
  fail "本地已存在 tag ${TAG}，请换一个版本号。"
fi

PLIST="Resources/Info.plist"
[ -f "$PLIST" ] || fail "找不到 ${PLIST}"

OLD_SHORT="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
OLD_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"

[ "$OLD_SHORT" != "$VERSION" ] || fail "版本号未变化（当前已是 ${VERSION}）。"

if printf '%s' "$OLD_BUILD" | grep -qE '^[0-9]+$'; then
  NEW_BUILD="$((OLD_BUILD + 1))"
else
  NEW_BUILD="1"
fi

/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${VERSION}" "$PLIST"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${NEW_BUILD}" "$PLIST"

plutil -lint "$PLIST" >/dev/null

NEW_SHORT="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
VERIFY_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"
[ "$NEW_SHORT" = "$VERSION" ] && [ "$VERIFY_BUILD" = "$NEW_BUILD" ] \
  || fail "写入校验失败（short=${NEW_SHORT}，build=${VERIFY_BUILD}）。"

printf '✔ 版本号已同步：%s (%s) → %s (%s)\n' "$OLD_SHORT" "$OLD_BUILD" "$NEW_SHORT" "$NEW_BUILD"
printf '\n后续步骤：\n'
printf '  1. 提交改动并合并进 master\n'
printf '  2. git tag %s && git push origin %s\n' "$TAG" "$TAG"
printf '  3. 等待 GitHub Actions 构建完成，检查 https://heying.honlnk.com 已展示新版本\n'
