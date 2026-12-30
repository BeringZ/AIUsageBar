# AIUsageBar

macOS 原生菜单栏 AI 额度监控小工具（Swift / SwiftUI），无需驻留 Dock 图标，自动轮播多家 AI 服务的实时余额与限额窗口。

## 支持的服务

| 服务 | 数据来源 | 展示内容 |
| --- | --- | --- |
| **DeepSeek** | `GET https://api.deepseek.com/user/balance` | 实时余额（自动识别 `CNY` / `USD`）与充值/赠送明细 |
| **MiniMax** | `GET {host}/v1/token_plan/remains`（支持切换 `minimaxi.com` / `minimax.io`） | Token Plan 滚动窗口与周窗口剩余百分比及重置时间 |
| **ChatGPT (Codex)** | 本地 `codex app-server` 官方 JSON-RPC（`account/rateLimits/read`） | Codex 5h / Weekly 限额剩余百分比、重置时间与套餐类型（无需 API Key，复用 CLI 登录态） |

> 说明：ChatGPT 项读取的是已登录账号的 **Codex** 额度窗口，不代表网页版聊天、Deep Research 或图片/语音额度。

## 特性

- **原生轻量**：SwiftUI MenuBarExtra（`LSUIElement` 无 Dock 图标），低内存常驻，支持菜单栏轮播与紧凑模式
- **安全存储**：API Key 全程存入 macOS Keychain（`com.bering.aiusagebar`），不写入源码、`UserDefaults` 或日志
- **自动系统代理**：GUI App 缺少 Shell 环境变量时，自动通过 `SCDynamicStoreCopyProxies` 读取系统 HTTPS 代理并注入 `codex app-server` 子进程（大写 `HTTPS_PROXY` / `HTTP_PROXY`）
- **状态可观测**：未安装 CLI、未登录、鉴权失败或网络异常均会优雅降级并显示具体原因；内置 Demo 数据开关便于界面预览

## 环境要求

- macOS 14.0+（Swift Package 目标平台）
- Swift 6 工具链（Command Line Tools 即可，无需完整 Xcode）
- 可选：如需查看 ChatGPT (Codex) 额度，需先安装并登录 Codex CLI：

```bash
brew install --cask codex   # 或 npm install -g @openai/codex
codex                       # 完成 "Sign in with ChatGPT"
```

## 构建与运行

```bash
./scripts/make_app.sh
open build/AIUsageBar.app
```

`scripts/make_app.sh` 会执行 Release 编译、组装 `build/AIUsageBar.app`、进行 ad-hoc 签名并安装至 `~/Applications/AIUsageBar.app`。

首次打开后，点击菜单栏图标 → **Settings**，可配置：
- DeepSeek / MiniMax API Key（可选自定义 MiniMax Host）
- 轮播间隔、刷新频率与 Demo 模式开关
- 启用服务与轮播顺序

## 开源协议

[MIT](LICENSE)
