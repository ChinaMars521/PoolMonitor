# 构建与接口说明

[返回首页](../README.md) · [图文操作手册](guide.md) · [签名安装](installation.md) · [服务端部署](../Server/README.md) · [完整接口](api.md) · [演示数据](examples/summary.json)

本文对应 PoolMonitor 4.6.0（Build 30）。以下命令均在仓库根目录运行。工程使用系统框架，无需下载第三方 Swift 依赖、创建本地密钥文件或填写任何线上配置。

## 先了解依赖关系

| 部分 | 职责 | 需要准备的内容 |
| --- | --- | --- |
| PoolMonitor | iPhone 主应用，显示额度、用量、账号、路由与控制台 | Xcode、iOS SDK，真机还需要签名 |
| PoolMonitorWidget | 读取共享摘要并向系统提交刷新时间线 | 与主应用一致的签名团队和 App Group |
| 配套监控服务与网页 | 提供 `/app/summary`、状态、事件、账号详情与可选操作 | Python 3.9+ 标准库，真实模式需要同机 v8 |
| 既有完整管理代理 | 按需提供路由、测速、插件、配置、内核维护等接口 | 由管理员提供的受信任服务 |
| CLIProxyAPI | 提供模型路由、凭证管理和原生续期 | 使用与管理代理匹配的版本 |
| 服务端续期模块 | 检查仍可续期的 OAuth 会话 | 可选，配置 `PM_RECOVERY=1` |

**依赖边界**　[Server](../Server/README.md) 可独立提供 App 监控所需的摘要及浏览器界面。已使用完整代理时可继续连接它。直接部署上游 CLIProxyAPI 不会自动提供 `/app/*` 接口。没有管理代理时，仍可查看离线示例、渲染预览和运行本地回归测试。

<a name="build"></a>
## 运行 iOS 客户端

1. 在 Mac 上选择完整的 Xcode，并安装可用的 iOS SDK。主应用和 Widget 扩展声明的最低部署版本均为 iOS 17.0。可用 `xcodebuild -version` 和 `xcrun --sdk iphoneos --show-sdk-version` 确认工具链。
2. 用 `open PoolMonitor.xcodeproj` 打开工程。选择 **PoolMonitor** 方案和一个已安装的 iOS 模拟器，按 **⌘R**。首次启动进入 **控制台 → 系统**，点 **查看离线示例** 即可体验。应用会把合成数据的请求和重置时间平移到当前时间，方便验证小组件的活跃排序。
3. 在真机安装时，先选中工程的 **Build Settings**，将自定义设置 `POOLMONITOR_APP_ID` 的 Debug 和 Release 值改为自己可注册的唯一标识。在 **Signing & Capabilities** 为主应用和扩展选择自己的团队，并为两个 App ID 启用相同的 App Group。下表是工程默认的占位值。

| 位置 | 默认示例 | 取值规则 |
| --- | --- | --- |
| 主应用 Bundle Identifier | `com.example.poolmonitor` | `$(POOLMONITOR_APP_ID)` |
| 扩展 Bundle Identifier | `com.example.poolmonitor.widget` | `$(POOLMONITOR_APP_ID).widget` |
| 两个目标的 App Group | `group.com.example.poolmonitor` | `group.$(POOLMONITOR_APP_ID)` |
| 后台刷新任务 | `com.example.poolmonitor.refresh` | 主应用 Bundle ID 加 `.refresh` |

共享容器可用时，两个目标使用同一 App Group 访问钥匙串中的连接信息、共享偏好和汇总缓存。没有共享容器时各自使用本地存储，小组件可能读不到主应用的连接。请检查两个目标的签名权限、实际生成的标识与配置描述文件是否一致。

4. 选中主应用方案和目标设备，运行后按[连接步骤](guide.md#connect)填写配置。模拟器中的本机网络与真机不同，真机上的 `localhost` 指向手机自身。
5. 使用发行构建前，在已签名的设备上检查首次配置、前后台切换、共享摘要和锁屏小组件。未签名 IPA 需要匹配的应用与扩展签名。

**可选目标**　`bash scripts/package-mac.sh` 可生成本机临时签名的 Mac Catalyst 版本，适合离线预览。`bash scripts/package-iphone-duo.sh` 需要 iOS 27.1 或更新的链接 SDK。两者的限制和输出路径见[脚本说明](../scripts/README.md)。折痕和侧栏模拟测试无法代替真机验收。

<a name="api"></a>
## 管理代理的最小读取接口

App 使用基础地址拼接下面的路径，以 `Authorization: Bearer <应用密钥>` 认证。配套服务使用 `app.key`，上游 v8 的管理密钥仅供服务器读取。基础地址如 `https://pool.example.com`，允许路径前缀。请使用最终的 HTTPS 地址，移除查询参数、片段、用户名和密码。客户端禁止管理接口重定向，建议将管理入口限制在内网、VPN 或有独立访问控制的网关之后。

| 请求 | 用途 |
| --- | --- |
| `GET /app/summary` | 获取可缓存的摘要，供用量页和小组件常规刷新使用 |
| `GET /app/summary?fresh=1` | 请求最新摘要，供连接测试、主应用刷新及小组件手动刷新使用 |

成功响应为 JSON 对象。可以先打开[合成样本](examples/summary.json)，再对照 [AppSummary 与 PoolAPI](../Shared/Models.swift) 的定义。服务端应对未授权请求返回 401 或 403。实现只读服务时，写入接口应明确拒绝访问，避免返回虚假的成功状态。

| 字段 | 含义和单位 |
| --- | --- |
| `updatedAt` | 摘要生成时刻，Unix 时间戳，单位为秒 |
| `pool` | 健康数、总数及可选的 `session` 和 `weekly` 窗口。`remainingPercent` 用 0 到 100 表示 |
| `monitor` | 配套服务提供的状态与功能开关。既有完整代理可不返回，见[接口对照表](api.md) |
| `providerPools` | 可选的多平台额度分组 |
| `accounts` | 账号数组。`disabled` 与 `healthy` 分别表示停用状态和健康状态 |
| `tokens` | `today`、`week`、`month`、`allTime` 四个周期，以及 `byModel`、`byAccount` 两个数组 |
| `tokens.recentRequests` | 可选的最近请求数组，`tsMs` 单位为毫秒，`failed` 标明失败状态 |
| `server` | 可选的服务端运行信息。样本里 `apiKeys` 为空数组，禁止用真实导出替换公开样本 |

账号详情、日志、配置、模型测试和更新等功能需要相应的管理端扩展接口。`PoolAPI` 里每个方法都包含 HTTP 方法、路径、请求体和解码类型。请按需开放，写入操作在服务端单独授权。离线示例只从包内读取 `summary.json`，会拦截所有管理网络请求。

**刷新时机**　应用处于前台时，每轮结束后约 30 秒再次刷新。小组件成功获取数据后申请约 5 分钟后的下一次刷新，失败后优先显示缓存并申请约 3 分钟后重试。具体执行由系统决定。服务端续期模块独立运行，不受手机是否开启影响。

## 离线验证

使用合成账号和固定快照时间。以下检查只在本机读取样本，验证实际 Swift 模型解码、用量合计、请求筛选和活跃账号过期逻辑。

```sh
mkdir -p build/DocsQA
xcrun swiftc -parse-as-library \
  Shared/Models.swift Shared/GreenBarView.swift \
  PoolMonitorWidget/WidgetAccountActivity.swift \
  docs/examples/CheckSummary.swift -o build/DocsQA/check-summary
build/DocsQA/check-summary
```

预期结果为 4 个账号，3 条请求筛选到 2 条，再缩小到 1 条失败请求 `demo-172`。以 `updatedAt` 为基准有 2 个活跃账号，过了 601 秒后活跃数变为 0。检查还会验证示例的时间平移、HTTPS 校验、离线请求拦截以及分享和缓存的字段范围。

完整工程还提供以下回归检查。SwiftUI 窗口测试需要可用的 macOS 图形会话。

```sh
bash scripts/test-pool-layout.sh
bash scripts/test-pool-menu.sh
bash scripts/test-pool-navigation.sh
bash scripts/test-widget-activity.sh
bash scripts/test-server-contract.sh
python3 -B -m unittest discover -s Tests -p 'test_*.py'
```

使用 `bash scripts/render-pool-previews.sh` 和 `bash scripts/render-widget-previews.sh` 可以生成其他示例尺寸。文档使用的请求筛选画面另外加入了一条模拟失败记录。重新制作演示时，请始终用虚构数据。

<a name="publish"></a>
## 隐私与公开发布检查

### 发布文档

- 保留 `README.md` 和 `docs/` 的相对位置，图片和动图都使用仓库内相对路径。不要单独复制 Markdown 然后丢掉 `docs/assets/`。
- 上传前检查截图、时间线、样本 JSON 和 PDF 属性。公开问题反馈请使用虚构账号名、域名和请求 ID。
- GitHub 会直接展示 README 内的 PNG 和 GIF。手机上可以点开原图，也可下载 [PDF 手册](PoolMonitor-Guide.pdf)。[交互演示](demo.html)是独立 HTML 文件，下载后用浏览器打开，无需服务器。

### 发布源码

- [ ] 将本项目与工作区的其他项目分开。逐一核对拟发布文件、提交历史、标签和发行附件。新加的 `.gitignore` 只能影响尚未被跟踪的文件。
- [ ] 保持工程无内置连接。排除导出凭证、签名资料、原始配置、私有代理文件、历史构建和 IPA。提交前将本机签名团队与 Bundle ID 的改动还原成占位设置。
- [ ] 检查视图、网络请求、回退地址、示例注释和链接中的固定 IP、私有域名及非 HTTPS 地址。需要部署者填写的值改为配置项，删除不适合公开的服务入口。
- [ ] 主应用和扩展保留系统的网络安全限制。确认连接信息只存于钥匙串，共享偏好只保留界面偏好、示例开关和汇总数字。检查小组件画面及导出内容，详见[安全说明](../SECURITY.md)。
- [ ] 核对图标、依赖和引用项目的授权与署名要求。分发本项目时请包含 [MIT 许可证](../LICENSE)。
- [ ] 在干净目录中用空配置重新构建，按上文运行离线检查，再用专门的测试实例验证管理接口。确认发布包中没有本机配置与过往构建。
- [ ] 若曾泄露密钥，先撤销或轮换，再清理代码、历史和已发布的附件。GitHub 的[敏感数据移除说明](https://docs.github.com/zh/authentication/keeping-your-account-and-data-secure/removing-sensitive-data-from-a-repository)可供参考。

[返回图文操作手册](guide.md) · [返回项目首页](../README.md)
