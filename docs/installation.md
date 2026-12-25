# 下载、签名和安装

[返回首页](../README.md) · [v4.6.0 发行页](https://github.com/ChinaMars521/PoolMonitor/releases/tag/v4.6.0) · [操作手册](guide.md) · [服务器部署](../Server/README.md) · [开发环境](development.md#build)

**4.6.0（Build 30）** 面向 iOS / iPadOS 17.0 及以上的 arm64 设备。发行包是**未签名 IPA**，包含 PoolMonitor 主应用、WidgetKit 扩展和合成样本。它没有证书、描述文件或预设服务器。浏览器下载后无法直接安装。

| 现在想做什么 | 选择 |
| --- | --- |
| 看看界面和操作 | 下载 [PDF 手册](PoolMonitor-Guide.pdf) 或 [HTML 离线演示](https://github.com/ChinaMars521/PoolMonitor/releases/download/v4.6.0/PoolMonitor-Demo.html) 后本地打开 |
| 在 Mac 上试用 | 用 Xcode 运行 iOS 模拟器，进入 **控制台 → 系统 → 查看离线示例** |
| 在自己的手机上使用 | 优先用 Xcode 从源码签名，也可下载 IPA 用自己的有效证书和描述文件签名 |
| 在浏览器里看实时状态 | 按[服务器部署](../Server/README.md)运行配套服务，打开同一域名的根路径 |

<a name="download"></a>
## 1　下载并检查文件

从同一版本的 Assets 下载 [PoolMonitor.ipa](https://github.com/ChinaMars521/PoolMonitor/releases/download/v4.6.0/PoolMonitor.ipa) 和 [SHA256SUMS.txt](https://github.com/ChinaMars521/PoolMonitor/releases/download/v4.6.0/SHA256SUMS.txt)。校验文件还包含该版本 PDF 和 HTML 演示的摘要。终端进入下载目录，按操作系统选择一组命令。请在**重新签名之前**验证，签名后的文件摘要会改变。

**macOS**

```sh
grep '  PoolMonitor.ipa$' SHA256SUMS.txt | shasum -a 256 -c -
```

**Linux**

```sh
grep '  PoolMonitor.ipa$' SHA256SUMS.txt | sha256sum -c -
```

**Windows PowerShell**

```powershell
$line = Get-Content .\SHA256SUMS.txt | Where-Object { $_ -match '^[a-fA-F0-9]{64}  PoolMonitor\.ipa$' }
if (@($line).Count -ne 1) { throw 'Missing or duplicate IPA checksum' }
$expected = ($line -split '\s+')[0]
if ((Get-FileHash .\PoolMonitor.ipa -Algorithm SHA256).Hash -ne $expected) { throw 'Checksum mismatch' }
Write-Output 'PoolMonitor.ipa OK'
```

核对发行来源和版本。结果不匹配请停止安装并重新从项目发行页下载。校验值能发现传输损坏，不代替签名和代码审查。已有本版源码时还可以运行 `python3 -B scripts/verify-ipa.py /path/to/PoolMonitor.ipa`，检查内部文件、架构、Widget、示例和未签名状态。

<a name="xcode"></a>
## 2　推荐方式，用 Xcode 签名

1. 在 Mac 安装支持目标设备系统的 Xcode 和对应 SDK，打开 **Settings → Accounts** 登录自己的 Apple 开发者账号。先确认团队具备 App Groups 能力。
2. 下载对应版本的源码，在根目录打开工程。只预览时可以先选模拟器，无需个人配置。

```sh
git clone --branch v4.6.0 --depth 1 https://github.com/ChinaMars521/PoolMonitor.git
cd PoolMonitor
open PoolMonitor.xcodeproj
```

3. 在项目 **Build Settings** 搜索 `POOLMONITOR_APP_ID`，将 Debug 和 Release 都改成自己能注册的唯一 ID。主应用和扩展已经引用该设置。不要把主应用 ID 以 `.widget` 结尾。
4. 分别打开 **PoolMonitor** 与 **PoolMonitorWidget** 的 **Signing & Capabilities**。选择同一 Team，启用自动签名或分别选匹配的描述文件。为两个目标登记并选中同一个 **App Groups** 分组，确保该分组也在两个 App ID 对应的描述文件中生效。
5. 连接设备并信任这台 Mac。按系统要求开启开发者模式，选择主应用方案与设备，按 **⌘R**。在组织分发场景，使用团队允许的 Archive 和导出方式。
6. 先打开主应用，在 **控制台 → 系统** 查看离线示例。总览应看到 4 个健康账号。再配置[真实连接](guide.md#connect)，最后[添加组件](guide.md#widgets)。首次安装后可能要先解锁并启动主应用一次。

| 字段 | 发行包的占位标识 | 若主应用使用 `org.example.myquota` |
| --- | --- | --- |
| 主应用 Bundle ID | `com.example.poolmonitor` | `org.example.myquota` |
| 扩展 Bundle ID | `com.example.poolmonitor.widget` | `org.example.myquota.widget` |
| 两个目标的 App Group | `group.com.example.poolmonitor` | `group.org.example.myquota` |
| 主应用后台任务 ID | `com.example.poolmonitor.refresh` | `org.example.myquota.refresh` |

右侧仅演示派生规则，请使用实际可注册的 ID。访问组由运行时 Bundle ID 推导。主应用和扩展通过同一分组共享连接与数值缓存，缺少分组权限时，主应用能打开也可能无法同步组件。

<a name="resign"></a>
## 3　已有 IPA 时重新签名

使用支持 **App Extension 和 App Groups** 的可信本地签名工具，准备自己的有效证书、主应用描述文件和扩展描述文件。遵守 Apple 的设备注册及分发限制。不要向陌生网站上传私钥、证书口令或开发者登录信息。

1. 核对 `Payload/PoolMonitor.app` 和其中的 `PlugIns/PoolMonitorWidget.appex` 都在包内。保留扩展、图标、离线样本和 App Intents 元数据。
2. 按上表映射两个 Bundle ID、同一 App Group 和 `BGTaskSchedulerPermittedIdentifiers`。两个目标的应用标识、团队、共享组及签名权限要与各自的描述文件一致。
3. 先签扩展，再签主应用。若工具只能修改主应用或会移除扩展，请改用 Xcode。使用团队允许的安装渠道将签名后的 IPA 装到已授权设备。
4. 打开主应用，检查离线示例与小组件。随后再保存真实连接。发行包验证脚本只用于未签名原件，无法验证个人签名。

<a name="update"></a>
## 4　升级和常见问题

- **升级**　保留此前使用的团队、两个 ID 与分组。重新下载、校验、签名后覆盖安装。更改 ID 可能安装成第二个应用，原钥匙串和组件配置可能无法复用。更新 App 不会升级或重启服务器。
- **已有私有版本**　需要独立试用时用不同的 Bundle ID 和共享组，避免覆盖原安装。公开版本的操作范围见[功能对照表](guide.md#matrix)。不要将生产密钥或签名配置写回仓库。
- **提示完整性或签名错误**　检查描述文件有效期、设备是否已登记、系统最低版本、扩展签名、团队和应用标识。过期需要用有效资料重新签名。
- **组件搜索不到**　确认签名后仍保留扩展并已打开主应用。检查系统版本、扩展嵌入和团队权限。
- **组件有框但读不到数据**　核对两个目标共享组和实际签名权限。解锁、打开主应用、检查更新时间，再点 **控制台 → 系统 → 立即刷新**。WidgetKit 决定实际刷新时间。
- **只需要移除连接**　点 **恢复默认**，并在服务端撤销不再使用的访问密钥。删除 App 不能代替密钥轮换。

[构建脚本与回归检查](../scripts/README.md) · [安全说明](../SECURITY.md)
