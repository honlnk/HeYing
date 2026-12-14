#!/bin/bash
# 编译 Release 产物、签名并封装为 macOS DMG 安装包（Apple Silicon / arm64）。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

PLIST="$ROOT/Resources/Info.plist"
VERSION="${VERSION:-$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$PLIST")}"
if [[ -z "$VERSION" ]]; then
    echo "无法从 $PLIST 读取 CFBundleShortVersionString" >&2
    exit 1
fi

ARCH="${ARCH:-aarch64}"
APP_DIR="$ROOT/dist/HeYing.app"
DMG_NAME="HeYing_${VERSION}_${ARCH}.dmg"
DMG_PATH="$ROOT/dist/$DMG_NAME"
VOL_NAME="鹤影 ${VERSION}"

# 1. 构建并签名 .app
bash "$ROOT/scripts/build_app.sh"

if [[ ! -d "$APP_DIR" ]]; then
    echo "找不到应用包: $APP_DIR" >&2
    exit 1
fi

# 2. 组装 DMG 暂存目录（包含 HeYing.app 与 /Applications 软链）
STAGING_DIR="$(mktemp -d "${TMPDIR:-/tmp}/heying-dmg.XXXXXX")"
cleanup() {
    rm -rf "$STAGING_DIR" 2>/dev/null || true
}
trap cleanup EXIT

cp -R "$APP_DIR" "$STAGING_DIR/HeYing.app"
ln -s /Applications "$STAGING_DIR/Applications"

# 3. 打包只读压缩 DMG
echo "==> 生成 $DMG_PATH"
rm -f "$DMG_PATH"
hdiutil create \
    -volname "$VOL_NAME" \
    -srcfolder "$STAGING_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH" >/dev/null

# 4. 校验 DMG 完整性
echo "==> 校验 DMG"
hdiutil verify "$DMG_PATH" >/dev/null
ls -lh "$DMG_PATH"
echo "完成: $DMG_PATH"
