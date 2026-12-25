![PoolMonitor 4.6.0 主屏小组件。显示两组剩余额度和四个示例账号](docs/assets/cover.png)

# PoolMonitor

在 iPhone、iPad 和浏览器里查看自托管 [CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI) 的剩余额度、活跃账号和请求费用。主屏和锁屏支持 WidgetKit 小组件。仓库包括 **SwiftUI 客户端、WidgetKit 扩展、Python 监控服务与网页控制台**。

**v4.6.0 · Build 30**　·　iOS / iPadOS 17+　·　Python 3.9+　·　[MIT](LICENSE)　·　[English](README.en.md)

**[下载未签名 IPA](https://github.com/ChinaMars521/PoolMonitor/releases/latest/download/PoolMonitor.ipa)**　·　[所有发行文件](https://github.com/ChinaMars521/PoolMonitor/releases/latest)　·　[签名安装](docs/installation.md)　·　**[服务器部署](Server/README.md)**　·　[图文操作手册](docs/guide.md)　·　[PDF](docs/PoolMonitor-Guide.pdf)

> [!IMPORTANT]
> IPA 需要用自己的 Apple 开发者签名安装。请保留小组件扩展，并为主应用和扩展配置相同的 App Group。没有 Mac 也可以先下载[离线交互演示](https://github.com/ChinaMars521/PoolMonitor/releases/latest/download/PoolMonitor-Demo.html)或使用自托管网页。

## 先选择使用方式

| 你的情况 | 从这里开始 |
| --- | --- |
| 只想看看效果 | [图文手册](docs/guide.md) · [五步排查动图](docs/assets/walkthrough.gif) · [合成样本](docs/examples/summary.json) |
| 已经下载 IPA | [校验 SHA-256、签名与安装](docs/installation.md) · [添加主屏和锁屏组件](docs/guide.md#widgets) |
| 已安装 CLIProxyAPI v8 | [准备上游](Server/README.md#upstream) → [Linux 配置](Server/README.md#linux) → [systemd](Server/README.md#systemd) 或 [Docker Compose](Server/README.md#docker) → [HTTPS 验收](Server/README.md#verify) |
| 已有兼容 `/app/*` 的管理代理 | 保留原服务，直接[连接现有地址](docs/guide.md#connect)。[查看功能区别](docs/guide.md#matrix) |
| 想修改源码 | [Xcode 工程](docs/development.md) · [接口约定](docs/api.md) · [构建与测试](scripts/README.md) · [变更记录](CHANGELOG.md) |

## 服务器负责什么

浏览器和 App 通过 HTTPS 连接 PoolMonitor。配套服务只监听本机回环地址，用单独的密钥访问同机 CLIProxyAPI v8 管理接口，将已有观测整理为额度、账号状态和模型列表。原有模型调用仍经过 CLIProxyAPI。正常查看摘要无需发起模型请求。

![PoolMonitor 网页。两个额度表盘、活跃账号、请求数和 Token 趋势](docs/assets/web-overview.png)

- **只读起步**　无需配置真实账号即可运行[本机演示](Server/README.md#demo)。真实连接默认隐藏邮箱，手机只需 PoolMonitor 应用密钥，上游管理密钥保留在服务器。
- **统计与费用**　按需开启本地 SQLite 统计，保留最多 90 天和最近 60 条请求明细。可配置模型单价，按输入、缓存和输出估算费用。
- **账号管理**　可单独开启单账号启停与刷新、本人官方 OAuth 授权、手机离线时的有限续期。需要重新登录或验证时仍由账号持有人完成。服务不发推送。
- **已有代理**　客户端保留路由、模型测速、插件、配置和内核管理界面。这些操作依赖原有完整管理代理。配套监控服务的支持范围见[接口表](docs/api.md#gateway)。

> [!WARNING]
> 已有用量统计服务时，请保留 `PM_USAGE=off`。上游的队列读取会移除记录，开启第二个消费者会让双方漏记。[开启前先看这里](Server/README.md#usage)。

[网页五个页面怎么用](docs/guide.md#web) · [配置项](Server/README.md#settings) · [自动续期条件](Server/README.md#recovery) · [备份与回滚](Server/README.md#maintenance) · [故障排查](Server/README.md#troubleshooting)

## 第一次打开 App

1. **体验示例**　进入 **控制台 → 系统 → 查看离线示例**。四个示例账号随包提供，无需联网。点顶部横幅可以返回设置。
2. **连接自己的服务**　在 **控制台 → 系统 → 服务器连接** 填入自己的 HTTPS 基础地址，例如 `https://pool.example.com`，省略 `/v1` 和 `/app/summary`。配套服务在 **管理密钥** 一栏填 `app.key` 的内容。点 **保存并测试**。
3. **核对状态**　回到 **总览** 下拉刷新，核对更新时间、健康账号数和额度。使用配套服务时，**控制台 → 系统 → 服务端状态** 可查看服务能力并打开网页。

| 界面 | 可以做什么 |
| --- | --- |
| [总览](docs/guide.md#quota) | 切换平台、展开 5 小时与每周额度，查哪个账号先回补 |
| [账号](docs/guide.md#accounts) | 搜索、分组、筛选异常或停用、按额度或到期时间排序、切换列表与卡片、查看模型与授权 |
| [用量](docs/guide.md#usage) | 切换四个周期，核对缓存、费用和排行。可只分享汇总，详细导出有单独的隐私提示 |
| [请求明细](docs/guide.md#requests) | 搜索模型或账号，筛选失败请求，查看时间、Token 和请求 ID |
| [路由](docs/guide.md#routing) | 配套服务显示各平台健康数。完整代理还支持上游渠道、调度、模型测速和插件 |
| [控制台](docs/guide.md#console) | 查看服务事件、连接、外观和组件。代理支持时可编辑配置 |
| [展开与分栏](docs/guide.md#duo) | 宽屏从左侧滑出菜单，收起后使用内容区。窄窗口与折痕分隔时切换布局 |

## 跟着做一次请求排查

![进入用量的请求明细，搜索 harbor，点仅失败后查找 demo-172](docs/assets/walkthrough.gif)

在 **用量 → 请求明细** 搜索 `harbor`，3 条记录会缩小到 2 条。点 **仅失败**，打开剩下的 `sample-pro` 请求，核对 ID `demo-172`。同一账号后来又有成功记录，因此仍会出现在近期活跃列表。

[分步静态图](docs/guide.md#requests) · [下载 HTML 练习](https://github.com/ChinaMars521/PoolMonitor/releases/latest/download/PoolMonitor-Demo.html) · [查看演示源码](docs/demo.html)

## 主屏与锁屏

![Codex 双刻度表盘。中号、小号、锁屏及大号示例](docs/assets/widgets.png)

组件优先展示近 10 分钟有成功记录的健康 Codex 账号。小号突出最近活跃的一个，中号最多两个，大号最多四行。活跃表示近期成功过，无法据此判断当前是否还有请求在执行。实际刷新由 WidgetKit 调度。

[添加小组件](docs/guide.md#widgets) · [签名与共享组排查](docs/installation.md#update) · [查看宽屏界面](docs/guide.md#duo)

## 关于本项目

演示素材使用虚构账号、域名、费用和请求。iOS 截图来自离线渲染，部分画面为局部展示。网页截图来自本机演示。iPhone Duo 的折叠与展开效果使用模拟窗口检查，实际效果取决于设备和系统。

开源版本不内置私人服务器、账号、签名资料或第三方商店流程。使用时请仅管理本人或已获授权的服务与账号。提交问题请先阅读[安全说明](SECURITY.md)，使用合成数据复现。

项目以 [MIT](LICENSE) 许可独立维护，与上游 CLIProxyAPI 及各服务商没有隶属关系。
