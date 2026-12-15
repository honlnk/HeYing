#!/bin/sh
# 一键同步鹤影双端应用版本号（macos/Resources/Info.plist 与 android/app/build.gradle.kts）。
#
# 用法：
#   macos/scripts/bump-version.sh 0.2.0
#   macos/scripts/bump-version.sh 0.2.0-beta.1
#
# 同步内容：
#   1. macOS:   CFBundleShortVersionString → 目标语义化版本号，CFBundleVersion → 变更时自动递增
#   2. Android: versionName → 目标语义化版本号，versionCode → 变更时自动递增

set -eu

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
cd "$REPO_ROOT"

fail() { printf '✖ %s\n' "$1" >&2; exit 1; }

VERSION="${1:-}"
[ -n "$VERSION" ] || fail "用法：macos/scripts/bump-version.sh <x.y.z[-pre]>（例如 0.2.0）"
printf '%s' "$VERSION" | grep -qE '^[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$' \
  || fail "版本号必须符合 semver（x.y.z 或 x.y.z-beta.1），收到：${VERSION}"

TAG="v${VERSION}"
if git rev-parse -q --verify "refs/tags/${TAG}" >/dev/null 2>&1; then
  fail "本地已存在 tag ${TAG}，请换一个版本号。"
fi

PLIST="macos/Resources/Info.plist"
GRADLE="android/app/build.gradle.kts"
[ -f "$PLIST" ] || fail "找不到 ${PLIST}"
[ -f "$GRADLE" ] || fail "找不到 ${GRADLE}"

OLD_SHORT="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")"
OLD_BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$PLIST")"

OLD_ANDROID_VER="$(sed -nE 's/^[[:space:]]*versionName[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$GRADLE" | head -n 1)"
OLD_ANDROID_CODE="$(sed -nE 's/^[[:space:]]*versionCode[[:space:]]*=[[:space:]]*([0-9]+).*/\1/p' "$GRADLE" | head -n 1)"
[ -n "$OLD_ANDROID_VER" ] && [ -n "$OLD_ANDROID_CODE" ] \
  || fail "无法从 ${GRADLE} 解析 versionName / versionCode"

if [ "$OLD_SHORT" = "$VERSION" ] && [ "$OLD_ANDROID_VER" = "$VERSION" ]; then
  fail "双端版本号均已是 ${VERSION}，未作修改。"
fi

# 1. 更新 macOS Info.plist
if [ "$OLD_SHORT" != "$VERSION" ]; then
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
    || fail "macOS 写入校验失败（short=${NEW_SHORT}，build=${VERIFY_BUILD}）。"
  printf '✔ macOS   版本号已同步：%s (%s) → %s (%s)\n' "$OLD_SHORT" "$OLD_BUILD" "$NEW_SHORT" "$VERIFY_BUILD"
else
  printf '• macOS   版本号已是 %s (%s)，跳过\n' "$OLD_SHORT" "$OLD_BUILD"
fi

# 2. 更新 Android build.gradle.kts
if [ "$OLD_ANDROID_VER" != "$VERSION" ]; then
  NEW_ANDROID_CODE="$((OLD_ANDROID_CODE + 1))"
  python3 - "$GRADLE" "$VERSION" "$NEW_ANDROID_CODE" <<'PY'
import pathlib, re, sys
path = pathlib.Path(sys.argv[1])
ver, code = sys.argv[2], sys.argv[3]
text = path.read_text(encoding="utf-8")
text, n1 = re.subn(r'(versionCode\s*=\s*)\d+', rf'\g<1>{code}', text, count=1)
text, n2 = re.subn(r'(versionName\s*=\s*)"[^"]+"', rf'\g<1>"{ver}"', text, count=1)
if n1 != 1 or n2 != 1:
    sys.exit(f"替换失败: versionCode={n1}, versionName={n2}")
path.write_text(text, encoding="utf-8")
PY
  VERIFY_ANDROID_VER="$(sed -nE 's/^[[:space:]]*versionName[[:space:]]*=[[:space:]]*"([^"]+)".*/\1/p' "$GRADLE" | head -n 1)"
  VERIFY_ANDROID_CODE="$(sed -nE 's/^[[:space:]]*versionCode[[:space:]]*=[[:space:]]*([0-9]+).*/\1/p' "$GRADLE" | head -n 1)"
  [ "$VERIFY_ANDROID_VER" = "$VERSION" ] && [ "$VERIFY_ANDROID_CODE" = "$NEW_ANDROID_CODE" ] \
    || fail "Android 写入校验失败（versionName=${VERIFY_ANDROID_VER}，versionCode=${VERIFY_ANDROID_CODE}）。"
  printf '✔ Android 版本号已同步：%s (%s) → %s (%s)\n' "$OLD_ANDROID_VER" "$OLD_ANDROID_CODE" "$VERIFY_ANDROID_VER" "$VERIFY_ANDROID_CODE"
else
  printf '• Android 版本号已是 %s (%s)，跳过\n' "$OLD_ANDROID_VER" "$OLD_ANDROID_CODE"
fi

printf '\n后续步骤：\n'
printf '  1. 提交改动并合并进 main\n'
printf '  2. git tag %s && git push origin %s\n' "$TAG" "$TAG"
printf '  3. 等待 GitHub Actions 构建完成，检查 https://heying.honlnk.com 已展示新版本\n'
