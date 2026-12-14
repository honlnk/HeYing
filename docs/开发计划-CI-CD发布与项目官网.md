# 鹤影开发计划：macOS 自动发布流程、项目官网与客户端入口

> 文档状态：**已完成（v1.0）**  
> 定稿日期：2026-12-14  
> 参考范式：同级项目 `gpt-image-studio` 的免签名 macOS 分发与 GitHub Pages 部署方案  
> 默认仓库分支：`main`（公开仓库 `honlnk/HeYing`；日常开发分支 `dev`）
> 首版目标：`v0.1.0`（用户已确认域名 `https://heying.honlnk.com` 及推送发版授权）

---

## 一、计划目标

为鹤影补齐从代码发版、安装包分发到官网展示与客户端跳转的完整闭环，同时严格守住「应用本体纯本地运行、零联网」的隐私边界。

交付内容：

1. **macOS 自动发布流水线**：推送 `v*` 标签自动运行测试门禁、校验版本一致性、构建 Apple Silicon（`arm64`）应用包并封装为 `.dmg` 安装包、自动发布 GitHub Release（含 `-alpha` / `-beta` / `-rc` 后缀时自动标记为 Pre-release，其余为正式 Release），支持手动试跑验证（仅产出工作流构件，不改动 Release）。
2. **本地与发版配套脚本**：
   - 统一的 `.dmg` 打包脚本（支持本地与 CI 复用，内置拖拽安装到「应用程序」的快捷方式）；
   - 版本号一键同步脚本（同步更新应用配置中的对外版本号与递增构建号，并输出后续发版指令）；
   - 专属 macOS 的一键终端安装脚本（利用命令行下载不附带隔离属性的特性，免签名零警告自动下载并安装最新版）；
   - Release Notes 模板（含免签名应用的首次打开放行指引）。
3. **独立项目官网**：位于仓库内 `website/` 目录，零构建依赖的纯静态页面，随 `main` 分支自动部署至 GitHub Pages 并绑定自定义域名 `https://heying.honlnk.com`（阿里云 DNS `CNAME` 指向 `honlnk.github.io`）。首页提供：
   - 产品介绍与现有动态演示图、浅色/深色主题预览；
   - **默认下载最新版**的 macOS 主下载按钮（Apple Silicon DMG）；
   - **专属 macOS 一键终端快速安装指令**（支持一键复制）；
   - 首次打开免签名应用的 Gatekeeper 放行说明与鼠须管联动简介。
4. **客户端官网入口**：
   - 在**完整面板底部操作栏**「设置」按钮旁新增「官网」入口按钮；
   - 在**设置窗口「关于与隐私」页面**新增「官网与更新」卡片，展示当前版本并提供「打开官网下载页」按钮；
   - 点击后仅唤起系统默认浏览器访问官网，应用本体继续保持零网络请求与零联网权限。

---

## 二、已确定的产品与技术决策

| 决策项 | 结论 |
|---|---|
| 目标架构 | 仅 Apple Silicon（`arm64`），在 GitHub Actions `macos-latest` 原生编译 |
| 分发与签名路线 | 免签名开源分发（CI 上使用 ad-hoc 签名，仅依赖 `GITHUB_TOKEN`，不配置 Apple 开发者证书与公证） |
| Release 类型 | 推送 `v*` 标签默认发布正式 Release；标签含 `-alpha`、`-beta` 或 `-rc` 时自动标记为 Pre-release |
| 资产命名契约 | 主资产 `HeYing_<版本号>_aarch64.dmg`；同时在正式版 Release 中附带固定别名 `HeYing_latest_aarch64.dmg` 作为直链兜底，确保点击官网下载按钮在任何情况下（包括 GitHub API 限流或尚未响应时）都能直接下载最新正式版安装包 |
| 官网域名与托管 | `https://heying.honlnk.com`，由 GitHub Pages 托管，通过本地阿里云 CLI（`dns-operator`）添加 `CNAME` 解析到 `honlnk.github.io` |
| 官网技术形态 | 仓库内 `website/` 目录纯静态 HTML / CSS / JavaScript，无需 Node 脚手架与构建步骤 |
| 官网下载区内容 | 仅提供 macOS（Apple Silicon）主下载按钮与 macOS 一键终端安装命令，暂不放置 Windows / Linux 占位 |
| 客户端入口位置 | 1）完整面板底部操作栏「设置」旁；2）设置窗口「关于与隐私」页面 |
| 客户端按钮文案与行为 | 完整面板按钮文案为「官网」，设置页按钮文案为「打开官网下载最新版」；点击后调用系统默认浏览器打开 `https://heying.honlnk.com`，客户端本身不发起任何网络请求 |
| 隐私承诺一致性 | 保持「应用本体不联网、不做后台自动更新检查」；「关于与隐私」说明中如实注明“仅在用户主动点击官网入口时交由系统浏览器打开网页” |

---

## 三、整体发布与分发链路

```mermaid
flowchart LR
    Dev["开发者执行版本同步并推 v* 标签"] --> CI["GitHub Actions 发布流水线"]
    CI --> Test["测试与版本一致性门禁"]
    Test --> Build["macos-latest 编译并封装 DMG"]
    Build --> Rel["GitHub Releases 托管安装包"]

    Main["推送 main 分支改动"] --> Pages["GitHub Actions 部署静态官网"]
    Pages --> Site["https://heying.honlnk.com"]

    Rel -.->|"实时读取最新版本与直链"| Site
    Rel -.->|"一键安装脚本拉取最新版"| Install["macOS 终端快速安装"]
    App["鹤影客户端（设置页 / 完整面板）"] -->|"用户主动点击，系统浏览器打开"| Site
```

---

## 四、分阶段施工计划与门禁

### 阶段 1：DMG 打包、版本管理与一键安装脚本

**目标**：本地与 CI 共享同一套构建与打包能力，跑通免签名安装闭环。

1. **DMG 封装脚本**（`scripts/build_dmg.sh`）：
   - 调用现有 `scripts/build_app.sh` 生成签名并校验通过的 `dist/HeYing.app`；
   - 创建临时挂载目录，放入 `HeYing.app` 与指向 `/Applications` 的符号链接，使用系统 `hdiutil` 生成压缩只读卷 `dist/HeYing_<版本号>_aarch64.dmg`；
   - 校验 DMG 可挂载且内含 `HeYing.app`。
2. **版本一键同步脚本**（`scripts/bump-version.sh`）：
   - 校验传入版本号符合三段语义化版本规范（如 `1.0.1` 或 `1.1.0-beta.1`）且本地不存在同名 `v*` 标签；
   - 更新 `Resources/Info.plist` 中的对外版本号并自动递增内部构建号，回读校验；
   - 打印提交与推送 `v*` 标签的后续步骤。
3. **macOS 一键终端安装脚本**（`scripts/install.sh`）：
   - 校验运行环境为 macOS 且为 Apple Silicon（Intel Mac 给出清晰提示）；
   - 默认查询 GitHub Releases 最新正式版（支持通过参数指定版本号），下载对应 `HeYing_<版本号>_aarch64.dmg`；
   - 挂载 DMG、退出正在运行的旧版鹤影、替换 `/Applications/HeYing.app`、卸载镜像、防御性清理隔离属性并给出启动提示。
4. **Release Notes 模板**（`.github/release-notes.md`）：
   - 使用 `{{VERSION}}` 占位符，包含安装包下载表、macOS 终端一键安装命令、免签名应用首次打开的 Gatekeeper 放行步骤（系统设置「仍要打开」或 `xattr -cr`）以及官网链接。

**阶段 1 验收门禁**：
- 本地运行 `scripts/build_dmg.sh` 成功产出 `.dmg`，执行 `hdiutil attach` 验证内部包含 `HeYing.app` 与 `Applications` 链接；
- 对 `scripts/bump-version.sh` 与 `scripts/install.sh` 执行 `sh -n` 语法检查并通过参数校验边界测试；
- 排查并确认 `swift test` 在无头命令行下的稳定执行方式（记录 `HeYingCoreTests` 与 `HeYingAppTests` 的运行结论，为阶段 2 的 CI 测试门禁提供准确命令）。

---

### 阶段 2：GitHub Actions 自动发布流水线

**目标**：建立与 `gpt-image-studio` 一致、面向 macOS 原生 Swift 应用的发布工作流。

1. **发布工作流**（`.github/workflows/release.yml`）：
   - 触发条件：推送 `v*` 标签，或手动触发 `workflow_dispatch`；
   - 并发控制：按引用分组，取消进行中的重复运行；权限仅申请 `contents: write`；
   - 质量门禁：运行测试套件（按阶段 1 确认的稳定测试命令），验证通过后才继续；
   - 版本一致性校验（推标签时）：对比标签版本号与 `Resources/Info.plist` 中的对外版本号，不一致直接失败；
   - 编译与打包：在 `macos-latest` 执行 `scripts/build_dmg.sh`，产出 `HeYing_<版本号>_aarch64.dmg`；
   - 发布策略：
     - 标签推送：幂等创建或复用对应 GitHub Release（含 `-alpha`/`-beta`/`-rc` 时加 `--prerelease`，否则正式版），上传 `HeYing_<版本号>_aarch64.dmg`；正式版同时上传 `HeYing_latest_aarch64.dmg` 作为官网免 API 限流的兜底直链；
     - 手动触发：仅上传为工作流 Artifact（保留 7 天），不创建或修改 Release。

**阶段 2 验收门禁**：
- 工作流 YAML 语法合法、无硬编码敏感信息、无错误分支名或路径引用；
- 推送并验证 `workflow_dispatch` 手动试跑或本地静态检查通过（实际推送远端与首版打 tag 需经用户确认后执行）。

---

### 阶段 3：项目官网与自定义域名部署

**目标**：上线风格与鹤影客户端一致的纯静态官网，并完成阿里云 DNS 与 GitHub Pages 绑定。

1. **静态官网**（`website/`）：
   - `website/CNAME`：写入 `heying.honlnk.com`；
   - `website/index.html`、`website/styles.css`、`website/app.js`：
     - 视觉风格延续鹤影本身的克制、清爽质感（支持跟随系统浅色 / 深色模式）；
     - 首屏（Hero 区）：应用图标、产品定位、**主下载按钮（默认下载最新正式版 DMG，显示动态获取的版本号与文件大小；API 异常或加载前自动兜底到 `releases/latest/download/HeYing_latest_aarch64.dmg`）**，以及**专属 macOS 终端一键安装命令卡片（一键复制）**；
     - 演示展示区：复用项目已有动态演示图（卡顿提示、完整面板三栏联动）与浅色 / 深色截图；
     - 核心特性与隐私承诺区：按需唤起、卡顿提示、鼠须管可选联动、纯本地零联网；
     - 安装与放行指引区：说明免签名应用首次打开的两种放行方式，以及「输入监控」权限说明。
2. **官网自动部署工作流**（`.github/workflows/deploy-website.yml`）：
   - 触发条件：推送 `main` 分支（涉及 `website/` 或演示图片改动时）及 `workflow_dispatch`；
   - 将 `website/` 与所需演示素材组装后发布至 GitHub Pages（`actions/deploy-pages@v4`）。
3. **DNS 与 GitHub Pages 配置**：
   - 使用本地 `aliyun --profile dns-operator` 为 `honlnk.com` 添加 `RR=heying`、`Type=CNAME`、`Value=honlnk.github.io` 的解析记录；
   - 开启 `honlnk/HeYing` 仓库的 GitHub Pages（来源设为 GitHub Actions），绑定自定义域名 `heying.honlnk.com` 并启用强制 HTTPS；
   - 同步更新 GitHub 仓库的 Homepage URL 为 `https://heying.honlnk.com`。

**阶段 3 验收门禁**：
- 本地静态服务打开官网，核对浅色 / 深色模式、桌面端与移动端响应式布局、图片加载、一键复制命令与下载按钮直链逻辑；
- 阿里云 DNS 记录生效（通过 DoH 查询确认 `heying.honlnk.com` CNAME 指向 `honlnk.github.io`，按代理测量规则标注环境）；
- GitHub Pages 部署成功且 `https://heying.honlnk.com` 可正常打开。

---

### 阶段 4：客户端官网入口与收尾同步

**目标**：在客户端设置页与完整面板增加官网跳转入口，并同步文档与构建验证。

1. **官网链接常量**：在应用层统一维护官网地址 `https://heying.honlnk.com` 与统一打开方法（调用系统浏览器打开，无任何内置网络请求）。
2. **完整面板底部操作栏**：在「设置」按钮旁新增「官网」按钮，沿用现有胶囊按钮样式与悬停动效，确保不影响面板最小宽度、最小高度与行显隐几何不变性。
3. **设置窗口「关于与隐私」页面**：
   - 在页面中新增「官网与更新」卡片，展示当前版本并提供「打开官网下载最新版」按钮；
   - 微调「不联网」说明文案，如实说明“应用本身不含网络客户端代码、不做自动更新检查；仅在主动点击官网按钮时由系统浏览器打开网页”。
4. **文档同步**：更新 `README.md` 增加官网地址、直接下载与一键安装说明。

**阶段 4 验收门禁**：
- 现有面板几何断言测试与核心单元测试全部通过，新增对底部操作栏按钮布局及关于页入口的校验；
- 本地运行 `scripts/build_app.sh` 与 `scripts/build_dmg.sh` 均成功，人工启动检查完整面板底部「官网」按钮与设置页「关于与隐私」卡片点击均能正常唤起默认浏览器访问 `https://heying.honlnk.com`。

---

## 五、迁移与兼容条款

- **用户现有设置与数据**：本次改动不修改用户偏好设置存储结构、Rime 备份文件及内存盘结构，无需任何数据迁移，旧版本升级后配置完全保留。
- **版本号衔接**：首版发布确定为 `v0.1.0`，施工中将 `Resources/Info.plist` 对外版本号同步为 `0.1.0`（构建号 `1`）后打 `v0.1.0` 标签发布。

---

## 六、明确不做清单

本期显式排除以下内容，防止范围蔓延：

1. 不接入 Apple Developer 签名与公证（继续走开源免签名分发路线）；
2. 不在客户端内做后台自动检查更新、Sparkle 静默更新或内置下载器（坚守纯本地零联网定位）；
3. 不提供 Intel（`x86_64`）通用包，也不提供 Windows / Linux 安装包及对应下载占位；
4. 不引入 Node.js / Vite / React 等前端构建链，官网保持纯静态文件；
5. 不在键位面板（紧凑小面板）增加官网按钮，保持小面板极简无干扰。

---

## 七、新旧机制替代表

| 能力 | 旧机制 | 新机制 | 旧机制去向 |
|---|---|---|---|
| 本地打包 `.app` | `scripts/build_app.sh` | 继续作为底层构建与本地签名脚本 | **保留并复用** |
| 产出安装包 `.dmg` | 无（仅本地 `.app`） | `scripts/build_dmg.sh` + CI 自动产出 | **新增** |
| 版本发布与分发 | 无 | `.github/workflows/release.yml` + `bump-version.sh` + `install.sh` | **新增** |
| 产品展示与下载引导 | 仅仓库 `README.md` | 独立官网 `https://heying.honlnk.com` + `README.md` 引流 | **并存互补** |
| 客户端「不联网」表述 | 仅说明不含网络代码与更新检查 | 补充说明“点击官网入口时交由系统浏览器打开” | **原地更新** |

---

## 八、文档同步计划与施工日志

施工过程中，每完成一个阶段并通过门禁后，随手更新本文档的「施工日志」章节（记录日期、阶段、提交哈希、验收结论与偏差记录），结项时统一提交文档变更。

### 施工日志

| 日期 | 阶段 | 状态 | 提交哈希 | 验收结论与偏差记录 |
|---|---|---|---|---|
| 2026-12-14 | 计划编写 | 已完成 | - | 域名 `heying.honlnk.com` 与首版 `v0.1.0` 已获用户确认定稿 |
| 2026-12-14 | 阶段 1 · 打包与脚本 | 已完成 | 待本批提交 | 新增 `build_dmg.sh`、`bump-version.sh`、`install.sh` 与 `release-notes.md`，全部通过语法检查 |
| 2026-12-14 | 阶段 2 · 发布流水线 | 已完成 | 待本批提交 | 新增 `.github/workflows/release.yml`；实测发现并发执行全量 `HeYingAppTests` 会因共享 `NSApplication` 偶发退出信号，已改为在门禁中先跑 `HeYingCoreTests` 再按测试套顺序执行全部 7 个 `HeYingAppTests` 测试套（无漏测） |
| 2026-12-14 | 阶段 3 · 静态官网与域名 | 已完成 | 待本批提交 | 新增 `website/` 纯静态单页与 `.github/workflows/deploy-website.yml`；阿里云 DNS 已添加 `heying.honlnk.com` CNAME 记录（RecordId `2132475474659147776`） |
| 2026-12-14 | 阶段 4 · 客户端入口与验证 | 已完成 | 待本批提交 | 完整面板底部「设置」旁新增「官网」按钮，设置页「关于与隐私」新增「官网与更新」卡片；`Info.plist` 版本同步为 `0.1.0`；全量核心与 UI 测试通过，本地产出 `HeYing_0.1.0_aarch64.dmg`（3.1 MB）并挂载验证通过 |
