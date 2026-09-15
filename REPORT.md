# AI Usage Bar — Phase 1 Report

日期：2026-09-04 · 平台：macOS 26.5.2 (arm64) · Swift 6.3.2（仅 Command Line Tools，无完整 Xcode）

---

## Working Providers

| Provider | 菜单栏 | 状态 |
|---|---|---|
| WorkBuddy | `WB 72%` | 代码就绪；等待开放平台 client_id + 授权后显示真实额度 |
| MiniMax | `MM 63%` | 代码就绪；Settings 里填入 Subscription Key 并 Test Connection 后显示真实额度 |
| DeepSeek | `DS ¥18.4` | 代码就绪；Settings 里填入 API Key 后显示真实余额 |
| ChatGPT | `GPT –` | 完成可行性探测，无稳定数据源，优雅降级（详见 ChatGPT Findings） |

## Data Source

- **WorkBuddy** — OAuth 2.1 + PKCE（`ASWebAuthenticationSession`，回调 `aiusagebar://oauth/callback`，无本地服务器）→ `GET https://www.workbuddy.cn/openapi/v2/credit`，取 `total_capacity_size` / `total_capacity_used`，`remaining% = (total-used)/total`。authorize/token 端点官方未公布发现元数据，代码默认 `https://www.workbuddy.cn/openapi/oauth/{authorize,token}`，可用 UserDefaults（`wb_authorize_url` / `wb_token_url` / `wb_credit_url`）覆盖。access/refresh token 均存 Keychain，access_token 到期前 60s 自动用 refresh_token 刷新。
- **MiniMax** — `GET {host}/v1/token_plan/remains`，Bearer 订阅 Key。默认 host `https://www.minimaxi.com`（国际版可切换 `www.minimax.io`）。已按实测 schema 实现：HTTP 恒 200、鉴权失败在 `base_resp.status_code`（1004/2049 → Authentication failed）、百分比即"剩余"、时间戳毫秒、按模型桶（general 优先）取 5h 窗口 + 周窗口。无 Token Plan 的账号显示 "Not available for this account"，不崩溃。
- **DeepSeek** — `GET https://api.deepseek.com/user/balance`，Bearer Key。解析 `is_available` / `balance_infos`（currency、total_balance、granted_balance、topped_up_balance）。菜单栏按 currency 显示 `¥18.42` / `$18.42`。
- **ChatGPT** — Unsupported（见下）。

## Verification

- **Build**：`swift build` 通过（0 error，修复后 0 warning）；`scripts/make_app.sh` 组装 `build/AIUsageBar.app`（LSUIElement，无 Dock 图标）+ ad-hoc 签名。
- **Run**：App 已启动，进程存活 >16s（覆盖 4+ 个轮换 tick），`~/Library/Logs/DiagnosticReports` 无崩溃记录。
- **Manual Test**：菜单栏轮换与 Dropdown 展开请目视验收（App 正在运行，当前为 Demo 数据模式）。
- **API Test**：三个平台的 JSON 解析逻辑用独立脚本按真实 schema 样例验证全部通过（MiniMax 成功包 + 鉴权失败包、WorkBuddy 顶层/`data`包裹两种形态、DeepSeek 余额包）。
- **Demo 模式**：Settings → "Demo data" 开关，Task 3 的 Mock 验收（GPT 81% / DS ¥18.42 / MM 63% / WB 72%）由此承载。

## ChatGPT Findings

1. **找到的数据源候选**：ChatGPT Desktop（已装 `/Applications/ChatGPT.app`）、本机 `~/.codex` 状态目录（属 ChatGPT Desktop 的内部数据库）、Codex CLI（**未安装**）、OpenAI 公开 API（仅 API Billing，与个人 5h/weekly 额度是两套体系）。
2. **官方稳定接口**：不存在覆盖 ChatGPT 个人 5h/weekly 额度的公开 API。Codex CLI 属"官方 CLI 输出"路径，但本机没有。
3. **不值得采用**：`~/.codex` 内部数据库（不稳定且被规则禁止）、网页抓取/逆向（明令禁止）。
4. **最终选择**：优雅降级，Provider 常驻显示 `GPT –` + "No programmatic data source"，并在检测到 Codex CLI 安装后自动提示 "Codex CLI detected"（Phase 2 再实现 CLI 输出解析）。
5. **当前能展示的额度**：无。

## Known Issues（真实存在的问题）

1. **WorkBuddy OAuth 有两个未确认项**：① 官方 scope 列表只发布了 `user.credit.exchange` 等 7 个 scope，**没有** `user.credit.readable`（第三方 wiki 提到过 `credit.read`）；② authorize/token 的确切 URL 未在任何可达的公开文档/发现端点中公布。两者都可能导致授权失败——需要开放平台注册应用后实测确认。
2. WorkBuddy 接入需先在 open.workbuddy.cn 注册应用（client_id + 审核通过），个人菜单栏 App 能否过审未知。
3. 菜单栏文本无法从 CLI 验证（无辅助功能权限），轮换的最终目视验收在你。
4. MiniMax 鉴权失败码 1004/2049 的语义来自第三方实测记录 + 官方 FAQ，若后续加新错误码需要更新映射。

## Next Recommended Task

**在 open.workbuddy.cn 注册应用拿到 client_id，实测 WorkBuddy OAuth 授权 + credit 接口，确认 scope 与 endpoint 真实可用性**——这是 Phase 1 唯一"代码就绪但未闭环"的真实数据源，也是 ChatGPT CLI 方案（安装 Codex CLI）之前的最短路径。

---

### 使用说明

```text
cd AIUsageBar && ./scripts/make_app.sh   # 构建
open build/AIUsageBar.app                # 启动（当前已在运行）
```

- Settings（Dropdown → Settings）：切换 Demo/真实模式、轮换 2/4/8s、刷新 1/5/15min、填入 DeepSeek / MiniMax Key（存 Keychain）、WorkBuddy 填 client_id 后 Connect 走授权。
- API Key / Token 全部存 macOS Keychain（service `com.bering.aiusagebar`），不进源码、不进 UserDefaults、不进日志。

---

## Update (2026-09-04 15:24)

- **WorkBuddy Provider 已移除**：个人开发者无法申请开放平台应用（scope `user.credit.readable` 未开放），按用户决定从代码中整体摘除（Provider / OAuth 协调器 / Settings 区块），现在仅保留 MiniMax、DeepSeek、ChatGPT 三个 Provider。
- **"数据不准"问题澄清**：之前看到的数字是 Demo 模式（Task 3 Mock 验收用）写死的假数据（81% / ¥18.42 / 63% / 72%），且当时未配置任何 API Key。已关闭 Demo 模式；填入真实 Key 后显示的才是真实数据。
- 重建通过（0 error / 0 warning），App 已重启，当前菜单栏轮换 MM / DS / GPT（未配置时显示 –）。

---

## Update (2026-09-04 16:20): ChatGPT 接入闭环 🎉

**方案**：官方 Codex App Server JSON-RPC（`codex app-server` over stdio），握手 `initialize → initialized` 后调用 `account/rateLimits/read`。协议字段经本机 `codex app-server generate-json-schema` 生成的官方 schema 确认（RateLimitWindow: usedPercent / windowDurationMins / resetsAt）。

**实现**：
- `Providers/CodexAppServerClient.swift`：Process 拉起原生 codex 二进制（探测顺序：homebrew → usr/local → ~/.local → WorkBuddy 托管 workspace），line-delimited JSON-RPC，45s 看门狗（超时终止进程），阻塞交换跑在全局队列不占协程池。
- `ChatGPTProvider` 重构：按 `windowDurationMins` 识别窗口（300→5h / 10080→Weekly），**不依赖 primary/secondary 顺序**；菜单栏显示最紧张窗口的剩余百分比；Dropdown 列出全部窗口 + reset 时间 + planType。未装 CLI → "Codex CLI required"，未登录/网络失败 → unavailable + 具体原因。无通知监听（轮询模型，5min 间隔足够），留作后续。

**两个关键坑（实测踩出）**：
1. codex 只认**大写** `HTTPS_PROXY`/`HTTP_PROXY`，小写直接忽略→直连→秒挂
2. GUI App 无 shell 环境，代理值须代码里读 macOS 系统代理（SCDynamicStoreCopyProxies）注入子进程

**实测数据（2026-09-04 16:15）**：planType=plus，5h 窗口已用 54%（剩 46%），Weekly 已用 31%（剩 69%）。

**语义澄清**：此处显示的是 ChatGPT 账号的 **Codex 额度**，不代表网页聊天/Deep Research/图片/语音额度（后者仍无公开 API）。

至此 Phase 1 四个 Provider 全部闭环：MiniMax ✅ / DeepSeek ✅ / ChatGPT(Codex) ✅ / WorkBuddy ❌（平台限制移除）。

---

## Update (2026-09-15): GLM（智谱）Coding Plan 额度接入 🎉

**方案**：`GET {site}/api/monitor/usage/quota/limit`，`Authorization: <raw API key>`（智谱**不加 Bearer 前缀**；401 时用 Bearer 重试一次兜底）。国内站 `open.bigmodel.cn`、国际站 `api.z.ai` 同路径同格式，Settings 里 Picker 切换（UserDefaults `glm_site`，默认国内站）。Key 存 Keychain（account `glm_api_key`）。

**端点调研结论**（该接口官方未公开文档，交叉验证自三个开源实现的真实样本：cc-switch `coding_plan.rs`、dsh-quota-panel、glm-plan-usage2 `api-research.md`）：
- 信封 `{code:200, msg, success, data:{level, limits[]}}`；`success:false` → 读 `msg`；HTTP 401/403 → Key 无效。
- `limits[]`：`type` = `TOKENS_LIMIT`（`unit:3` = 5 小时窗，`unit:6` = 每周窗）/ `TIME_LIMIT`（MCP 工具调用计数，带 `usage`/`currentValue`/`remaining`）/ `CREDIT_LIMIT`（资源包）。**注意 `percentage` 是"已用"百分比**（与 MiniMax 相反），已换算为剩余以符合本 app 语义。
- `nextResetTime` 为 epoch **毫秒**。
- 新套餐返回 5h + Weekly 两条 TOKENS_LIMIT；旧套餐仅一条；菜单栏取剩余最低的窗口（与 Codex 逻辑一致）。

**实现**：
- `Providers/GLMProvider.swift`（新增）：窗口解析 + 最差窗口进菜单栏 + Dropdown 列全部窗口（剩余% + reset 时间）+ 套餐档位（level）+ MCP Tools 计数行。
- 按量付费余额（`/api/paas/v4/users/me/balance`）作为尽力而为的附属行：官方未公开文档、格式不稳定，宽容解析 `totalBalance/voucherBalance/cashBalance`，**任何失败静默跳过**，不影响套餐额度主链路。
- `Models.swift` 加 `.glm`（显示名 "GLM (Zhipu)"，菜单栏紧凑缩写 **Z**——"G" 已被 GPT 占用）；`UsageStore` 注册 + Demo 快照；`SettingsView` 新增 GLM 区（Key + 站点切换 + Test Connection）。

**已知限制**：
- 团队版（`?type=2` + `bigmodel-organization`/`bigmodel-project` 头）暂不支持，需要 org/project ID，留作后续。
- 按量余额行依赖未公开接口，字段名可能随服务端变化；失败即隐藏，不影响套餐窗口显示。

至此当前支持：MiniMax ✅ / DeepSeek ✅ / ChatGPT(Codex) ✅ / GLM(Coding Plan) ✅ / WorkBuddy ❌（平台限制移除）。

---

## Update (2026-09-15): Dropdown 显示 bug 修复 + Codex 健壮性

**用户报告**：菜单栏下拉里 ChatGPT/Codex 显示 `Unavailable — codex app-server timeout`、`Updated Never`；DeepSeek 主副两行都显示 `¥15.21 balance`；MiniMax 两行 `100% remaining` / `98% remaining` 无法区分。

**诊断（用真实代码路径跑 harness 复现，非猜测）**：
- Codex 的 `timeout` **不是代码缺陷**：把 `CodexAppServerClient` / `ChatGPTProvider` 原样编成 CLI harness 连跑，6/6 全部成功（1.1~18.5s，拿到 planType=plus、5h 剩 38%、Weekly 剩 44%）。13 次里只出现 1 次瞬时失败（`error sending request for url (https://chatgpt.com/backend-api/wham/usage)`，21.5s）。所以是网络/代理抖动，不是协议或鉴权问题。
- 另排除了 4 个假设：二进制正常（codex-cli 0.153.2）、环境变量无关（full / 仅 HOME / 仅 HOME+PATH / 空环境四种都 4~6s 返回）、`codex_proxy` 无脏覆盖、系统代理探测正常。
- 显示 bug 是**跨 Provider 的共性**：主行数字在副行被原样重复一遍（DeepSeek `¥15.21` 两行、Codex `38%` 与 `5h 38%`），MiniMax 则两个窗口没有名字。

**修复**：
- **去重复**：每个 Provider 的主行是"最紧张窗口"，副行不再重复该数字，改为只点明是哪个窗口 + 重置时间。MiniMax / ChatGPT / GLM 统一成 `5h window · resets …` + `Weekly  X% remaining` + 套餐档位。
- **DeepSeek 明细**：`.money` 渲染出来固定是"… balance"，所以明细行必须自己带标签。改成 `Topped up ¥15.00` / `Granted ¥3.42`；且当明细与总额等价时（截图里 total=toppedUp=15.21）**不再输出**，只在真正拆分时才显示。
- **Codex 健壮性（真实缺陷）**：
  1. `stderr` 原本挂了个从没人读的 `Pipe` —— codex 日志写满 64KB 缓冲会阻塞子进程，表现为超时。改为 `FileHandle.nullDevice`。
  2. `LineReader` 原本每次请求都新建，会把同一次 pipe read 里多读到的行（比如和响应同一块的 notification）静默丢弃。改为整个会话共用一个 reader。
  3. 瞬时失败（timeout / processDied / backendError）**重试一次**再报错，`CodexError.isTransient` 判定。

**验证**：`swift build` 与 release 打包 0 error / 0 warning；Codex harness 6/6 成功且新格式确认无重复；DeepSeek 明细分支 4 个用例 + MiniMax 标签断言全部通过；用不可达代理（`codex_proxy=http://127.0.0.1:9`）强制失败，确认重试后 0.2s 干净报错、不挂起。
