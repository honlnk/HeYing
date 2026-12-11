#!/bin/bash
# 编译 Release 产物并组装本地签名应用包。
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CONFIGURATION="${CONFIGURATION:-release}"
APP_DIR="$ROOT/dist/HeYing.app"
CONTENTS="$APP_DIR/Contents"

echo "==> swift build -c $CONFIGURATION --product HeYingApp"
swift build -c "$CONFIGURATION" --product HeYingApp

BIN_PATH="$(swift build -c "$CONFIGURATION" --show-bin-path)/HeYingApp"
if [[ ! -x "$BIN_PATH" ]]; then
    echo "找不到编译产物: $BIN_PATH" >&2
    exit 1
fi

echo "==> 组装 $APP_DIR"
rm -rf "$APP_DIR"
mkdir -p "$CONTENTS/MacOS" "$CONTENTS/Resources/rime"

cp "$BIN_PATH" "$CONTENTS/MacOS/HeYingApp"
cp "$ROOT/Resources/Info.plist" "$CONTENTS/Info.plist"
cp "$ROOT/Resources/rime/heying_notifier.lua" "$CONTENTS/Resources/rime/heying_notifier.lua"
printf 'APPL????' > "$CONTENTS/PkgInfo"

# 清理可能影响签名校验的扩展属性。
xattr -cr "$APP_DIR" 2>/dev/null || true

echo "==> codesign (ad-hoc)"
codesign --force --sign - --timestamp=none "$APP_DIR"

echo "==> 校验"
codesign --verify --deep --strict "$APP_DIR"
plutil -lint "$CONTENTS/Info.plist" >/dev/null
echo "完成: $APP_DIR"
