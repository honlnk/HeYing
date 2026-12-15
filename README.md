<div align="center">

<img src="macos/Resources/Assets/AppIcon-1024.png" width="96" height="96" alt="鹤影图标" />

# 鹤影 · HeYing

**小鹤双拼练习助手：macOS 按需唤起 + Android 悬浮键位面板**

常驻菜单栏 · 卡顿自动浮现键位 · 拖拽晃动即关 · 纯本地零联网

<p>
  <a href="https://heying.honlnk.com"><img src="https://img.shields.io/badge/%E5%AE%98%E7%BD%91-%E4%B8%8B%E8%BD%BD%E6%9C%80%E6%96%B0%E7%89%88-0284C7?style=flat-square" alt="项目官网与下载" /></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-111827?style=flat-square&logo=apple&logoColor=white" alt="macOS 14+" />
  <img src="https://img.shields.io/badge/Swift-SwiftUI-F05138?style=flat-square&logo=swift&logoColor=white" alt="Swift & SwiftUI" />
  <img src="https://img.shields.io/badge/Android-7.0%2B-3DDC84?style=flat-square&logo=android&logoColor=white" alt="Android 7.0+" />
  <img src="https://img.shields.io/badge/Rime-%E9%BC%A0%E9%A1%BB%E7%AE%A1%E5%8F%AF%E9%80%89%E8%81%94%E5%8A%A8-0F766E?style=flat-square" alt="鼠须管可选联动" />
  <img src="https://img.shields.io/badge/%E9%9A%90%E7%A7%81-%E4%B8%8D%E8%81%94%E7%BD%91%20%C2%B7%20%E4%BB%85%E9%A9%BB%E7%95%99%E5%86%85%E5%AD%98-2563EB?style=flat-square" alt="不联网 仅驻留内存" />
  <a href="LICENSE"><img src="https://img.shields.io/badge/License-MIT-16A34A?style=flat-square" alt="MIT License" /></a>
</p>

<br />

<img src="docs/assets/demo-stutter-hint.gif" width="760" alt="鹤影键位面板卡顿提示动态演示" />

<sub>键位面板「卡顿提示」模式：流畅输入时只显示简洁字母；停顿忘键时自动浮现小鹤双拼声韵母布局，音节完成后自动隐去。</sub>

</div>

---

## 为什么做鹤影

练习双拼最容易卡在两个地方：**刚上手时到处翻键位表打断思路，练熟一半后常驻键位图又太占视线、反而依赖看表**。

鹤影想做的是一个「需要时一秒出现、用完顺手甩掉」的轻量桌面练习伙伴：

- **卡顿提示，护航肌肉记忆**：流畅打字时键面保持干净的大号字母；一旦停顿超时、打出非法组合或按下退格，小鹤双拼的声母、韵母和零声母规则自动浮现；当前音节合法完成后自动隐去。也可以一键切为「常驻提示」。
- **两级面板，按需切换**：日常查键用紧凑的**键位面板**（单行摘要 + 26 个字母键），系统练习用**完整面板**（状态条 + 三栏横向历史卡片 + 完整美式虚拟键盘）。两个面板可无缝互切，不中断当前输入历史。
- **即用即走，关掉即焚**：只在菜单栏静默常驻，冷启动不弹窗。通过全局快捷键或菜单栏随时在鼠标所在屏幕右上角唤起；关闭面板后立即停止监听与通信，内存历史瞬间清空。
- **顺手的桌面交互**：拖拽面板快速左右晃动即可关闭，空白处右击直达设置，支持浅色 / 深色主题、三档字号缩放、两种面板独立调节不透明度（最低 30%），完整面板还支持点击穿透。
- **可选鼠须管（Rime）实时联动**：无需系统「辅助功能」权限，通过纯内存盘插件同步真实上屏汉字与剩余编码；未安装鼠须管时也能独立运行，完整显示按键与小鹤双拼还原的拼音。
- **克制的隐私边界**：只观察、不拦截、不改键，不联网、不截屏、不读取任何应用输入框，也不把输入内容写入磁盘。

---

## 界面预览

### 完整面板：按键 · 拼音 · 上屏三栏联动

连接鼠须管后，完整面板顶部以横向卡片记录最近输入，逐列对齐原始按键、双拼还原拼音与真实上屏汉字；键盘区按声母、韵母与按键余晖实时高亮。

<div align="center">
  <img src="docs/assets/demo-full-panel.gif" width="840" alt="鹤影完整面板三栏联动动态演示" />
</div>

### 浅色与深色主题

两级面板均支持跟随系统外观或手动指定浅色 / 深色主题。

| 键位面板（浅色） | 键位面板（深色） |
| :---: | :---: |
| <img src="docs/assets/keymap-panel-light.png" alt="键位面板浅色模式" /> | <img src="docs/assets/keymap-panel-dark.png" alt="键位面板深色模式" /> |

| 完整面板（浅色） | 完整面板（深色） |
| :---: | :---: |
| <img src="docs/assets/full-panel-light.png" alt="完整面板浅色模式" /> | <img src="docs/assets/full-panel-dark.png" alt="完整面板深色模式" /> |

> 未绑定鼠须管时，完整面板自动收起第三栏上屏占位，仅紧凑展示「按键 + 拼音」两行；键位面板单行摘要同样隐藏上屏段，界面不留多余空白。

---

## 快速开始

### 系统要求

- **操作系统**：macOS 14（Sonoma）及以上（已在 macOS 15 Apple Silicon 环境验证）。
- **构建环境**：已安装 Xcode Command Line Tools（支持 Swift 6.1，无需安装完整版 Xcode）。
- **可选输入法**：[鼠须管（Squirrel / Rime）](https://rime.im/) + 雾凇拼音 + 小鹤双拼，用于同步真实上屏文字。

### 下载安装

- **macOS（Apple Silicon）**：访问 [https://heying.honlnk.com](https://heying.honlnk.com) 或 [GitHub Releases](https://github.com/honlnk/HeYing/releases/latest) 直接下载最新 `.dmg` 安装包，或使用下方终端一键安装命令（推荐 · 免 Gatekeeper 弹窗）：

```bash
curl -fsSL https://raw.githubusercontent.com/honlnk/HeYing/main/macos/scripts/install.sh | sh
```

> 若通过浏览器直接下载 DMG 并在首次打开时遇到「无法验证开发者」提示，可在 **系统设置 → 隐私与安全性** 点击「仍要打开」，或执行 `xattr -cr /Applications/HeYing.app`。

- **Android（7.0+，目前仅针对 vivo 体验优化）**：访问 [https://heying.honlnk.com](https://heying.honlnk.com) 或 [GitHub Releases](https://github.com/honlnk/HeYing/releases/latest) 直接下载最新 `HeYing_*_android.apk` 安装（详见下方「[Android 轻量版](#android-轻量版悬浮键位面板)」）。

### 从源码构建并安装

```bash
# 克隆仓库
git clone git@github.com:honlnk/HeYing.git
cd HeYing/macos

# 编译检查与自动化测试
swift build
swift test

# 打包发布版应用（产物位于 dist/HeYing.app）
./scripts/build_app.sh

# 安装到应用程序目录并启动
ditto dist/HeYing.app /Applications/HeYing.app
open /Applications/HeYing.app
```

> 打包脚本会默认查找本机自签名证书 `HeYing Local Code Signing` 进行签名，重打包后可继续复用系统的「输入监控」授权；若本机未配置该证书，会自动退回临时签名（重新打包后需在系统设置里重新勾选权限）。如需自定义签名参数，可通过环境变量指定证书名与钥匙串路径。CI 发布时通过仓库 Secrets（`HEYING_CODESIGN_P12_BASE64` 与 `HEYING_CODESIGN_P12_PASSWORD`）导入同一张自签名证书完成签名，因此从官方 Release 升级同样不需要重新授权。

### 首次使用

1. **完成四步引导**：首次启动后会依次介绍隐私边界、系统权限、鼠须管接入方式及两级面板快捷键，引导结束后自动展示一次键位面板。
2. **授予「输入监控」权限**：前往 **系统设置 → 隐私与安全性 → 输入监控**，勾选「鹤影」。授权后无需重启，唤起面板即可开始实时观察按键。
3. **随用随唤**：鹤影仅在顶部菜单栏显示图标，不占用 Dock 栏，也不出现在应用切换器中。按快捷键或点击菜单栏图标即可唤起面板。

---

## 快捷键与交互速查

三项全局快捷键均可在 **设置 → 控制** 中重新录制、清空或恢复默认。

| 操作方式 | 默认快捷键 / 手势 | 行为说明 |
| --- | --- | --- |
| 唤起 / 关闭键位面板 | `Control + Option + K` | 关闭状态下在鼠标所在屏幕右上角唤起；已在完整面板时无损切换；已在键位面板时关闭并清理 |
| 唤起 / 关闭完整面板 | `Control + Option + L` | 关闭状态下在鼠标所在屏幕右上角唤起；已在键位面板时无损切换；已在完整面板时关闭并清理 |
| 暂停 / 恢复监听 | `Control + Option + H` | 保持面板显示但立即停止采集并清空输入历史，再按恢复 |
| 拖拽晃动关闭 | 按住面板快速左右晃动 | 立即关闭面板、停止采集并清空内存历史 |
| 快速打开设置 | 在面板空白处右击 | 直接打开设置窗口（不弹出多余右键菜单） |
| 局部 `Esc` 关闭 | 面板聚焦时按 `Esc` | 仅在面板自身获得焦点时关闭，不占用全局 `Esc`，不影响其他软件 |
| 屏幕定位策略 | 每次冷唤起 | 读取一次鼠标所在屏幕并将面板停靠在右上角；连续显示及切换期间记住拖动后的位置，关闭后再唤起重新对齐右上角 |

> **关于点击穿透**：点击穿透仅作用于完整面板，键位面板始终保持可交互。完整面板开启点击穿透后不再响应拖拽、右击与晃动，请通过全局快捷键或菜单栏下拉菜单关闭面板或取消「完整面板点击穿透」。

---

## 鼠须管（Rime）联动

鹤影不依赖「辅助功能」去窥探其他应用的输入框，而是通过一个轻量 Lua 插件和隐藏的 2 MB 纯内存盘与鼠须管单向同步输入状态：

```mermaid
flowchart LR
    Keyboard["物理键盘按键"] -->|"仅观察不拦截"| HeYing["鹤影主程序"]
    Rime["鼠须管输入法"] -->|"可选 Lua 插件"| RamDisk["2 MB 隐藏纯内存盘"]
    RamDisk -->|"单向读取事件"| HeYing
    HeYing --> Panel["键位面板 / 完整面板"]
```

### 接入步骤

1. 安装鼠须管（如尚未安装：`brew install --cask squirrel`），并在鼠须管中启用小鹤双拼方案（推荐搭配雾凇拼音）。
2. 打开 **鹤影设置 → Rime**，点击 **「安装插件」**。
3. 在顶部输入法菜单点击 **鼠须管 → 重新部署**。
4. 切回鼠须管输入任意汉字，面板状态变为 **「已连接」** 后即同步显示真实上屏文字。

### 安全保障

- **自动备份与事务回滚**：安装插件前自动备份原有配置到应用支持目录并记录校验清单；插件复制、配置注入、清单写入任一步骤异常都会自动回滚，绝不破坏原有词库、外观或其他自定义设置。
- **幂等注入与干净卸载**：仅在当前启用的双拼自定义配置中追加带成对标记的插件条目；更换双拼方案重装时会自动撤销旧方案注入，卸载时只移除鹤影自身标记块，完整保留用户后续新增的配置。
- **零阻塞熔断**：每次上报前都会校验鹤影心跳；鹤影关闭或暂停后插件立即静默跳过，不创建临时文件，绝不拖慢或卡顿输入法。

### 连接状态说明

| 状态 | 含义 | 处理方式 |
| --- | --- | --- |
| 未安装鼠须管 | 本机未检测到鼠须管应用 | 先安装鼠须管，或直接以无 Rime 模式使用按键与拼音提示 |
| 插件未安装 | 尚未安装鹤影的 Rime 插件 | 在「设置 → Rime」点击「安装插件」，随后重新部署鼠须管 |
| 已安装，待连接 | 插件已就位，暂未收到鼠须管事件（使用系统拼音或英文输入源时亦为正常状态） | 若刚安装请先重新部署；切回鼠须管输入任意字词即自动连接 |
| 安装已失效，需重新安装 | 当前启用的双拼方案已更换，或原配置中的注入条目已被移除 | 点击「重新安装」，随后重新部署鼠须管 |
| 已连接 | 正在实时接收鼠须管的上屏与组合事件 | 正常使用 |

---

## 隐私与安全边界

| 维度 | 鹤影的承诺 |
| --- | --- |
| **数据读取** | 仅在面板可见且允许采集时，读取按键事件、前台应用标识、当前输入源及可选的 Rime 内存盘事件 |
| **鼠标位置** | 仅在唤起面板瞬间读取一次用于确定所在屏幕，不持续追踪鼠标轨迹；晃动关闭仅采样面板拖拽过程 |
| **本地保存** | 仅保存偏好设置与 Rime 配置备份，不记录窗口坐标与任何打字记录 |
| **绝不保存** | 按键记录、拼音、候选词、上屏文字全部只驻留内存，关闭面板、暂停或退出立即清空 |
| **绝不读取** | 不读取目标应用输入框内容、不截屏、不访问剪贴板 |
| **绝不联网** | 无任何网络请求代码、无网络权限声明、无遥测或后台更新检查 |
| **系统权限** | 仅需「输入监控」一项权限，不申请「辅助功能」；支持配置应用黑名单（进入密码管理器等应用自动停采） |

---

## 项目结构与开发

项目采用 Swift Package Manager 组织，核心逻辑与 macOS 界面解耦，包含近 400 项自动化单元测试与真实内存盘 Lua 跨进程联调测试。

| 目录 / 文件 | 说明 |
| --- | --- |
| `macos/` | macOS 版完整工程（SwiftPM） |
| `macos/Sources/HeYingCore` | 核心引擎：小鹤双拼解码、输入融合状态机、内存盘通信、Rime 配置事务管理、面板几何与晃动识别 |
| `macos/Sources/HeYingApp` | macOS 应用层：按键监听、全局快捷键、键位面板与完整面板界面、菜单栏、设置中心与首次引导 |
| `macos/Tests/HeYingCoreTests` | 核心算法测试、411 合法音节覆盖、故障回滚测试、共享键位数据一致性及真实内存盘 Lua 跨进程联调 |
| `macos/Tests/HeYingAppTests` | 面板生命周期、快捷键管理、窗口布局、交互测试及离屏界面快照测试 |
| `macos/Resources` | 应用图标、信息配置表及鼠须管 Lua 通知插件本体 |
| `macos/scripts/` | 构建应用包（`build_app.sh`）、封装 DMG（`build_dmg.sh`）、双端版本同步（`bump-version.sh`）、一键安装脚本（`install.sh`）与共享键位数据生成（`generate-shared-keymap.sh`） |
| `android/` | Android 轻量版：透明入口 Activity + 主页面 + 悬浮键位面板（Kotlin，原生 View 自绘，零第三方运行时依赖） |
| `shared/flypy-keymap.json` | macOS 与 Android 共用的 26 键小鹤双拼键位与 411 合法音节数据，macOS 单测校验两端一致 |
| `website/` | 静态项目官网（部署至 [heying.honlnk.com](https://heying.honlnk.com)） |
| `docs` | 需求文档、阶段开发计划及本说明引用的演示素材 |

### 常用开发命令

```bash
# macOS（在 macos/ 目录下执行）
cd macos
swift build
swift test

# 生成全状态离屏界面快照（用于视觉回归检查）
HEYING_SNAPSHOT_DIR=/tmp/heying-snapshots swift test --filter PanelSnapshotTests

# 打包发布版应用
./scripts/build_app.sh

# Android（在 android/ 目录下执行）
cd ../android
./gradlew :app:testDebugUnitTest
./gradlew :app:assembleDebug   # 产物：app/build/outputs/apk/debug/app-debug.apk

# 重新生成共享键位数据（修改 Flypy.swift 后执行）
../macos/scripts/generate-shared-keymap.sh
```

---

## Android 轻量版（悬浮键位面板）

> **机型适配说明**：Android 版目前**仅针对 vivo（OriginOS）的使用体验进行了实机验证与优化**（包括智慧侧边栏一键直开悬浮面板等快捷交互）；其他 Android 7.0+ 机型可正常安装并通过主页面开关使用，但暂未逐一做系统级适配。

Android 版只做一件事：在需要查键时快速在任意应用之上显示小鹤双拼 26 键键位面板，帮助练习盲打。它**不联网、不写磁盘**，只要求「显示在其他应用上层」权限，不读取任何输入内容。

- **直接安装**：在 [项目官网](https://heying.honlnk.com) 或 [GitHub Releases](https://github.com/honlnk/HeYing/releases/latest) 下载 `HeYing_*_android.apk` 安装即可（CI 使用固定 PKCS12 keystore 签名，后续版本可直接覆盖升级）。
- **主页面**：从桌面图标进入，显示版本号（当前 `v0.2.0` / versionCode `2`）、悬浮面板授权状态与「显示 / 关闭面板」按钮、使用提示与隐私说明。
- **入口分流（vivo 智慧侧边栏优化）**：vivo 智慧侧边栏点击鹤影且已授权 → 直接弹出悬浮面板并立刻返回原应用；桌面图标或其他入口 → 进入主页面；从侧边栏点击但尚未授权 → 先进入主页面提示「去授权」，授权返回后自动弹出面板并回到原应用。
- **首次使用**：安装 APK 后先通过桌面图标或侧边栏点一次「鹤影」，按主页面卡片点「去授权」，在系统「悬浮窗」列表里打开鹤影的开关；返回后会自动弹出面板。之后在 vivo 机型上从侧边栏点击即可直接显示，不再出现引导页。
- **交互**：面板默认居中、宽度约 92% 屏宽；按住任意位置即可拖动，本次显示期间会记住拖动位置；**双击面板任意位置关闭**（也可用通知里的「关闭」）。重新唤起会回到默认居中位置。
- **主题**：自动跟随系统深浅色，面板配色与 macOS 版「常驻提示」键位面板一致。
- **添加到 vivo 智慧侧边栏**：打开系统「设置 → 快捷与辅助 → 智慧侧边栏 → 编辑」，在应用列表里勾选「鹤影」并保存，即可在侧边栏点击图标一键直开。
- **本地构建与安装**：

```bash
cd android
./gradlew :app:assembleDebug
adb install -r app/build/outputs/apk/debug/app-debug.apk
```

- **发布签名**：与 macOS 版一致，仓库不保存密钥；CI 通过仓库 Secrets（`ANDROID_KEYSTORE_BASE64` / `ANDROID_KEYSTORE_PASSWORD` / `ANDROID_KEY_ALIAS`）或本地通过环境变量 `KEYSTORE_FILE` / `KEYSTORE_PASSWORD` / `KEY_ALIAS` 注入 PKCS12 发布密钥时，release 包使用固定签名，否则回退 debug 签名。

---

## 使用说明与已知边界

- **本地签名分发**：本项目面向开源自构建与本地使用，默认使用本机自签名或临时签名，不包含 Apple 公证流程。
- **开机自启**：依赖 macOS 系统登录项能力，建议将应用放入 `/Applications` 目录后再开启开机自启。
- **输入源自适应**：切换至系统全拼或英文输入法时，面板自动隐藏双拼声韵母标注并仅保留按键反馈；切回鼠须管中文模式后立即恢复双拼提示。
- **未绑定鼠须管**：不接入鼠须管时，出于隐私边界鹤影不会读取目标应用的输入框内容，因此只显示按键与小鹤双拼还原的拼音，不显示实际选词上屏结果。

---

## 开源协议

本项目基于 [MIT License](LICENSE) 开源。
