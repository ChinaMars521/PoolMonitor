![PoolMonitor 4.5.1 主屏小组件展示两组剩余额度和四个示例账号](docs/assets/cover.png)

# PoolMonitor

在 iPhone 上查看自托管 [CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI) 的运行情况。打开总览看 5 小时和每周还剩多少额度，点开一条请求查它用了哪个账号，也可以直接在主屏上看最近活跃的 Codex 账号。

**4.5.1 · Build 29**　|　iOS 17+　|　SwiftUI · WidgetKit　|　[MIT](LICENSE)

[图文操作手册](docs/guide.md) · [10 页 PDF](docs/PoolMonitor-Guide.pdf) · [离线交互演示](docs/demo.html) · [构建与接口说明](docs/development.md) · [示例数据](docs/examples/summary.json)

## 先用示例账号试一遍

用 Mac 上的 Xcode 打开工程，选择 **PoolMonitor** 方案和 iOS 17 或更新的模拟器，按 **⌘R**。从 **控制台 → 系统 → 查看离线示例** 开始，四个示例账号就会出现在总览。演示数据随应用打包，查看时无需配置服务器或输入密钥。点顶部横幅即可返回连接设置。

```sh
git clone https://github.com/ChinaMars521/PoolMonitor.git
cd PoolMonitor
open PoolMonitor.xcodeproj
```

没有 Xcode 也可以下载[浏览器交互演示](docs/demo.html)，直接练习下面的请求排查。

> **接入真实数据** 需要一台已获授权、提供 `/app/summary` 的 HTTPS 管理代理。仓库提供客户端、小组件和[可选的服务端 OAuth 续期模块](Server/README.md)，完整管理代理需要另行准备。仅部署上游 CLIProxyAPI 或持有普通模型 API Key 无法连接控制台。详见[接口约定](docs/development.md#api)。

## 跟着做一次请求排查

![五步操作演示。进入用量的请求明细，搜索 harbor，打开仅失败，点选红色记录，再核对请求 ID](docs/assets/walkthrough.gif)

在 **用量 → 请求明细** 搜索 `harbor`，会看到一条成功记录和一条失败记录。点 **仅失败**，打开剩下的 `sample-pro` 记录，就能找到请求 ID `demo-172`。再按时间和 ID 到服务端日志里查原因。

GitHub 文件页显示 HTML 源码，点右上角的下载按钮保存后用浏览器打开即可。演示使用内置样本，全程离线。

[逐步查看静态截图](docs/guide.md#requests) · [打开原始动图](docs/assets/walkthrough.gif)

## 首次连接

1. 打开 **控制台 → 系统 → 服务器连接**。展开侧栏时，从 **日志、配置与系统** 进入。
2. 填入管理代理的 HTTPS 基础地址和管理密钥。地址形如 `https://pool.example.com`，请换成自己的地址，省略 `/app/summary` 和 `/v1`。
3. 点 **保存并测试**。看到 **连接成功** 后，返回 **总览** 下拉刷新，核对更新时间和健康账号数。

管理地址和密钥保存在本机钥匙串。更换服务器地址需重新输入密钥。真机安装前，请先为主应用和小组件[配置自己的签名与 App Group](docs/development.md#build)。

[查看连接页截图](docs/guide.md#connect) · [排查 401、404、空数据和小组件不同步](docs/guide.md#help)

## 日常操作

| 我想知道 | 打开这里 | 先看什么 |
| --- | --- | --- |
| 现在还能用多少 | [总览](docs/guide.md#quota) | 分开看短周期与每周余量，展开额度卡看单个账号 |
| 刚才谁在处理请求 | [用量 → 请求明细](docs/guide.md#requests) | 记录时间、调度子号、模型和状态 |
| 哪个模型消耗较多 | [用量 → 费用与模型](docs/guide.md#usage) | 输入、输出、缓存读取和估算成本 |
| 哪个账号需要处理 | [账号 → 凭证池](docs/guide.md#accounts) | 筛选异常或停用，打开详情查看冷却和授权状态 |
| 一个模型能否响应 | [路由 → 模型测速](docs/guide.md#routing) | 选定单个模型测试，测试可能消耗额度 |
| 服务为什么报错 | [控制台 → 日志](docs/guide.md#console) | 用请求时间和 ID 缩小范围，分享前先脱敏 |

## 主屏与锁屏

![Codex 额度与账号小组件的中号、小号、锁屏和大号示例](docs/assets/widgets.png)

主屏优先展示近 10 分钟有成功请求的健康 Codex 账号。示例中 `harbor` 的短周期余量只有 48%，仍排在剩余 100% 的 `atlas` 前面，因为它刚完成了一次请求。近期活跃只能说明最近有成功记录。

[添加小组件](docs/guide.md#widgets) · [使用展开侧栏和分栏](docs/guide.md#duo) · [了解后台续期边界](docs/guide.md#recovery)

## 关于这份演示

截图由 SwiftUI 视图在离线环境中渲染，部分画面只展示相关控件。域名、账号、请求、金额和延迟均为演示数据。iPhone Duo 布局使用模拟窗口，真机显示以系统和签名环境为准。

本项目使用 [MIT 许可证](LICENSE)，与上游 CLIProxyAPI 独立维护。欢迎用合成数据提交复现步骤和改进建议。请先阅读[安全说明](SECURITY.md)和[本地测试指南](scripts/README.md)。
