# 本地构建与测试

在仓库根目录执行。Swift 检查使用完整的 Xcode 和 macOS SDK。导航、菜单与预览脚本还需要可用的 macOS 图形会话。所有测试均可使用合成数据离线运行，服务器集成测试另见[续期模块](../Server/README.md)。

## 从最小检查开始

```sh
bash scripts/test-summary.sh
bash scripts/test-widget-activity.sh
bash scripts/test-pool-layout.sh
bash scripts/test-server-contract.sh
python3 -B -m unittest discover -s Tests -p 'test_*.py'
```

第一项检查实际 Swift 模型能否解码示例，验证只读演示、管理地址校验和默认分享范围。后面依次覆盖活跃账号排序、窗口布局、Python 与 Swift 的响应兼容性，以及服务端鉴权、额度投影、SQLite 统计和可选续期。服务端测试仅依赖 Python 标准库，HTTP 用例只监听本机随机端口。

启动网页、验证本机 `--check` 与 `--probe`、校验 Caddy 和 Compose 请参照[服务器部署](../Server/README.md)。已有旧版管理代理的专项测试见[旧服务续期说明](../Server/RECOVERY.md)。

## 检查交互与预览

```sh
bash scripts/test-pool-menu.sh
bash scripts/test-pool-navigation.sh
bash scripts/render-pool-previews.sh
bash scripts/render-widget-previews.sh
```

菜单检查使用不可见的本地测试窗口。导航检查使用独立的 Mac Catalyst 测试宿主，覆盖侧栏收合、保留搜索条件和连续窗口缩放。生成的截图保存在 `build/` 内。后三个脚本也接受一个输出目录参数。

## 编译主应用和小组件

日常调试可按[工程配置](../docs/development.md#build)在 Xcode 中运行。以下命令仅检查 iOS 设备目标能否编译，不需要个人开发者团队，不会安装应用。

```sh
xcodebuild -quiet -project PoolMonitor.xcodeproj -target PoolMonitor \
  -configuration Release -sdk iphoneos ARCHS=arm64 \
  "CONFIGURATION_BUILD_DIR=$PWD/build/products" \
  "OBJROOT=$PWD/build/objects" "SYMROOT=$PWD/build/products" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO build
```

- `bash scripts/package-mac.sh build/MacPreview` 在临时副本中打开 Catalyst 支持，生成 `build/MacPreview/PoolMonitor.app`。请使用空目录。本机临时签名适合体验离线示例，无法验证真机的钥匙串与 App Group。
- `bash scripts/package-ios.sh` 用当前 Xcode 的设备 SDK 构建常规未签名 IPA。需要 Xcode、Python 3 和 macOS 自带的归档工具。请使用干净源码目录和默认占位标识。
- `bash scripts/package-iphone-duo.sh` 要求 iOS 27.1 或更新的设备链接 SDK，内部调用 `package-ios.sh --duo`。默认使用 Xcode 的 SDK，可用 `DUO_LINK_SDK` 指定本机已有的有效设备 SDK 路径。脚本会校验两个二进制实际链接的 SDK 和最低版本。
- 两种方式都生成 `dist/PoolMonitor.ipa`，已有同名文件请先另存。打包流程会去掉调试符号并调用 `python3 -B scripts/verify-ipa.py` 检查未签名归档、arm64、扩展元数据、公开样本和敏感路径。输出校验摘要后仍须按[安装说明](../docs/installation.md)用自己的团队签名。

请勿提交 `build/`、`dist/`、个人签名配置或包含真实数据的截图。
