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
cp "$ROOT/Resources/AppIcon.icns" "$CONTENTS/Resources/AppIcon.icns"
cp "$ROOT/Resources/rime/heying_notifier.lua" "$CONTENTS/Resources/rime/heying_notifier.lua"
for lproj in "$ROOT"/Resources/*.lproj; do
    [[ -d "$lproj" ]] && cp -R "$lproj" "$CONTENTS/Resources/"
done
printf 'APPL????' > "$CONTENTS/PkgInfo"

# 清理可能影响签名校验的扩展属性。
xattr -cr "$APP_DIR" 2>/dev/null || true

echo "==> codesign"
# 本地签名身份：优先使用自签名证书，重打包后 TCC 授权仍有效；
# 找不到时退回 ad-hoc（cdhash 会变，重打包后需要重新授权输入监控）。
SIGN_IDENTITY="${HEYING_CODESIGN_IDENTITY:-HeYing Local Code Signing}"
SIGN_KEYCHAIN="${HEYING_CODESIGN_KEYCHAIN:-$HOME/Library/Keychains/heying-signing.keychain-db}"
SIGN_PASSWORD_FILE="${HEYING_CODESIGN_PASSWORD_FILE:-$HOME/.config/heying/signing-keychain-password}"

CODESIGN_ARGS=(--force --timestamp=none)
if [[ -f "$SIGN_KEYCHAIN" && -f "$SIGN_PASSWORD_FILE" ]] && \
   security find-identity -v -p codesigning "$SIGN_KEYCHAIN" 2>/dev/null | LC_ALL=C grep -Fq "$SIGN_IDENTITY"; then
    if ! security list-keychains -d user | LC_ALL=C grep -Fq "$SIGN_KEYCHAIN"; then
        PREVIOUS_CHAINS="$(security list-keychains -d user | tr -d '"' | tr '\n' ' ')"
        # shellcheck disable=SC2086
        security list-keychains -d user -s "$SIGN_KEYCHAIN" $PREVIOUS_CHAINS
    fi
    security unlock-keychain -p "$(cat "$SIGN_PASSWORD_FILE")" "$SIGN_KEYCHAIN" >/dev/null
    CODESIGN_ARGS+=(--sign "$SIGN_IDENTITY" --keychain "$SIGN_KEYCHAIN")
    echo "    身份: $SIGN_IDENTITY"
else
    CODESIGN_ARGS+=(--sign -)
    echo "    身份: ad-hoc（未找到本地签名身份；重打包后需重新授权输入监控）"
fi
codesign "${CODESIGN_ARGS[@]}" "$APP_DIR"

echo "==> 校验"
codesign --verify --deep --strict "$APP_DIR"
plutil -lint "$CONTENTS/Info.plist" >/dev/null
echo "完成: $APP_DIR"
