# 鹤影 · HeYing v{{VERSION}}

小鹤双拼按需练习助手，支持 **macOS 完整版**（常驻菜单栏、卡顿自动浮现键位、拖拽晃动即关、鼠须管可选联动）与 **Android 轻量版**（悬浮 26 键键位面板、拖动定位、双击关闭、纯本地零联网）。

## 下载安装包

| 文件 | 适用平台 |
|---|---|
| `HeYing_{{VERSION}}_aarch64.dmg` | macOS 14.0+（Apple Silicon） |
| `HeYing_{{VERSION}}_android.apk` | Android 7.0+（目前仅针对 vivo / OriginOS 体验优化） |

## macOS 安装说明

> macOS 安装包采用**开源免签名分发路线**（未经过 Apple 开发者公证），浏览器直接下载后首次打开时系统安全提示属正常现象，按下方说明放行即可；使用终端一键安装命令可零警告完成安装。

### 终端一键安装（推荐，免 Gatekeeper 弹窗）

```bash
curl -fsSL https://raw.githubusercontent.com/honlnk/HeYing/main/macos/scripts/install.sh | sh
```

### 浏览器下载 DMG 后首次打开被拦截怎么办

未经过公证的应用会被 macOS Gatekeeper 拦截（提示「无法打开，因为无法验证开发者」或「已损坏」）。任选以下两种方式放行：

1. **系统设置** → **隐私与安全性** → 下拉到「安全性」一节 → 点击鹤影旁的「**仍要打开**」；
2. 或在终端执行：
   ```bash
   xattr -cr /Applications/HeYing.app
   ```
   然后正常打开即可。

## Android 安装与使用说明

> **适配说明**：Android 版目前仅针对 **vivo（OriginOS）** 的使用体验进行了实机优化（支持智慧侧边栏一键直开）；其他 Android 7.0+ 机型可正常安装并通过主页面开关使用，暂未逐一做系统级适配。

1. 下载 `HeYing_{{VERSION}}_android.apk` 并允许系统安装未知来源应用。
2. 首次打开后，按主页面引导授予「**显示在其他应用上层**（悬浮窗）」权限；本应用纯本地运行，不申请联网或无障碍权限。
3. 拖动面板可自由调整位置，**双击面板任意位置**即可关闭；vivo 机型可将鹤影加入「智慧侧边栏」实现一键直开悬浮键位图。

## 更多链接

- 项目官网（演示与最新版下载）：https://heying.honlnk.com
- 问题反馈：https://github.com/honlnk/HeYing/issues
