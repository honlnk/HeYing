# 鹤影开发计划：Android 版（悬浮键位面板）与仓库多平台迁移

> 文档状态：**已完成（v1.0）**
> 定稿日期：2026-12-15
> 适用范围：仓库 `honlnk/HeYing`，当前分支 `dev`
> 前置调研：同级项目 `hontrans` 的《vivo 平台调研》（`~/project/hontrans/docs/vivo平台调研.md`）

---

## 一、计划目标

1. **新增 Android 版（轻量）**：利用 vivo 智慧侧边栏的「普通应用入口」点击鹤影图标，立即在任意界面之上显示一个只读的小鹤双拼 26 键键位面板（macOS「常驻提示」键位面板的精简版）。只保留「看键位 + 拖动 + 关闭」，不监听输入、不解析按键、不接 Rime、无设置页、无历史。
2. **macOS 工程迁入 `macos/` 子目录**：为多平台仓库让出根目录，同步修正 CI、脚本、README、官网与 Release Notes 中的路径。
3. **抽离双端共享的键位数据**：把 26 键展示元数据、411 合法音节表与键盘行布局抽成 `shared/flypy-keymap.json`，macOS 侧通过与 Swift 源码的奇偶校验测试防止漂移，Android 打包时直接引用同一文件。
4. **本机真机验证**：在已连接的 vivo 手机（V2361A、Android 16、序列号 `10CF5P19PE00405`）上安装并验证权限引导、悬浮面板显示、拖动、关闭、深浅色跟随与标准启动入口链路。

---

## 二、已确定的产品与技术决策

| 决策项 | 结论 | 来源 |
|---|---|---|
| 仓库布局 | macOS 工程整体迁入 `macos/`；Android 工程位于 `android/`；共享数据位于 `shared/`；`docs/`、`website/`、`.github/`、`LICENSE`、根 `README.md` 留在根目录 | 用户已确认迁移到 `macos/` |
| Android 包名 / 应用名 | `com.honlnk.heying`；启动器与侧边栏显示名「鹤影」 | 沿用 `com.honlnk.*` 命名约定 |
| Android 入口形态 | 透明无界面的 `MainActivity`（导出 `MAIN`/`LAUNCHER`），作为侧边栏普通应用入口与桌面图标入口；启动后立即尝试显示悬浮面板并 `finish()` | 依赖 hontrans vivo 调研：侧边栏普通入口只能启动默认主入口 |
| 悬浮面板实现 | 前台服务（`foregroundServiceType="specialUse"`）通过公开 `TYPE_APPLICATION_OVERLAY` 窗口承载自定义绘制面板；通知提供「关闭面板」动作 | 公开 API，不依赖 vivo 特权能力 |
| 关闭交互 | **双击面板任意位置关闭**（系统双击超时与双击位移容差内）；通知「关闭」动作同样可关闭。关闭后移除悬浮窗并停止服务 | 用户反馈 ✕ 按钮太大影响观感，改为双击关闭（2026-12-15 变更） |
| 拖动与位置 | 面板任意区域按住拖动；本次服务存活期间记住拖动位置；在可用屏幕区域内夹取，不越界；关闭后再次打开回到默认位置 | 用户已确认「大面板可拖动」+ 会话内记忆 |
| 尺寸与默认位置 | 默认宽度为屏幕宽度的 92%（按基准宽 598dp 等比缩放，缩放上限 1.3）；水平、垂直居中；26 键 3 行，行缩进与 macOS 一致 | 用户已确认（92% 宽、三行 26 键） |
| 主题 | 跟随系统深浅色，不提供应用内设置页；系统主题切换（含屏幕旋转等配置变更）时实时重绘 | 用户已确认 |
| 面板内容 | 不显示 macOS 的顶部摘要行、状态条、历史卡片或任何额外按钮，仅「26 键键位键盘」（无顶部栏、无关闭按钮）；键面为「角标字母 + 声母行（蓝）+ 韵母标注（橙）」常驻显示，不区分击键相位 | 用户要求「macOS 常驻提示简单版键盘布局，不需要更多操作」；无输入监听故无相位，声韵母都用主色保证查阅清晰；2026-12-15 按反馈移除 ✕ 与顶部栏，改为双击关闭 |
| 权限缺失时 | 透明 `MainActivity` 内展示极简授权引导卡片（说明用途 +「去授权」按钮 +「关闭」），跳转系统「显示在其他应用上层」页面；授权返回后自动启动面板并 `finish()` | 系统要求，避免点了图标毫无反应 |
| 无权限不弹权限页的其他场景 | 用户拒绝后再次点击图标仍进入引导页，不静默失败 | 可恢复性 |
| Android UI 技术 | 原生 Android View + 自定义 `View` 绘制键面（Canvas），不引入 Compose/AndroidX 依赖（仅 Kotlin 标准库）；菜单/图标用矢量 drawable | 面板是固定尺寸自绘棋盘格，View 直接绘制最可控且 APK 小、构建稳；避免在不熟悉的小窗/悬浮场景引入 Compose 生命周期复杂度 |
| Android 最低/目标版本 | `minSdk 24`，`compileSdk 36`（minorApiLevel 1），`targetSdk 36`，`buildToolsVersion "36.1.0"` | 与参考工程一致，覆盖当前测试机 |
| Android 版本号 | 独立版本线：`versionName "0.1.0"`，`versionCode 1` | 尚未发版，Android 独立演进 |
| Android 权限 | 仅声明 `SYSTEM_ALERT_WINDOW`、`FOREGROUND_SERVICE`、`FOREGROUND_SERVICE_SPECIAL_USE`；**不声明** `INTERNET`、不申请通知运行时权限 | 保持不联网；Android 13+ 未授予通知权限时前台服务仍可运行（通知只在任务管理器提示，不打扰抽屉） |
| Android 签名 | 沿用仓库约定：`KEYSTORE_FILE` / `KEYSTORE_PASSWORD` / `KEY_ALIAS` 注入时 release 用发布密钥，否则回退 debug 签名；仓库内不存密钥 | 与 ZCode / MDOpener 一致 |
| 共享键位数据 | `shared/flypy-keymap.json` 作为双端唯一数据源；macOS 保留 Swift 常量并由单测比对 JSON 一致性；Android 通过 Gradle `assets.srcDirs` 直接打包该文件 | 避免两份手工维护的映射 |
| 数据迁移条款 | macOS 已有安装、偏好设置、Rime 插件备份均不受影响；仓库目录变化不影响已安装应用。旧安装命令 URL（`main/scripts/install.sh`）在合并后失效，所有可更新入口改为 `main/macos/scripts/install.sh` | 兼容性说明 |
| 提交与发布 | 本阶段不新增 Android 发版工作流、不在官网发布 Android 下载；仅修正现有 macOS 工作流与官网路径。改动提交到 `dev`，不 push | 控制范围；待 Android 稳定后再定发布流程 |

---

## 三、仓库目录调整

### 3.1 目标结构

```text
HeYing/
├── android/                     # Android 轻量版（新增）
│   ├── app/
│   ├── gradle/
│   ├── gradlew / gradlew.bat
│   ├── settings.gradle.kts / build.gradle.kts / gradle.properties
│   └── ...
├── macos/                       # 原 macOS 工程整体迁入
│   ├── Package.swift
│   ├── Sources/HeYingCore
│   ├── Sources/HeYingApp
│   ├── Tests/HeYingCoreTests
│   ├── Tests/HeYingAppTests
│   ├── Resources/               # Info.plist、图标、rime 插件、lproj
│   └── scripts/                 # build_app.sh / build_dmg.sh / bump-version.sh / install.sh
├── shared/
│   └── flypy-keymap.json        # 双端共享键位数据
├── docs/                        # 需求、计划与演示素材（保持根目录）
├── website/                     # 官网（保持根目录）
├── .github/                     # 工作流与 Release Notes（保持根目录）
├── LICENSE
└── README.md
```

### 3.2 迁移影响与处理

| 文件 / 位置 | 调整 |
|---|---|
| `Package.swift`、`Sources/`、`Tests/`、`Resources/`、`scripts/` | 用 `git mv` 整体移入 `macos/`；`Package.swift` 内相对路径、测试中 `#filePath` 三级向上求 `packageRoot`、脚本中 `dirname/..` 均自动指向 `macos/`，移动后全量跑测验证 |
| `.github/workflows/release.yml` | 版本读取改 `macos/Resources/Info.plist`；测试与打包步骤在 `macos/` 下执行；资产收集改 `macos/dist/...`；错误提示与命令文案更新为 `macos/scripts/...` |
| `.github/workflows/deploy-website.yml` | 触发路径与拷贝源改为 `macos/Resources/Assets/AppIcon-1024.png` |
| `.github/release-notes.md`、`macos/scripts/install.sh` 注释 | 安装命令 URL 改为 `.../main/macos/scripts/install.sh` |
| `website/index.html` 中的安装命令 | 同上改为 `.../main/macos/scripts/install.sh` |
| 根 `README.md` | 图片路径改 `macos/Resources/...`；安装与源码构建命令补 `macos/`；项目结构表更新为多平台结构，并补充 Android 构建、安装、侧边栏添加说明 |
| `macos/scripts/install.sh` 实际运行逻辑 | 只改注释，不改功能逻辑 |
| 历史文档（`docs/开发计划*.md`、`docs/需求文档.md` 等） | 作为历史记录保留原文，不回改旧路径；本计划新文档记录新结构 |
| 根目录遗留忽略目录（`.build/`、`dist/`、`build/`） | 不纳入版本管理；不主动删除用户本地旧产物（可选清理），迁移后在 `macos/` 下重新构建 |

### 3.3 共享键位数据 `shared/flypy-keymap.json`

JSON 结构（键名固定，写入时 `prettyPrinted + sortedKeys`，末尾换行，保证可复现）：

```json
{
  "version": 1,
  "syllables": ["a", "ai", "..."],
  "rows": ["qwertyuiop", "asdfghjkl", "zxcvbnm"],
  "rowInsets": [0, 0.25, 0.75],
  "keys": [
    {
      "letter": "a",
      "initialLabel": null,
      "initialLine": "a",
      "finalLabels": ["a"],
      "isZeroInitialStarter": true
    }
  ]
}
```

- `keys` 按字母 a–z 排序共 26 项；`initialLine` 与 macOS `KeyFaceContent` 规则一致：
  - `initialLabel` 非空（`v→zh`、`i→ch`、`u→sh`）时取它；
  - 零声母起始键 `a/e/o` 取自身字母；
  - 其余为 `null`。
- `finalLabels` 使用 macOS 键面展示顺序（含 `finalLabelOverrides`，如 `r=["uan"]`、`t=["ue","üe"]`、`y=["un"]`、`o=["o","uo"]`、`s=["ong","iong"]`、`k=["ing","uai"]`、`l=["iang","uang"]`、`x=["ia","ua"]`、`v=["ui","ü"]`）。
- 生成方式：`macos/scripts/generate-shared-keymap.sh` 用 `swiftc` 编译 `Flypy.swift` + 临时 `main.swift` 生成器，输出到 `shared/flypy-keymap.json`。
- 一致性保障：
  - macOS 新增 `HeYingCoreTests/SharedKeymapParityTests.swift`，读取 `../shared/flypy-keymap.json`，逐项断言与 `Flypy.keyMetadata`、`Flypy.syllableList`、`LettersKeyboardLayout` 完全一致（缺文件或漂移即失败）。
  - Android 单测直接加载同一 JSON，断言 26 键、411 音节、关键键位展示规则与行缩进。

---

## 四、Android 版设计

### 4.1 启动链路

```mermaid
flowchart TD
    Sidebar["vivo 智慧侧边栏 / 桌面图标"] --> Activity["MainActivity（透明、无动画）"]
    Activity --> Check{"已授权「显示在其他应用上层」?"}
    Check -- "是" --> Start["启动 KeymapOverlayService（前台服务）"]
    Start --> Overlay["添加 TYPE_APPLICATION_OVERLAY 悬浮面板"]
    Activity --> Finish["立即 finish()"]
    Check -- "否" --> Guide["展示极简权限引导卡片"]
    Guide --> Settings["跳转 ACTION_MANAGE_OVERLAY_PERMISSION"]
    Settings --> Resume["返回 onResume 复查权限"]
    Resume -- "已授权" --> Start
    Resume -- "未授权" --> Guide
    Overlay --> Close["双击面板 / 通知「关闭」"]
    Close --> Stop["移除悬浮窗，停止服务（位置记忆随之清空）"]
```

- `MainActivity`：`exported=true`，`MAIN` + `LAUNCHER`，`theme=@style/Theme.HeYing.Transparent`（透明、无标题、无切换动画），`excludeFromRecents=true`；`onCreate` 先检查权限，已授权则 `ContextCompat` 不可用 → 用 `startForegroundService`（API 26+，minSdk 24 用版本判断 `startService`）+ `finish()`，不渲染内容；服务已在运行时重复点击图标不重复添加面板（幂等，直接 `finish()`）。
- 悬浮窗已显示时再次点击图标：保持现有面板与拖动位置不变。

### 4.2 权限引导页（仅无权限时出现）

- 与应用同主题（跟随系统深浅色），居中内容：应用图标、标题「鹤影键位」、说明文字「需要在系统设置中开启「显示在其他应用上层」权限，才能在侧边栏点击后直接显示键位面板。」、主按钮「去授权」、次按钮「关闭」。
- 「去授权」打开 `Settings.ACTION_MANAGE_OVERLAY_PERMISSION` 并携带 `package:com.honlnk.heying`；捕获 ActivityNotFound 时退回应用详情设置页。
- `onResume` 检查权限：已授予则立即启动悬浮服务并 `finish()`；未授予则保留引导页（按钮文案保持）。

### 4.3 悬浮面板 UI 规格

- **窗口**：`WindowManager.LayoutParams`：`TYPE_APPLICATION_OVERLAY`，`panelWidthPx × panelHeightPx`，`FLAG_NOT_FOCUSABLE | FLAG_LAYOUT_IN_SCREEN | FLAG_LAYOUT_NO_LIMITS`，`PixelFormat.TRANSLUCENT`，`Gravity.TOP | Gravity.START`，`layoutInDisplayCutoutMode = LAYOUT_IN_DISPLAY_CUTOUT_MODE_SHORT_EDGES`；不抢占输入焦点，不阻挡面板外触摸。
- **尺寸**：
  - 基准（scale=1）：键宽 50dp、键高 64dp、键距 6dp、行间中心距 56dp、键盘内边距 10dp、面板内边距 12dp、面板圆角 18dp；无顶部栏、无关闭按钮。
  - 面板基准宽 = `(10 × 56 − 6 + 2×10 + 2×12) = 598dp`（首行 10 键为最宽行，与 macOS `KeymapPanelLayout` 一致）；`scale = min(1.3, screenWidth × 0.92 / 598)`；面板按 scale 等比缩放，宽度取整到像素并夹取不超过屏幕可用宽。
  - 高度 = 3 行键 + 键盘上下内边距 + 面板上下内边距（按 scale，无顶部栏）。
- **配色**：完全沿用 macOS `PanelTheme` / `KeyFacePalette` 的浅色与深色色值：
  - 面板背景：深 `(0.055,0.078,0.106)` / 浅 `(0.949,0.965,0.980)`，可用同色系斜向渐变逼近 macOS；描边深色白 9% / 浅色黑 9%。
  - 键盘底板：深 `(0.082,0.114,0.149)×0.52` / 浅白 `0.82×0.52`，描边同面板规则（0.7dp 视觉线宽）。
  - 键面：深 `(0.118,0.165,0.212)` / 浅白；键描边深白 10% / 浅黑 12%；键圆角 `7.2dp × scale`。
  - 键面文字：角标字母 `cornerLetter`；声母行 `initialPrimary`（深色 `(0.431,0.722,1.0)` / 浅色 `(0.02,0.36,0.72)`）；韵母标注 `finalPrimary`（深色 `(1.0,0.722,0.42)` / 浅色 `(0.60,0.32,0.0)`）。
  - 不绘制关闭按钮；双击面板任意位置关闭（见「拖动」「关闭」）。
- **键面内容**：与 macOS `KeyFaceContent` 一致：
  - 左上角标小字母（大写，圆体风格可用 `sans-serif-medium`，字号 `11dp × scale`，最小 8dp）；
  - 右上声母行（有 `initialLine` 才显示，`initialLineSize = max(9, 14×scale)`，等宽字体）；
  - 居中韵母标注（单韵母 `max(10.5, 20×scale)`，双韵母两行 `max(8.5, 14.5×scale)`，等宽字体，多行逐行居中）。
  - 字号以 dp 换算 px，不随系统字体缩放变化，防止固定键面被撑破（与 macOS 固定字号缩放一致）。
- **拖动**：
  - 触摸面板任意位置按下并移动超过 touch slop 后进入拖动，窗口位置随手指屏幕坐标绝对位移 `WindowManager.updateViewLayout` 更新（按显示帧节流）；
  - 位置夹取在可用显示区域（扣除系统栏 / 刘海安全区，容错旧 API 用 decor 尺寸与状态栏资源高度）内；
  - 服务存活期间保存当前 `x/y`，配置变更（旋转、深浅色切换）重建面板时保留并按新边界夹取；关闭服务后不持久化。
  - 单击面板（未移动、非双击）无任何动作，不消费点击外部；双击面板任意位置关闭（两次点击在系统双击超时 `getDoubleTapTimeout` 与双击位移容差 `scaledDoubleTapSlop` 内）。
- **关闭**：双击面板或通知动作 → `stopSelf()` → `onDestroy` 移除视图；不保留任何服务或窗口。
- **系统主题**：`resources.configuration.uiMode & UI_MODE_NIGHT_MASK` 决定调色板；`Service.onConfigurationChanged` 中重读配置：若宽度/主题变化则重建面板并保持位置（夹取后）。
- **通知**：低重要性关闭声音/震动的通知渠道「键位面板状态」，常驻通知标题「鹤影键位面板正在显示」，文本「点按通知中的「关闭」可收起面板」，带「关闭」ActionIntent；不设置点击通知主体跳转（避免 vivo 小窗干扰），只保留关闭动作。Android 13+ 未授予通知权限时前台服务仍合法运行。

### 4.4 工程结构与代码模块

```text
android/
├── settings.gradle.kts          # pluginManagement + dependencyResolutionManagement，rootProject.name = "HeYing"
├── build.gradle.kts             # alias(libs.plugins.android.application) apply false
├── gradle.properties
├── gradle/libs.versions.toml    # agp 9.2.1 / kotlin 2.2.10 / junit 4.13.2 / org.json 20240303（test）
├── gradle/wrapper/...           # 复用本机已缓存的 Gradle 9.4.1 wrapper
├── gradlew / gradlew.bat
├── local.properties             # 不入库（sdk.dir=/opt/homebrew/share/android-commandlinetools）
└── app/
    ├── build.gradle.kts
    ├── proguard-rules.pro
    └── src/
        ├── main/
        │   ├── AndroidManifest.xml
        │   ├── java/com/honlnk/heying/
        │   │   ├── MainActivity.kt            # 透明入口 + 无权限时的极简授权引导卡片
        │   │   ├── KeymapOverlayService.kt
        │   │   ├── KeymapData.kt          # 加载 shared/flypy-keymap.json（org.json）
        │   │   ├── KeymapLayout.kt        # 纯 Kotlin 尺寸/键位矩形/缩放计算
        │   │   ├── KeymapPalette.kt       # 深浅色色值与主题映射
        │   │   ├── KeymapPanelView.kt     # 自定义 View：绘制面板 + 键面 + 拖动/关闭触点
        │   │   ├── OverlayBounds.kt       # 可用区域计算与位置夹取（纯 Kotlin）
        │   │   ├── Theme.kt               # 读取系统深浅色
        │   └── res/
        │       ├── drawable/              # 应用图标前景、通知小图标（白鹤矢量）
        │       ├── mipmap-*/              # 由 AppIcon-1024.png 生成启动器图标（含 adaptive icon）
        │       ├── values/                # strings、themes、colors
        │       └── mipmap-anydpi-v26/
        └── test/java/com/honlnk/heying/
            ├── KeymapDataTest.kt
            ├── KeymapLayoutTest.kt
            └── OverlayBoundsTest.kt
```

- `app/build.gradle.kts` 要点：
  - `namespace = "com.honlnk.heying"`，`applicationId = "com.honlnk.heying"`，`minSdk = 24`，`targetSdk = 36`，`compileSdk { version = release(36) { minorApiLevel = 1 } }`，`buildToolsVersion = "36.1.0"`；
  - `buildFeatures { buildConfig = false }`，无 Compose；
  - `sourceSets.getByName("main").assets.srcDirs("../../shared")`、`sourceSets.getByName("test").resources.srcDirs("../../shared")`，使 APK 内 `assets/flypy-keymap.json` 与单测 classpath 同源；
  - 签名与构建类型遵循仓库约定（见 §2 决策）；`release` 不开启混淆（体量极小，避免不必要风险）；
  - 依赖：`testImplementation(junit)`、`testImplementation(org.json)`；运行期零第三方依赖。
- `AndroidManifest.xml` 要点：
  - 权限：`SYSTEM_ALERT_WINDOW`、`FOREGROUND_SERVICE`、`FOREGROUND_SERVICE_SPECIAL_USE`；
  - `MainActivity`：`exported=true`、`launchMode="singleTask"`、`excludeFromRecents="true"`、`theme=@style/Theme.HeYing.Transparent`，intent-filter `MAIN`+`LAUNCHER`；
  - `KeymapOverlayService`：`exported=false`、`android:foregroundServiceType="specialUse"`，并声明 `<property android:name="android.app.PROPERTY_SPECIAL_USE_FGS_SUBTYPE" android:value="Floating Flypy keymap reference panel" />`；
  - 不声明 `INTERNET`、不声明 `POST_NOTIFICATIONS`。
- 应用图标：由 `macos/Resources/Assets/AppIcon-1024.png` 生成各密度 `ic_launcher.png`（mdpi 48、hdpi 72、xhdpi 96、xxhdpi 144、xxxhdpi 192）与 adaptive icon（背景色取图标深色底 `#1c2026` 附近、前景缩放居中留安全边距）；通知小图标使用从 `macos/Resources/Assets/MenuBarIcon-Filled.svg` 路径改写的白色矢量。

### 4.5 行为边界（明确的静态提示语义）

- 面板只展示小鹤双拼键位，不接收、不记录、不显示任何输入内容；
- 不申请输入法、无障碍、截屏、网络权限；
- 不写磁盘（无 SharedPreferences / 数据库 / 日志落盘）；拖动位置仅服务内存态；
- 面板不抢焦点（`FLAG_NOT_FOCUSABLE`），面板外应用照常接收触摸与键盘。

---

## 五、实施阶段与门禁

### 阶段 0：计划与现状确认（已完成）
- 核对设备状态：vivo V2361A、Android 16（SDK 36）、当前分辨率 1080×2400、density 480、`accelerometer_rotation=0`、`user_rotation=0`；
- 核对构建环境：Swift 6.1.2、Lua 5.5.0、JDK 21、Gradle 9.4.1 缓存、Android SDK `android-36.1` / build-tools 36.1.0。

### 阶段 1：macOS 工程迁移 + 共享数据（门禁：`macos/` 下 `swift build`、`swift test` 全绿）
1. `git mv` 迁移 `Package.swift`、`Sources/`、`Tests/`、`Resources/`、`scripts/` 到 `macos/`；
2. 新增 `shared/flypy-keymap.json` 与 `macos/scripts/generate-shared-keymap.sh`，生成数据；
3. 新增 `Tests/HeYingCoreTests/SharedKeymapParityTests.swift`；
4. 更新 `.github/workflows/release.yml`、`deploy-website.yml`、`.github/release-notes.md`、`website/index.html`、`macos/scripts/install.sh` 注释；
5. 验证脚本语法（`bash -n` / `sh -n`）、`swift test` 全量通过。

### 阶段 2：Android 工程与单测（门禁：`:app:testDebugUnitTest` + `:app:assembleDebug` 成功）
1. 建 Gradle 工程与 wrapper、图标与资源、Manifest；
2. 实现数据解析、布局计算、颜色、面板绘制、权限引导、前台服务与 Activity；
3. 编写并跑通 JVM 单测；
4. 确认 APK 内含 `assets/flypy-keymap.json` 且无 `INTERNET` 权限。

### 阶段 3：真机验证（门禁：以下项目逐项通过并在施工日志记录）
1. `adb install -r` 安装 debug APK；
2. 首次 `adb shell am start -n com.honlnk.heying/.MainActivity`（严禁 monkey）→ 无权限时显示引导卡片（截图确认）；
3. 通过引导跳转系统页面授权（或用户/界面实际授权）→ 返回后自动弹出面板并覆盖在当前界面之上（截图确认）；
4. 验证面板尺寸约 92% 屏宽、三行 26 键、文字完整不截断、无顶部栏；
5. `adb shell input swipe` 拖动面板 → 位置变化并保持；双击面板 → 面板消失、服务停止、无残留窗口；
6. 再次 `am start` 唤起 → 面板重新出现在默认居中位置；
7. 深色模式验证：记录当前 `cmd uimode night` 原值 → 切深色截图 → 立即恢复原值并确认恢复后界面为浅色；
8. 验证前后 `accelerometer_rotation` 保持 0、无系统设置残留改动。

### 阶段 4：文档收尾与提交（门禁：README / 本计划日志更新完成，`git status` 检查）
1. 更新根 `README.md`（多平台说明、macOS 新路径、Android 构建/安装/侧边栏添加步骤）；
2. 更新本计划施工日志（日期、阶段、偏差、验收结论、提交哈希）；
3. `dev` 分支本地提交（不 push）。

---

## 六、验证与降级方案

| 验收点 | 验证方式 | 依赖外部条件时的兜底 |
|---|---|---|
| macOS 迁移未破坏构建/测试 | `cd macos && swift build && swift test` | 无（本地工具链齐全；Lua 联调用例需 `/opt/homebrew/bin/lua` 已确认存在） |
| macOS 打包脚本可用 | `bash -n` 检查 + `bash macos/scripts/build_app.sh`（可选跑 DMG） | 若签名证书不可用，脚本回退 ad-hoc 仍可验证产物结构 |
| 共享 JSON 与 Swift 常量一致 | `swift test --filter SharedKeymapParityTests` | 无 |
| Android 数据解析/布局/边界单测 | `cd android && ./gradlew :app:testDebugUnitTest` | 需要 Maven 拉取 `org.json` 测试包（已确认可达） |
| Android APK 构建 | `./gradlew :app:assembleDebug` | 无 |
| 权限引导与悬浮面板显示 | 真机 `am start` + `screencap` 截图人工检查 | 若系统授权页无法自动点击，用 `adb shell appops set com.honlnk.heying SYSTEM_ALERT_WINDOW allow` 临时授权并记录原值，验证后按用户意愿保留或恢复 |
| 拖动 / 关闭 / 重新唤起 | `adb shell input swipe` / `input tap` 后检查 `dumpsys window` 与截图 | 若坐标换算（截图 900×2000 vs 实际 1080×2400）偏差，按 `wm size` 实际坐标换算 |
| 深色模式跟随 | 记录 `cmd uimode night` 原值 → 临时切换 → 截图 → 恢复原值 | 无法自动切换时不强改系统设置，标注为用户手动复核项 |
| vivo 智慧侧边栏真实点击 | 说明：侧边栏普通入口调用标准 MAIN 入口，本地用 `am start` 覆盖同一链路；实际侧边栏点击需用户手动将「鹤影」加入侧边栏后复核 | 列入「未验证清单」由用户确认；不改 `upslide_quick_launch_apps` 系统设置（若要改须先记录原值并立即恢复） |

---

## 七、明确不做清单

本期显式不做，防止范围蔓延：

1. 不做输入监听、按键高亮、双拼解码、拼音/上屏摘要、Rime 联动、历史记录；
2. 不做设置页面、主题切换开关、透明度/字号/位置持久化（位置仅服务存活期间记忆）；
3. 不做点击穿透、最小化悬浮球、通知常驻图标自定义、快捷方式定制（如 Android 7.1 动态快捷方式）；
4. 不做 vivo 原生便捷工具 / 特权悬浮卡片接入（调研已确认需平台签名权限，不可行）；
5. 不新增 Android 发布工作流、Android 官网下载区、签名密钥与版本标签联动；
6. 不重构 macOS 应用功能，仅做目录迁移与共享数据校验；不改写历史需求/计划文档中的旧路径；
7. 不引入 Jetpack Compose、Hilt、Room、DataStore 等额外依赖；
8. 不修改手机系统设置（除验证深色模式时临时切换并立即恢复、以及为验证授权按需恢复原值）。

---

## 八、新旧机制替代表

| 能力 | 旧机制 | 新机制 | 旧机制去向 |
|---|---|---|---|
| 仓库根目录 macOS 工程 | 根目录 `Package.swift` / `Sources` / `Resources` / `scripts` | `macos/` 下同名结构 | **迁移**（`git mv`），旧路径不再存在 |
| 键位元数据与音节表 | 仅 macOS `Flypy.swift` 硬编码 | `shared/flypy-keymap.json` + Swift 一致性单测 + Android 共用 | **并存校验**：Swift 仍为可读源码，JSON 为跨端契约 |
| 安装脚本 URL | `.../main/scripts/install.sh` | `.../main/macos/scripts/install.sh` | **替换**（README、官网、Release Notes、脚本注释同步更新） |
| Android 端形态 | 无 | 透明 Activity + 前台悬浮服务 + 自绘键位面板 | **新增** |
| 官网 / 发布流水线 | 指向根目录 macOS 路径 | 指向 `macos/` 路径 | **原地更新** |

---

## 九（追加）、Android v0.2：主页面与按键高亮（2026-12-15 追加）

> 本阶段追加需求：桌面图标进入主页面（含版本号与状态信息），vivo 智慧侧边栏继续一键直开键位面板；Android 端新增「按键高亮」——通过无障碍服务监听文本变化，在悬浮面板中高亮刚输入的字母并按 macOS 同样节奏余晖消退，不做顶部摘要/拼音/上屏展示。
>
> **后续变更（2026-12-15）**：真机使用发现按键高亮在软键盘场景下基本无效，用户决定移除该功能，主页面与入口分流保留；移除详情见 9.4。

### 9.1 追加决策

| 决策项 | 结论 | 说明 |
|---|---|---|
| 入口分流 | `MainActivity` 保持透明路由（`MAIN`/`LAUNCHER`，`singleTask`，`excludeFromRecents=true`）：`referrer` 为 `com.vivo.smartmultiwindow` 或 `com.vivo.upslide` 且已授权悬浮窗 → 启动 `KeymapOverlayService` 并立刻 `finish()`；其余入口（桌面 launcher、无 referrer、其他调用方）以及侧边栏未授权时 → 启动 `HomeActivity` 主页面并 `finish()` | 2026-12-15 真机实测：vivo 侧边栏 referrer=`android-app://com.vivo.smartmultiwindow`，桌面=`android-app://com.bbk.launcher2`；反编译普通全屏路径为 `com.vivo.upslide`，一并识别 |
| 主页面承载 | 新增 `HomeActivity`（`exported=false`，`launchMode=singleTask`，`taskAffinity=com.honlnk.heying.home`，普通不透明主题）：独立任务栈，避免主页面留在后台任务栈时被侧边栏点击带到前台遮挡当前应用 | 主页面从 `MainActivity` 以 `FLAG_ACTIVITY_NEW_TASK` 启动 |
| 侧边栏未授权回退 | 从侧边栏点击但未授权：打开 `HomeActivity` 并带 `EXTRA_FROM_SIDEBAR=true`，顶部显示悬浮窗权限提示；授权返回 `onResume` 发现已授权 → 自动启动悬浮服务并 `finish()`，回到之前正在使用的应用 | 保持原引导体验的自动闭环 |
| 主页面内容 | 应用图标 + 标题「鹤影」/副标题「小鹤双拼练习助手」+ 版本行 `Android 版 v{versionName} ({versionCode})`；卡片：①「悬浮键位面板」含权限状态、显示/关闭面板按钮与权限设置入口；②「按键高亮」含无障碍状态、去开启/无障碍设置入口、应用信息入口（受限设置提示）；③「使用提示」含侧边栏添加路径、桌面/侧边栏入口说明、拖动与双击关闭；④「关于」含隐私边界与 MIT License | 用户授权「你看着来就行 可以加入一点版本号什么的 有用的信息」；跟随系统深浅色，复用 KeymapPalette 色值，原生 View 自绘 |
| 版本号 | Android 版本线升级：`versionName 0.2.0`、`versionCode 2`（主页面动态读取 `PackageManager` 展示） | 功能增量自然升级 |
| 按键高亮数据来源 | 新增 `KeyHighlightAccessibilityService`（`BIND_ACCESSIBILITY_SERVICE`，`accessibilityEventTypes=typeViewTextChanged`，`canRetrieveWindowContent=false`，`notificationTimeout=50`）：只解析 `TYPE_VIEW_TEXT_CHANGED` 的 `beforeText` / `text` / `addedCount` 得到新插入字符；不读取窗口内容、不请求 `onKeyEvent`（软键盘不发 KeyEvent）、不做自定义输入法 | 公开 API；软键盘输入在 EditText 上以文本变化事件体现，兼顾拼音组合串逐字母出现与选词上屏（汉字不上高亮） |
| 文本提取规则 | 忽略 `event.isPassword` 与自身包名；按 `beforeText` 与 `afterText` 最长公共前后缀求新增子串；只保留 ASCII `a-z`（转小写）；单次事件最多取末尾 3 个字母（防止粘贴/整词提交造成整盘全亮） | 纯 Kotlin `KeyHighlightExtractor` + JVM 单测 |
| 高亮视觉与消退 | 复刻 macOS `KeySurface`：键面叠加 accent 填充上限 `0.15`（保证文字对比度），accent 描边 `0.45 + 0.55 * intensity`、线宽 `1 + 0.8 * intensity` dp；按键事件后保持 `140ms` 全亮，再线性消退 `500ms`（总 640ms）；多键可同时高亮；`Choreographer` 每帧驱动重绘直至全部消退；不做顶部摘要/拼音/上屏、不显示历史 | 用户明确「只做按键高亮，不做顶部展示」；时序与 macOS 默认余晖 0.5s 一致 |
| 跨服务传递 | 同进程 `KeyHighlightBus`（主线程回调）：`KeymapOverlayService` 创建时注册、销毁时反注册；无障碍事件只在高亮面板正在显示时生效，不因按键自动弹出面板；服务启动/停止时发送包内广播 `ACTION_STATE_CHANGED` 供主页面即时刷新面板状态（`HomeActivity` API 33+ 以 `Context.RECEIVER_NOT_EXPORTED` 动态注册）。主页面打开系统权限页时不加 `FLAG_ACTIVITY_NEW_TASK`，保持主页面所在窗口/任务栈上下文，授权返回后 `onResume` 能直接识别并自动弹面板 | 避免意外打扰用户；API 33+ 注册非系统广播必须指定导出标志，否则 `SecurityException` |
| 无障碍权限体验 | 主页面显示服务状态与「去开启 / 无障碍设置」按钮，链接到系统无障碍设置；未开启时展示「若系统提示『受限制的设置』，请在应用信息右上角选择『允许受限的设置』后再试」并附「应用信息」入口；`onResume` 刷新状态 | 兼容 Android 13+ 侧载 APK 的受限设置限制 |
| 隐私边界更新 | 无障碍服务仅读取文本变化事件中的新旧文本与新增字符，不读窗口树、不读剪贴板、不记录/落盘输入内容、不联网；忽略密码框与自身应用 | 保持项目隐私承诺；主页面与系统无障碍说明中写明 |
| 测试 | 新增 JVM 单测：`KeyHighlightStateTest`（保持/消退/多键/重复按键/清理）、`KeyHighlightExtractorTest`（单字符、组合串、"ni"→"你"、删除、大小写、空 beforeText、上限 3 字母、密码跳过辅助）、`LaunchSourceTest`（侧边栏/桌面/空/前缀伪装） | 门禁：`:app:testDebugUnitTest` 全绿 + `:app:assembleDebug` 成功 |
| 真机验证 | vivo V2361A：安装 debug APK；桌面图标 → 主页面（版本行、状态、浅/深色截图）；主页面/侧边栏授权引导；侧边栏点击 → 直接悬浮面板；开启无障碍（记录并恢复原值）→ 在系统设置搜索框输入字母验证面板高亮与余晖消退截图；确认 `accelerometer_rotation` 等系统设置保持原值 | 无障碍开关如有改动，测试结束立即恢复原值 |

### 9.2 新旧机制替代表（追加）

| 能力 | 旧机制 | 新机制 | 旧机制去向 |
|---|---|---|---|
| 桌面图标点击 | 透明入口直接弹悬浮面板 | 透明 `MainActivity` 路由 → `HomeActivity` 主页面（侧边栏点击仍直弹面板） | **替换**（仅桌面/非侧边栏入口） |
| 未授权引导 | `MainActivity.showGuide()` 极简卡片 | `HomeActivity` 主页面顶部悬浮窗权限状态与去授权按钮（侧边栏进入时授权返回自动弹面板） | **替换**（移除 `showGuide` 与 `guide_*` 文案） |
| 面板键面 | 静态 26 键 | 静态 26 键 + 按键高亮/余晖 | **增强**（无按键时不改变绘制） |
| 权限声明 | 悬浮窗 + 前台服务 | 追加无障碍服务绑定声明（`BIND_ACCESSIBILITY_SERVICE`，由系统绑定，不新增普通权限请求） | **新增**（可选功能，不开启也能用面板） |

### 9.3 本阶段明确不做

1. 不做顶部摘要行、按键拼音解码、上屏/候选词/历史记录展示（用户明确不要求顶部展示）；
2. 不做自定义输入法（IME），不改系统默认输入法，不申请 `FLAG_REQUEST_FILTER_KEY_EVENTS` 过滤硬件按键；
3. 不做输入内容持久化、日志落盘、网络同步；
4. 不做设置页持久化开关、主题切换、透明度/字号调节（沿用系统深浅色）；
5. 不新增 Android 发版工作流、官网下载区与签名发布链路；
6. 不修改 macOS 端功能与共享键位数据格式。

### 9.4 按键高亮移除记录（2026-12-15）

- **反馈与结论**：真机开启无障碍服务后，在搜狗输入法等主流软键盘下打字，面板基本不亮。原因：Android 软键盘不发送 `KeyEvent`，`AccessibilityEvent.TYPE_VIEW_TEXT_CHANGED` 只在部分标准 `EditText`（如系统搜索框）逐字母触发；微信等自绘输入框与搜狗拼音组合串不触发，除非自研输入法或读屏，侵入性大且不值得。用户确认「好 移除这个功能吧」。
- **移除范围**：删除 `KeyHighlightAccessibilityService`、`KeyHighlightBus`、`KeyHighlightExtractor`、`KeyHighlightState` 以及对应 JVM 单测与 `res/xml/accessibility_service_config.xml`；`AndroidManifest.xml` 移除无障碍 service 声明；`strings.xml` 移除无障碍/高亮相关文案并更新隐私说明；`HomeActivity` 移除「按键高亮」卡片与无障碍设置入口；`KeymapPanelView` 移除高亮状态、画笔、Choreographer 逐帧重绘与绘制逻辑，恢复静态 26 键；`KeymapOverlayService` 移除总线注册与 `onHighlightLetters`。
- **保留内容**：主页面（版本号、悬浮面板权限状态、显示/关闭面板按钮、使用提示、关于与隐私）、`MainActivity` 透明路由与 vivo 侧边栏入口分流、`LaunchSource`、`ACTION_STATE_CHANGED` 状态广播与主页面即时刷新、`versionName 0.2.0` / `versionCode 2`。
- **隐私文案**：主页面「不联网、不写磁盘、不截屏、不读取剪贴板，不读取任何输入内容；悬浮面板仅在显示期间绘制。」
- **验证**：`:app:testDebugUnitTest` 21 项全绿（`DoubleTapTrackerTest` 5、`KeymapDataTest` 3、`KeymapLayoutTest` 4、`LaunchSourceTest` 4、`OverlayBoundsTest` 5）+ `:app:assembleDebug` 成功；grep 确认 Android 源码、Manifest、资源中无 `KeyHighlight`/`highlight`/无障碍残留；真机 vivo V2361A 重装后主页面无「按键高亮」卡片、`am start` 正常进入主页面。

## 九、文档同步计划与施工日志

- 施工每完成一个阶段后更新本文件「施工日志」；
- 根 `README.md` 同步目录结构、构建命令、Android 使用说明；
- 结项时把本计划与新代码一并提交到 `dev`（不 push）。

### 施工日志

| 日期 | 阶段 | 状态 | 提交哈希 | 验收结论与偏差记录 |
|---|---|---|---|---|
| 2026-12-15 | 计划编写 | 已完成 | - | 需求与交互取舍已按用户确认项定稿；环境与设备状态已核对 |
| 2026-12-15 | 阶段 1 · macOS 迁移与共享数据 | 已完成 | 9d2c4d3 | `git mv` 迁移后 `cd macos && swift test` 397 项全绿（含新增 `SharedKeymapParityTests` 4 项）、Lua 联调 11 项通过、`./scripts/build_app.sh` 打包签名成功；`shared/flypy-keymap.json` 由生成脚本产出（26 键、411 音节）；CI / 官网 / Release Notes / install.sh 注释路径已同步到 `macos/`。偏差：计划草稿曾把面板基准宽误算为 472dp，按 macOS 最宽首行 10 键修正为 598dp（同时修订单测与本文档）。 |
| 2026-12-15 | 阶段 2 · Android 工程与单测 | 已完成 | 9d2c4d3 | `./gradlew :app:testDebugUnitTest` 11 项全绿；`./gradlew :app:assembleDebug` 成功（APK 约 1.2MB，含 `assets/flypy-keymap.json`，仅 3 项权限且无 `INTERNET`）。偏差：`KeymapPanelView` 绘制韵母标注时改为按行盒计算基线，修正多韵母文字偏移；`PermissionGuideView` 合并进 `MainActivity` 的 `showGuide()`，不单独建类。 |
| 2026-12-15 | 阶段 3 · 真机验证 | 已完成 | 9d2c4d3 | vivo V2361A（Android 16）`adb install -r` 成功。验证：无权限引导卡片显示（截图）；跳转系统悬浮窗权限页并开启后 `appops get ... SYSTEM_ALERT_WINDOW` 为 allow；返回自动弹出面板覆盖在当前界面之上（窗口 `[43,940][1036,1460]`，1080×2400 屏幕，宽约 92%，三行 26 键文字完整、右上角 ✕ 可见，深/浅色截图正确）；`input swipe` 拖动位置变化并夹取到可用区顶部 `(0,152)`；点击 ✕ 后面板窗口与服务计数归零、无残留通知；再次 `am start` 默认居中 `(43,940)`；`cmd uimode night` 原值 `yes`，临时切 `no` 验证浅色后已恢复 `yes`，`accelerometer_rotation=0`、`user_rotation=0` 未变。偏差：vivo 包安装器弹出「外部来源应用 / 继续安装」确认页，通过 `uiautomator dump` 坐标点击继续；权限页开启后返回键触发服务启动与面板显示。 |
| 2026-12-15 | 阶段 4 · 文档收尾与提交 | 已完成 | 9d2c4d3 | `README.md` 更新多平台目录、macOS 新路径、Android 构建/安装/侧边栏说明；本计划施工日志与偏差回写；`android/app/build`、`android/.gradle`、`android/local.properties`、`macos/.build`、`macos/dist` 均被 `.gitignore` 忽略；全部改动提交到 `dev`（未 push）。 |
| 2026-12-15 | 真机反馈修复 · 拖动与关闭交互 | 已完成 | 61f9c08 | 用户真机反馈拖动卡顿抖动、右上角 ✕ 过大。修复：触摸坐标改用 `rawX/rawY` 绝对屏幕坐标 + `Choreographer` 按帧节流 `updateViewLayout`，拖动几何抽为 `OverlayBounds.draggedPosition` 并加单测；按用户要求移除 ✕ 与顶部栏（面板基准高 284→248dp），改为双击面板任意位置关闭（`DoubleTapTracker`，系统双击超时与双击位移容差）并加单测；通知「关闭」保留。验证：JVM 单测全绿；真机重装后确认新面板无顶部栏（窗口 `(43,994)(993x412)`）、单指连续双击关闭且服务/窗口归零、单击无动作、慢速两击不关闭、拖动位置准确（+500px 位移误差约 27px，对角位移精确）、drag 后双击关闭正常；设备设置保持原值。 |
| 2026-12-15 | Android v0.2 · 主页面与按键高亮 | 已完成 | 1133382 | 新增 `HomeActivity` 主页面（版本行 `Android 版 v0.2.0 (2)`、悬浮面板状态与显示/关闭按钮、按键高亮状态与开启/应用信息入口、受限设置提示、使用提示、关于与隐私），`MainActivity` 改为透明路由（`LaunchSource` 识别 vivo 侧边栏 referrer 直开面板，其余进主页面，侧边栏未授权带 `EXTRA_FROM_SIDEBAR=true` 进主页面授权后自动弹面板并 finish），`versionName 0.2.0` / `versionCode 2`；新增无障碍 `KeyHighlightAccessibilityService` + `KeyHighlightExtractor`/`KeyHighlightState`/`KeyHighlightBus`，`KeymapPanelView` 按 macOS 节奏高亮（填充上限 0.15、描边与外发光、140ms 全亮 + 500ms 线性消退、Choreographer 逐帧）；`KeymapOverlayService` 注册总线并广播 `ACTION_STATE_CHANGED`。验证：JVM 单测 36 项全绿、`assembleDebug` 成功；真机 vivo V2361A 验证 ① `am start` 进主页面（浅色/深色截图，版本行正确）② 点「显示面板」→ 服务前台运行、主页面即时变「面板显示中/关闭面板」，点「关闭面板」恢复「显示面板」③ 侧边栏点鹤影（已授权）→ 直接弹面板、不经过主页面 ④ 拒绝悬浮窗权限后从侧边栏进入 → 主页面显示「未授权」与「去授权」，走系统悬浮窗页授权返回 → 自动弹面板并 finish（无 HomeActivity 残留）⑤ 临时开启无障碍（原值记录：`enabled_accessibility_services` 空、`accessibility_enabled=0`）→ `dumpsys accessibility` 已绑定服务，系统搜索框输入 `nihao` 时面板对应键高亮并消退（截图为证），主页面显示「已开启无障碍按键高亮」；测试后已恢复无障碍原值、`cmd uimode night` 原值 no、`accelerometer_rotation=0`、`user_rotation=0`，悬浮窗权限恢复 allow。偏差：主页面动态广播接收器在 targetSdk 36 上必须传 `RECEIVER_NOT_EXPORTED`（否则 `SecurityException` 崩溃，已修）；打开系统权限页的 Intent 去掉了 `FLAG_ACTIVITY_NEW_TASK`，避免侧边栏未授权回退（vivo 小窗 freeform 模式）时权限页被拉到另一任务导致返回后 HomeActivity 不恢复（已修）；`MainActivity` 的 `overridePendingTransition(0, 0)` 在 targetSdk 36 上有弃用告警但不影响构建。 |
| 2026-12-15 | Android v0.2 · 移除按键高亮 | 已完成 | ee95fe2 | 用户真机反馈开启无障碍后按键高亮基本无效；确认根因（软键盘不发 KeyEvent、`TYPE_VIEW_TEXT_CHANGED` 仅标准 EditText 逐字母触发、搜狗组合串与自绘输入框不触发）后按用户决定移除。删除无障碍服务/提取器/状态/总线及对应单测与 XML 配置，`AndroidManifest.xml` 去 service 声明，`strings.xml` 去相关文案并更新隐私说明，`HomeActivity` 去高亮卡片与无障碍入口，`KeymapPanelView` 恢复静态键面，`KeymapOverlayService` 去总线注册。验证：JVM 单测 21 项全绿、`assembleDebug` 成功；grep 确认无 `KeyHighlight`/highlight/无障碍残留；`README.md` 与本文档已同步；提交 `dev`（未 push）。 |
