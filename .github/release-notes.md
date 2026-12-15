# 鹤影 · HeYing v{{VERSION}}

专为 macOS（14.0+）打造的按需唤起小鹤双拼练习助手：常驻菜单栏、卡顿自动浮现键位、拖拽晃动即关、纯本地零联网。

> 安装包采用**开源免签名分发路线**（未经过 Apple 开发者公证），浏览器直接下载后首次打开时系统安全提示属正常现象，按下方说明放行即可；使用终端一键安装命令可零警告完成安装。

## 下载安装包

| 文件 | 适用平台 |
|---|---|
| `HeYing_{{VERSION}}_aarch64.dmg` | macOS 14.0+（Apple Silicon） |

## 终端一键安装（推荐，免 Gatekeeper 弹窗）

```bash
curl -fsSL https://raw.githubusercontent.com/honlnk/HeYing/main/macos/scripts/install.sh | sh
```

## 浏览器下载 DMG 后首次打开被拦截怎么办

未签名的应用会被 macOS Gatekeeper 拦截（提示「无法打开，因为无法验证开发者」或「已损坏」）。任选以下两种方式放行：

1. **系统设置** → **隐私与安全性** → 下拉到「安全性」一节 → 点击鹤影旁的「**仍要打开**」；
2. 或在终端执行：
   ```bash
   xattr -cr /Applications/HeYing.app
   ```
   然后正常打开即可。

## 更多链接

- 项目官网（演示与最新版下载）：https://heying.honlnk.com
- 问题反馈：https://github.com/honlnk/HeYing/issues
