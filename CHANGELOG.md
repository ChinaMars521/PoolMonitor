# 版本记录

## [4.6.0 · Build 30](https://github.com/ChinaMars521/PoolMonitor/releases/tag/v4.6.0)

### iPhone、iPad 和小组件

- 新增配套服务状态卡，查看数据来源、平台健康、账号权限、采集时间、费用估算与续期结果。支持从 App 打开同一服务的网页。
- 保留现有兼容代理的路由、测速、插件、YAML 和内核管理界面。配套服务仅展示支持的监控数据。未开启采集、没有观测和未计价的情况分别显示。
- 在授权范围内启停单个账号、刷新仍有效的授权，或通过服务商官方页面重新授权。默认分享四个周期的用量汇总，详细 JSON 另行确认。
- 主屏小组件优先展示近期活跃的健康 Codex 账号，支持锁屏、宽屏侧栏、分栏和窗口变化时保留筛选。

### 网页和服务器

- 新增同源网页，包括总览、账号、用量、请求、服务五个页面。支持桌面和手机、浅色与深色、失败筛选及明细。
- 新增 Python 标准库服务，支持独立演示和同机 CLIProxyAPI v8。默认只读，隐藏邮箱，应用密钥和上游管理密钥分离。
- 可选 SQLite 统计、模型价格表、账号操作、交互式官方授权和有限续期检查。新增 systemd、Docker Compose 与 Caddy 部署示例。
- 新增 `--init-key`、`--check`、`--probe` 命令，提供 Python 与 Swift 联调、HTTP 鉴权和未签名 IPA 校验脚本。

### 下载与迁移

- [发行页](https://github.com/ChinaMars521/PoolMonitor/releases/tag/v4.6.0)提供未签名 IPA、SHA-256 校验值、16 页 PDF 和离线 HTML。详见[签名说明](docs/installation.md)和[图文操作](docs/guide.md)。
- 已有完整管理代理可继续使用原连接，不必迁移。已有用量消费者请保持 `PM_USAGE=off`。新服务不能与旧续期检查同时管理同一批账号。详见[服务部署](Server/README.md)和[能力对照](docs/guide.md#matrix)。
- 开源版不包含个人配置、商店订单、第三方凭据提取或自动输入账号密码与二次验证的流程。服务端的可选续期仅针对仍有有效授权的会话。
