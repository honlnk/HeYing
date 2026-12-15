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
# 签名身份：优先使用自签名证书 `HeYing Local Code Signing`，它的 designated requirement
# 固定为「bundle id + 证书叶子哈希」，跨版本重打包后 TCC「输入监控」授权仍有效。
# 找不到签名身份时退回 ad-hoc（requirement 变成 cdhash，每次打包都会要求重新授权）。
#
# 两种取得证书的方式：
#   1. 本机：`HEYING_CODESIGN_KEYCHAIN` 指向的钥匙串 + 密码文件（默认）
#   2. CI：`HEYING_CODESIGN_P12_BASE64` / `HEYING_CODESIGN_P12_PASSWORD`（base64 的 p12 与密码），
#      脚本会创建临时钥匙串导入证书，退出时清理
SIGN_IDENTITY="${HEYING_CODESIGN_IDENTITY:-HeYing Local Code Signing}"
SIGN_KEYCHAIN="${HEYING_CODESIGN_KEYCHAIN:-$HOME/Library/Keychains/heying-signing.keychain-db}"
SIGN_PASSWORD_FILE="${HEYING_CODESIGN_PASSWORD_FILE:-$HOME/.config/heying/signing-keychain-password}"
SIGN_KEYCHAIN_PASSWORD=""
TEMP_KEYCHAIN=""
TEMP_KEYCHAIN_DIR=""
PREVIOUS_CHAINS=""

cleanup_temp_keychain() {
    if [[ -n "$TEMP_KEYCHAIN" ]]; then
        if [[ -n "$PREVIOUS_CHAINS" ]]; then
            # shellcheck disable=SC2086
            security list-keychains -d user -s $PREVIOUS_CHAINS >/dev/null 2>&1 || true
        fi
        security delete-keychain "$TEMP_KEYCHAIN" >/dev/null 2>&1 || true
    fi
    if [[ -n "$TEMP_KEYCHAIN_DIR" ]]; then
        rm -rf "$TEMP_KEYCHAIN_DIR" 2>/dev/null || true
    fi
}
on_exit() {
    local code=$?
    cleanup_temp_keychain
    exit "$code"
}
# Bash 3.2 的 EXIT trap 末尾命令成功时会吞掉原始退出码，这里显式保留。
trap on_exit EXIT

if [[ -n "${HEYING_CODESIGN_P12_BASE64:-}" ]]; then
    if [[ -z "${HEYING_CODESIGN_P12_PASSWORD:-}" ]]; then
        echo "错误：设置了 HEYING_CODESIGN_P12_BASE64 但缺少 HEYING_CODESIGN_P12_PASSWORD" >&2
        exit 1
    fi
    TEMP_KEYCHAIN_DIR="$(mktemp -d "${TMPDIR:-/tmp}/heying-codesign.XXXXXX")"
    P12_PATH="$TEMP_KEYCHAIN_DIR/signing.p12"
    # 兼容带换行的 base64：先去掉空白，再按单行解码。
    if ! printf '%s' "$HEYING_CODESIGN_P12_BASE64" | tr -d ' \t\r\n' | openssl base64 -d -A -out "$P12_PATH" 2>/dev/null; then
        echo "错误：HEYING_CODESIGN_P12_BASE64 不是合法的 base64" >&2
        exit 1
    fi
    TEMP_KEYCHAIN="$TEMP_KEYCHAIN_DIR/ci-signing.keychain-db"
    SIGN_KEYCHAIN_PASSWORD="$(openssl rand -hex 24)"
    security create-keychain -p "$SIGN_KEYCHAIN_PASSWORD" "$TEMP_KEYCHAIN"
    security set-keychain-settings -lut 21600 "$TEMP_KEYCHAIN"
    security unlock-keychain -p "$SIGN_KEYCHAIN_PASSWORD" "$TEMP_KEYCHAIN"
    if ! security import "$P12_PATH" -k "$TEMP_KEYCHAIN" -P "$HEYING_CODESIGN_P12_PASSWORD" \
        -T /usr/bin/codesign -T /usr/bin/security >/dev/null; then
        echo "错误：导入签名证书失败（请检查 p12 密码与内容）" >&2
        exit 1
    fi
    security set-key-partition-list -S apple-tool:,apple:,codesign: \
        -s -k "$SIGN_KEYCHAIN_PASSWORD" "$TEMP_KEYCHAIN" >/dev/null 2>&1
    rm -f "$P12_PATH"
    PREVIOUS_CHAINS="$(security list-keychains -d user | tr -d '"' | tr '\n' ' ')"
    # shellcheck disable=SC2086
    security list-keychains -d user -s "$TEMP_KEYCHAIN" $PREVIOUS_CHAINS
    SIGN_KEYCHAIN="$TEMP_KEYCHAIN"
elif [[ -f "$SIGN_KEYCHAIN" && -f "$SIGN_PASSWORD_FILE" ]]; then
    SIGN_KEYCHAIN_PASSWORD="$(cat "$SIGN_PASSWORD_FILE")"
fi

CODESIGN_ARGS=(--force --timestamp=none)
# 注意：Bash 3.2 在非 UTF-8 locale 下会把紧邻 `$VAR` 的中文标点吞进变量名，
# 这里一律用「前缀 + 变量 + 后缀」的拼接写法，避免 unbound variable。
if [[ -n "$SIGN_KEYCHAIN_PASSWORD" && -f "$SIGN_KEYCHAIN" ]] && \
   security find-identity -p codesigning "$SIGN_KEYCHAIN" 2>/dev/null | LC_ALL=C grep -Fq "$SIGN_IDENTITY"; then
    if [[ -z "$TEMP_KEYCHAIN" ]] && ! security list-keychains -d user | LC_ALL=C grep -Fq "$SIGN_KEYCHAIN"; then
        PREVIOUS_CHAINS="$(security list-keychains -d user | tr -d '"' | tr '\n' ' ')"
        # shellcheck disable=SC2086
        security list-keychains -d user -s "$SIGN_KEYCHAIN" $PREVIOUS_CHAINS
    fi
    security unlock-keychain -p "$SIGN_KEYCHAIN_PASSWORD" "$SIGN_KEYCHAIN" >/dev/null
    CODESIGN_ARGS+=(--sign "$SIGN_IDENTITY" --keychain "$SIGN_KEYCHAIN")
    echo "    身份: ${SIGN_IDENTITY}"
else
    if [[ -n "${HEYING_CODESIGN_P12_BASE64:-}" ]]; then
        # 显式传入了 p12 却找不到可用身份，不能静默退回 ad-hoc（会让每次更新重新授权）。
        echo "错误：已导入 p12，但钥匙串中没有可用于签名的身份（证书可能已过期或未包含私钥）：${SIGN_IDENTITY}" >&2
        exit 1
    fi
    CODESIGN_ARGS+=(--sign -)
    echo "    身份: ad-hoc（未找到自签名身份；重打包后需重新授权输入监控）"
fi
codesign "${CODESIGN_ARGS[@]}" "$APP_DIR"

echo "==> 校验"
codesign --verify --deep --strict "$APP_DIR"
codesign -d -r- "$APP_DIR" 2>&1 | grep '^designated' || true
plutil -lint "$CONTENTS/Info.plist" >/dev/null
echo "完成: $APP_DIR"
