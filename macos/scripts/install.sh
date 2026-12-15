#!/bin/sh
# 鹤影（HeYing）macOS 一键安装脚本
#
# 用法：
#   curl -fsSL https://raw.githubusercontent.com/honlnk/HeYing/main/macos/scripts/install.sh | sh
#   curl -fsSL https://raw.githubusercontent.com/honlnk/HeYing/main/macos/scripts/install.sh | sh -s 0.1.0
#
# 原理：命令行 curl 下载的文件不带 com.apple.quarantine 隔离属性，
# Gatekeeper 不会拦截未签名应用，可实现零警告快速安装。

set -eu

REPO="honlnk/HeYing"
APP_BUNDLE="HeYing.app"
APP_DISPLAY="鹤影"
APP_EXEC="HeYingApp"
APP_DIR="/Applications"
LATEST_API="https://api.github.com/repos/${REPO}/releases/latest"

# --- 输出辅助 ---
if [ -t 1 ]; then
  BOLD="$(printf '\033[1m')"
  RED="$(printf '\033[31m')"
  GREEN="$(printf '\033[32m')"
  DIM="$(printf '\033[2m')"
  RESET="$(printf '\033[0m')"
else
  BOLD="" RED="" GREEN="" DIM="" RESET=""
fi

info() { printf '%s==>%s %s\n' "$BOLD" "$RESET" "$1"; }
ok() { printf '%s✔%s %s\n' "$GREEN" "$RESET" "$1"; }
fail() { printf '%s✖ 安装失败：%s%s\n' "$RED" "$1" "$RESET" >&2; exit 1; }

# --- 临时目录与清理 ---
TMP_DIR="$(mktemp -d 2>/dev/null || mktemp -d -t heying-install)"
MOUNT_DIR="${TMP_DIR}/dmg-mount"
MOUNTED=0

cleanup() {
  if [ "$MOUNTED" -eq 1 ]; then
    hdiutil detach "$MOUNT_DIR" -quiet >/dev/null 2>&1 || true
  fi
  rm -rf "$TMP_DIR" 2>/dev/null || true
}
trap cleanup EXIT

# --- 0. 平台与架构检查 ---
[ "$(uname -s)" = "Darwin" ] || fail "鹤影目前仅支持 macOS（14.0+）。"

ARCH="$(uname -m)"
case "$ARCH" in
  arm64) ASSET_SUFFIX="aarch64.dmg" ;;
  x86_64) fail "暂只提供 Apple Silicon（arm64）安装包，Intel Mac 暂不支持。详情见 https://heying.honlnk.com" ;;
  *) fail "无法识别的 CPU 架构：${ARCH}" ;;
esac

# --- 1. 解析版本与下载链接 ---
REQUESTED_VERSION="${1:-}"
VERSION=""
TAG=""
ASSET_NAME=""
DOWNLOAD_URL=""

if [ -n "$REQUESTED_VERSION" ]; then
  VERSION="${REQUESTED_VERSION#v}"
  TAG="v${VERSION}"
  ASSET_NAME="HeYing_${VERSION}_${ASSET_SUFFIX}"
  DOWNLOAD_URL="https://github.com/${REPO}/releases/download/${TAG}/${ASSET_NAME}"
  info "目标版本：${BOLD}${VERSION}${RESET}（${TAG}）"
else
  info "查询最新正式版本…"
  if RELEASE_JSON="$(curl -fsSL --connect-timeout 10 "$LATEST_API" 2>/dev/null)"; then
    TAG="$(printf '%s' "$RELEASE_JSON" \
      | grep -o '"tag_name":[[:space:]]*"[^"]*"' \
      | head -n 1 \
      | sed 's/.*"tag_name":[[:space:]]*"\([^"]*\)".*/\1/')"
  fi

  if [ -n "$TAG" ]; then
    VERSION="${TAG#v}"
    ASSET_NAME="HeYing_${VERSION}_${ASSET_SUFFIX}"
    DOWNLOAD_URL="https://github.com/${REPO}/releases/download/${TAG}/${ASSET_NAME}"
    info "最新版本：${BOLD}${VERSION}${RESET}（${TAG}）"
  else
    # GitHub API 限流或暂不可达时，直接走最新正式版固定直链兜底
    ASSET_NAME="HeYing_latest_${ASSET_SUFFIX}"
    DOWNLOAD_URL="https://github.com/${REPO}/releases/latest/download/${ASSET_NAME}"
    info "API 暂不可用，使用最新正式版直链下载…"
  fi
fi

# --- 2. 下载 DMG ---
DMG_PATH="${TMP_DIR}/${ASSET_NAME}"
info "下载 ${ASSET_NAME}…"
printf '%s     %s%s\n' "$DIM" "$DOWNLOAD_URL" "$RESET"
curl -fSL --retry 2 -o "$DMG_PATH" "$DOWNLOAD_URL" \
  || fail "下载失败（版本号可能不存在或网络中断）：${DOWNLOAD_URL}"
[ -s "$DMG_PATH" ] || fail "下载产物为空文件。"

# --- 3. 挂载 DMG 并复制 .app ---
mkdir -p "$MOUNT_DIR"
info "挂载 DMG…"
hdiutil attach -nobrowse -readonly -mountpoint "$MOUNT_DIR" "$DMG_PATH" >/dev/null \
  || fail "hdiutil 挂载失败（DMG 可能损坏，请重试）。"
MOUNTED=1

SOURCE_APP="${MOUNT_DIR}/${APP_BUNDLE}"
[ -d "$SOURCE_APP" ] || fail "DMG 内未找到 ${APP_BUNDLE}（包结构异常）。"

TARGET_APP="${APP_DIR}/${APP_BUNDLE}"

SUDO=""
if [ ! -w "$APP_DIR" ]; then
  command -v sudo >/dev/null 2>&1 || fail "${APP_DIR} 不可写且 sudo 不可用，请手动安装。"
  SUDO="sudo"
  info "${APP_DIR} 需要管理员权限，可能提示输入密码。"
fi

# 如旧版本正在运行则先退出
pkill -f "${TARGET_APP}/Contents/MacOS/${APP_EXEC}" 2>/dev/null || true

if [ -d "$TARGET_APP" ]; then
  info "移除旧版本…"
  $SUDO rm -rf "$TARGET_APP" || fail "无法删除旧版本 ${TARGET_APP}（可手动删除后重试）。"
fi

info "安装到 ${APP_DIR}…"
$SUDO cp -R "$SOURCE_APP" "$TARGET_APP" || fail "复制 ${APP_BUNDLE} 到 ${APP_DIR} 失败。"

hdiutil detach "$MOUNT_DIR" -quiet >/dev/null 2>&1 || true
MOUNTED=0

# --- 4. 防御性清除隔离属性 ---
$SUDO xattr -cr "$TARGET_APP" 2>/dev/null || true

# --- 5. 完成 ---
[ -d "$TARGET_APP" ] || fail "安装后未找到 ${TARGET_APP}。"
printf '\n'
if [ -n "$VERSION" ]; then
  ok "${BOLD}${APP_DISPLAY} ${VERSION}${RESET}${GREEN} 安装完成${RESET}"
else
  ok "${BOLD}${APP_DISPLAY} 最新版${RESET}${GREEN} 安装完成${RESET}"
fi
printf '    启动方式：聚焦搜索「%s」，或终端执行：\n' "$APP_DISPLAY"
printf '    %sopen -a "%s"%s\n' "$BOLD" "$TARGET_APP" "$RESET"
printf '\n'
printf '%s提示：首次启动请按引导授予「输入监控」权限；应用纯本地运行、不联网。%s\n' "$DIM" "$RESET"
