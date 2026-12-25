# 服务器部署与运维

[项目首页](../README.md) · [界面与操作](../docs/guide.md#web) · [接口对照](../docs/api.md) · [安全说明](../SECURITY.md) · [已有额度服务的续期模块](RECOVERY.md)

**PoolMonitor 4.6.0** 随仓库提供 Python 监控服务和内置网页。仅查看示例不需要 CLIProxyAPI。接入真实账号时，请在运行 [CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI) v8 管理接口的同一台主机上部署。

[职责](#roles) · [本机演示](#demo) · [准备上游](#upstream) · [Linux 配置](#linux) · [systemd](#systemd) · [Docker](#docker) · [HTTPS](#https) · [验收](#verify) · [开关](#settings) · [用量](#usage) · [续期](#recovery) · [备份与升级](#maintenance) · [故障排查](#troubleshooting)

<a name="roles"></a>
## 1　先看服务器做了什么

```text
iPhone / iPad / WidgetKit / 浏览器
     │  HTTPS 443，PoolMonitor 应用密钥
     ▼
  Caddy 或现有 HTTPS 入口             只转发网页、/health 与 /app/*
     │  127.0.0.1:8318
     ▼
  PoolMonitor                        摘要、账号投影、网页、进程事件
     ├─ 可选 SQLite 用量统计          /var/lib/poolmonitor/usage.sqlite3
     ├─ 可选续期检查                  /var/lib/poolmonitor/recovery/state.json
     │  127.0.0.1:8317，独立的 CPA 管理密钥
     ▼
  CLIProxyAPI /v8/management          凭证、模型、调度和原生 OAuth 续期
```

| 你看到的功能 | 服务器实际做的事 | 默认状态 |
| --- | --- | --- |
| 总览、组件、账号 | 读取 v8 凭证状态和已有的额度观测。按平台汇总健康数，转换为 App 所需的 JSON | 开启，只读 |
| 账号详情 | 通过不透明账号 ID 查找唯一条目，按需查询可用模型。不会把原始凭证文件下发给手机 | 开启，只读 |
| 网页与服务状态 | 提供同源网页、功能开关和最近 250 条本进程事件。退出网页后清空当前页面的数据 | 开启，数据需要密钥 |
| 请求与费用 | 从上游独占消费用量队列，在本地按账号和模型聚合，按可选价格表估算美元费用 | 关闭 |
| 单账号操作 | 将明确选择的启停、可续期会话的刷新请求交给 CPA | 关闭 |
| 官方授权 | 用户主动在 App 发起，在服务商官方页面完成验证，由 CPA 确认结果 | 关闭 |
| 手机离线时续期 | 检查已由内核接管的可恢复 OAuth 会话，记录重试次数与冷却 | 关闭 |

**不会改动已有部署。** 只安装 App 或启动默认演示不会写入 CLIProxyAPI。监控服务不转发模型请求，读取摘要不会调用模型。它不提供原始 YAML、路由修改、插件安装、内核更新、账号删除或推送。已在使用完整管理代理的用户可以继续让 App 直接连接原有的 HTTPS 地址，保留该代理支持的功能。切换到新的监控服务前先看[功能对照表](../docs/guide.md#matrix)。

> [!WARNING]
> **已有用量服务时保持 `PM_USAGE=off`。** 上游 `GET /v8/management/observability/usage/queue` 会取走并移除事件。两个消费者会分掉记录。也请勿用 curl 请求该队列来验证连通性。默认只读部署无需开启它。

<a name="demo"></a>
## 2　先在本机试用，不连接真实账号

需要 macOS 或 Linux、Python 3.9+（建议使用仍受支持的 3.11+）及标准库 `sqlite3`。无需 pip、Node.js、Redis 或外部数据库。以下命令从仓库根目录运行。

```sh
git clone --branch v4.6.0 --depth 1 https://github.com/ChinaMars521/PoolMonitor.git
cd PoolMonitor
python3 -c 'import sys, sqlite3; print(sys.version.split()[0], sqlite3.sqlite_version)'
umask 077
mkdir -p "$HOME/.config/poolmonitor-demo"
export PM_MODE=demo
export PM_APP_KEY_FILE="$HOME/.config/poolmonitor-demo/app.key"
python3 -B Server/poolmonitor.py --init-key "$PM_APP_KEY_FILE"
python3 -B Server/poolmonitor.py --check
python3 -B Server/poolmonitor.py
```

`--init-key` 生成 32 个随机字节，存成 64 位十六进制字符串，文件权限 `0600`，同名文件存在时拒绝覆盖。第二次启动可跳过生成步骤。保持前台进程运行，另开终端，进入同一仓库目录。

```sh
export PM_APP_KEY_FILE="$HOME/.config/poolmonitor-demo/app.key"
python3 -B Server/poolmonitor.py --probe
```

预期包含 `health=200, anonymous=401, mode=demo, accounts=4`。在同一台电脑用浏览器访问 `http://127.0.0.1:8318/`。将上述文件内容通过本地密码管理器或受控剪贴板填入 **PoolMonitor 访问密钥**。在 macOS 可用 `pbcopy < "$PM_APP_KEY_FILE"`，粘贴后清空剪贴板。不要把密钥放进链接、命令参数、聊天或截图。

点 **请求 → 搜索 harbor → 仅失败 → sample-pro**，详情应显示 `demo-172`。此时的账号、额度和费用均为虚构数据。用 **退出** 清空页面，在服务终端按 Ctrl+C 停止。远程主机上的临时预览可以通过 `ssh -N -L 18318:127.0.0.1:8318 user@your-host` 建立隧道，再在本机访问 `http://127.0.0.1:18318/`。请替换登录名和主机。真机 App 需[可信 HTTPS](#https)。

![网页总览。示例中四个健康账号、两个近期活跃账号和两组额度](../docs/assets/web-overview.png)

<a name="upstream"></a>
## 3　接入真实数据前准备 CLIProxyAPI

已有服务可跳到下一节核对密钥。新建环境时先按[上游发布说明](https://github.com/router-for-me/CLIProxyAPI/releases)安装支持 v8 管理 API 的版本，使用独立系统用户和私有配置目录。根据该版本的 [配置样本](https://github.com/router-for-me/CLIProxyAPI/blob/8dbe34fb595ef135f4b025807eb35d9c857e0dba/config.example.yaml) 设置管理入口，在上游完成本人或获授权账号的正常登录。PoolMonitor 不包含 CLIProxyAPI 可执行文件。

下方为 v8 格式的**字段示意**。请合并入原有层级，保留其他配置。空的 `secret-key` 会关闭管理 API。首次运行前在安全编辑器中设置独立的随机值，保留原值供 `cpa.key` 使用。CPA 可能在启动后将配置中的值替换为散列，不能拿散列作访问密钥。

```yaml
config-version: 8
server:
  host: "127.0.0.1"
  port: 8317
management:
  allow-remote: false
  secret-key: ""  # 部署时填入独立的随机管理密钥
```

- **已有对外模型服务**请保留其正常监听方式和路由，先确认本机回环地址可达，限制外部访问管理端口与路径。不要用上述片段覆盖原配置。
- 同机、相同网络命名空间下访问 `http://127.0.0.1:8317`。上游在容器内时，宿主端口可达并不保证容器内将请求认作本机。优先同机回环部署，保持管理接口隔离。
- v8 至少需要 `GET /credentials` 返回 `files` 数组。账号详情还用到 `GET /credentials/models`。配置里的静态 API 渠道可能有可用模型，但未出现在 `files` 中，此时账号数可以为零。只提供 `/v0/management` 的老版本需要先解决兼容性。参考[上游管理接口](https://github.com/router-for-me/CLIProxyAPI/blob/8dbe34fb595ef135f4b025807eb35d9c857e0dba/docs/management-api-v8.md)。
- **两把密钥分别保管**。`app.key` 只给可信 App 与网页使用。`cpa.key` 保存上游管理密钥原值，只留在服务器。普通模型 API Key 不用于这两个入口。服务启动时会拒绝两把密钥相同的配置。所有持有同一应用密钥的人共享该实例开启的权限。

<a name="linux"></a>
## 4　准备 Linux 主机和密钥

以下命令用于**首次安装**，以 Debian / Ubuntu、普通管理员账号和 `sudo` 为例。已安装的服务请看[升级](#maintenance)。先确保仓库是干净的发行版本，使用 `git describe --tags --exact-match` 核对 `v4.6.0`。不要使用带有运行数据、私有配置的工作副本进行镜像构建。

```sh
sudo apt-get update
sudo apt-get install -y python3 git curl ca-certificates
python3 -c 'import sys,sqlite3; assert sys.version_info >= (3,9)'
getent passwd poolmonitor >/dev/null || sudo useradd --system --user-group \
  --home-dir /var/lib/poolmonitor --no-create-home --shell /usr/sbin/nologin poolmonitor

sudo install -d -o root -g poolmonitor -m 0750 /etc/poolmonitor
sudo install -d -o poolmonitor -g poolmonitor -m 0700 /var/lib/poolmonitor
sudo test -e /etc/poolmonitor/server.env || sudo install -o root -g poolmonitor -m 0640 \
  Server/deploy/server.env.example /etc/poolmonitor/server.env
sudo python3 -B Server/poolmonitor.py --init-key /etc/poolmonitor/app.key
sudo chown poolmonitor:poolmonitor /etc/poolmonitor/app.key
sudo chmod 0400 /etc/poolmonitor/app.key
```

此时可先保留 `PM_MODE=demo` 验证启动和 HTTPS。演示模式无需 `cpa.key`。应用密钥请通过受控的密码管理器分发给获授权人员。在私人管理终端查看或导入该文件时关闭屏幕共享与命令录制，禁止用明文 URL 传递。

**接入 v8** 时通过终端隐藏输入原始管理密钥。下例仅新建文件，拒绝覆盖。需要交互式终端。不要把密钥写在命令行、Git 仓库、镜像或 `server.env` 中。

```sh
sudo python3 -B - <<'PY'
import getpass, os, pwd, warnings
from pathlib import Path
warnings.simplefilter("error", getpass.GetPassWarning)
key = getpass.getpass("CLIProxyAPI management key: ")
if not key or len(key) > 4095 or not all(33 <= ord(c) <= 126 for c in key):
    raise SystemExit("Expected a single printable ASCII key")
if key == Path("/etc/poolmonitor/app.key").read_text().strip():
    raise SystemExit("Use distinct keys")
owner = pwd.getpwnam("poolmonitor")
os.umask(0o077)
with Path("/etc/poolmonitor/cpa.key").open("x", encoding="ascii") as handle:
    handle.write(key + "\n")
    os.fchown(handle.fileno(), owner.pw_uid, owner.pw_gid)
    os.fchmod(handle.fileno(), 0o400)
PY
sudoedit /etc/poolmonitor/server.env
```

将 `PM_MODE=demo` 改为 `PM_MODE=cpa`，核对 `PM_CPA_URL=http://127.0.0.1:8317`。如果这一台已经有统计或续期服务，保持 `PM_USAGE=off` 和 `PM_RECOVERY=0`。默认不要更改其他开关。

<a name="systemd"></a>
## 5A　直接用 systemd 运行

**5A 和 5B 任选一个**，避免重复监听和重复消费。以下只安装本项目的运行文件，部署目录由 root 管理。无需修改上游服务的启动命令。

```sh
sudo install -d -m 0755 /opt/poolmonitor/Server/web /opt/poolmonitor/docs/examples
sudo install -m 0644 Server/poolmonitor.py Server/metrics.py Server/pool_recovery.py /opt/poolmonitor/Server/
sudo install -m 0644 Server/web/index.html Server/web/dashboard.js Server/web/dashboard.css /opt/poolmonitor/Server/web/
sudo install -m 0644 docs/examples/summary.json /opt/poolmonitor/docs/examples/
sudo install -m 0644 Server/deploy/poolmonitor.service /etc/systemd/system/poolmonitor.service
cd /opt/poolmonitor
sudo -u poolmonitor /usr/bin/python3 -B Server/poolmonitor.py --env-file /etc/poolmonitor/server.env --check
sudo systemd-analyze verify /etc/systemd/system/poolmonitor.service
sudo systemctl daemon-reload
sudo systemctl enable --now poolmonitor.service
sudo systemctl is-active poolmonitor.service
sudo -u poolmonitor /usr/bin/python3 -B Server/poolmonitor.py --env-file /etc/poolmonitor/server.env --probe
cd -
```

`--check` 只生成一次摘要，不启动监听、队列轮询或续期线程。启用队列时它可初始化本地数据库结构。检查失败先排查原因再启动。服务使用独立用户、只读系统目录和受限写入目录。改动 `server.env` 或密钥后执行 `sudo systemctl restart poolmonitor.service`。查看最近事件可用 `sudo journalctl -u poolmonitor.service -n 60 --no-pager`。

配置文件 [poolmonitor.service](deploy/poolmonitor.service) 默认调用 `/usr/bin/python3`。若实际路径不同，请同步修改服务单元，并在每次修改单元后执行 `daemon-reload`。

<a name="docker"></a>
## 5B　用 Docker Compose 运行

适用于安装了 Docker Engine 和 Compose v2 的 Linux 主机。先完成第 4 节，使用有权运行 Docker 且能读取 `server.env` 的管理员账号。下面通过 sudo 调用 Docker。请在仓库根目录执行，服务用户的 UID/GID 必须与文件属主匹配。

```sh
poolmonitor_compose() {
  sudo env PM_UID="$(id -u poolmonitor)" PM_GID="$(id -g poolmonitor)" \
    docker compose -f Server/deploy/compose.yaml "$@"
}
poolmonitor_compose config --quiet
poolmonitor_compose build --pull monitor
poolmonitor_compose run --rm -T --no-deps monitor --check </dev/null
poolmonitor_compose up -d monitor
poolmonitor_compose ps
poolmonitor_compose exec -T monitor python3 -B Server/poolmonitor.py --probe </dev/null
poolmonitor_compose logs --tail=60 monitor
```

- [Compose](deploy/compose.yaml) 在 Linux 使用宿主网络，直接连接宿主回环上的 CPA。仅监听 `127.0.0.1`，不要新增公网端口映射。在 macOS 上建议先按第 2 节直接运行 Python。
- [镜像](deploy/Dockerfile) 只复制运行所需的服务代码、静态页面与演示 JSON。容器以指定的非 root 用户运行，配置目录只读挂载，业务写入目录为 `/var/lib/poolmonitor`。根文件系统只读，不依赖 Docker Socket。镜像健康检查只验证进程存活。
- `PM_CONFIG_DIR` 和 `PM_DATA_DIR` 可用于更改宿主挂载路径。若改动，请在上面的函数中显式传给 `sudo env`，容器内的文件路径保持默认。自动分配 UID 的 rootless Docker 需先检查映射与文件权限。
- 每个新终端会话需重新定义上面的函数。更换密钥或修改 `server.env` 后运行 `poolmonitor_compose up -d --force-recreate monitor`。仅重启旧容器不会重新读取 Compose 环境文件。

<a name="https"></a>
## 6　通过 HTTPS 接入网页、iOS 和小组件

1. 准备设备能解析且证书可信的独立域名。优先限制到 VPN 或受信任网络。把公开 DNS 的 A / AAAA 指向正确入口，按证书签发方式配置网络。如果使用 Caddy 自动申请公网证书，通常需要 DNS 正确并允许签发所需的 80 / 443 端口。仅内网可用组织信任的证书或 DNS 验证。
2. 按 [Caddy 官方文档](https://caddyserver.com/docs/install) 安装 Caddy 2。把 [Caddyfile](deploy/Caddyfile) 内的 `pool.example.com` 换成实际域名。已有站点时只合并站点块，保留原有配置及备份。改过 `PM_PORT` 时同步修改 `reverse_proxy`。
3. 在 Caddy 所在主机执行校验和重载。不要将 `8317`、`8318`、`/v8/management`、`/v0/management` 或 `/v1` 加进监控站点的转发规则。禁用代理缓存，保留 Authorization 头，避免在访问日志中记录头或请求体。

```sh
sudoedit /etc/caddy/Caddyfile
sudo caddy validate --config /etc/caddy/Caddyfile
sudo systemctl reload caddy
```

模板只放行 `/`、`/dashboard.css`、`/dashboard.js`、`/health` 和 `/app/*`。其他路径返回 404。它使用独立域名根路径。自定义前缀需要让反代剥离同一前缀，网页地址以 `/` 结尾。避免在外层再使用会覆盖 Bearer 头的 HTTP Basic 认证，或要求原生 App 通过浏览器会话跳转登录。

<a name="verify"></a>
## 7　验证和首次连接

本版发布前在隔离的 Debian 13 ARM64 环境检查了 systemd、Docker Compose 和 Caddy HTTPS。上游为 CLIProxyAPI 8.1.37，使用本地模拟模型及无令牌的停用测试账号。已核对摘要、用量入库、持久化、密钥隔离和拒绝匿名访问。外部服务商登录、真实账单、生产域名证书与用户自己的部署仍需分别验证。

把以下示例域名替换成自己的地址。这些验证不涉及真实凭证。

```sh
base=https://pool.example.com
curl --fail --silent --show-error "$base/health"
curl --silent --show-error -o /dev/null -w 'summary %{http_code}\n' "$base/app/summary"
curl --silent --show-error -o /dev/null -w 'upstream %{http_code}\n' "$base/v8/management/credentials"
```

| 验收项 | 正常结果 |
| --- | --- |
| 本机 `--probe` | `health=200, anonymous=401`，能读取受保护的状态和新摘要。模式与配置一致 |
| 外部 `/health` | HTTP 200 且 `{"ok":true}`。它只表示进程可达 |
| 外部匿名 `/app/summary` | HTTP 401。若为 200，先关闭对外入口并检查反代与缓存 |
| 外部 `/v8/management/credentials` | 上述模板应返回 404。其他网关也应明确阻断 |
| 浏览器 | 访问 `https://pool.example.com/`，输入 `app.key` 的内容，核对 **服务 → 服务端功能** 的模式、开关和采集时间 |
| iPhone | **控制台 → 系统 → 服务器连接**。地址填 `https://pool.example.com`，**管理密钥** 填 `app.key` 内容，不带 `Bearer`。点 **保存并测试**，再回总览下拉刷新 |
| 小组件 | 主应用有新数据后添加 **Codex 额度与账号**。核对更新时间和两个窗口。签名要求见[安装说明](../docs/installation.md) |

手机里的 `localhost` 指手机本身。不要把服务器回环地址填进真机 App。管理连接使用最终 HTTPS 地址，不追加 `/app/summary` 或 `/v1`，不接受重定向。网页需要单独输入密钥，刷新网页后需再次连接。

<a name="settings"></a>
## 8　配置项与权限

以 [server.env.example](deploy/server.env.example) 为准。使用一行一个不带引号的 `PM_NAME=value`，不要加 `export`、变量替换、空格或行尾注释。所有开关只接受 `0` 或 `1`。表中路径以部署模板为准。

| 变量 | 模板值 | 含义 |
| --- | --- | --- |
| `PM_MODE` | `demo` | `demo` 使用 4 个合成账号，禁止启用写入、授权、续期和队列。`cpa` 读取本机 v8 |
| `PM_PORT` | `8318` | 固定监听 IPv4 回环，不能与上游端口相同 |
| `PM_APP_KEY_FILE` | `/etc/poolmonitor/app.key` | 必填，至少 32 个可打印且不含空格的 ASCII 字符。建议用 `--init-key` |
| `PM_CPA_URL` | `http://127.0.0.1:8317` | 上游原点，只接受回环主机和显式端口。不要加路径、用户信息或查询参数 |
| `PM_CPA_KEY_FILE` | `/etc/poolmonitor/cpa.key` | 真实模式必填，使用上游原始管理密钥。两把密钥文件均须为私有普通文件，不能用软链接 |
| `PM_STATE_DIR` | `/var/lib/poolmonitor` | 队列与续期的持久目录，服务用户可写，权限 `0700`。直接运行未指定时使用工作目录下的 `build/poolmonitor-state` |
| `PM_SHOW_EMAILS` | `0` | 默认显示平台名和短标识。开启后允许显示上游返回的有效 OAuth 邮箱，可能出现在组件、截图和详细导出中 |
| `PM_ALLOW_ACTIONS` | `0` | `1` 允许对选定账号启用、停用及刷新有效授权。停用会影响调度 |
| `PM_ALLOW_OAUTH` | `0` | `1` 允许 App 发起官方授权和提交回调，可能新增或更新凭证 |
| `PM_RECOVERY` | `0` | `1` 独立开启服务端有限续期。即使禁止手动启停，它仍可以执行续期 |
| `PM_USAGE` | `off` | `queue` 启用独占用量采集并写入 SQLite |
| `PM_PRICES_FILE` | 未设置 | 可选的 JSON 单价表路径。没有单价时显示未计价 |

**权限建议**　先跑只读版本，按需求逐一开放。每次更改后执行对应的重启或重建容器，再运行 `--probe` 并在 **服务** 页面核对开关。服务器按接口强制检查权限。没有分用户角色或多租户隔离，不要把可写实例的密钥发给只需要看报表的人。

<a name="usage"></a>
## 9　额度、用量与费用

**额度**来自上游已有的 `quota.signals`。支持能识别的 Codex 和 Claude 五小时、七天窗口，其他平台可以显示账号状态。已过期、缺失或未知窗口不参与平均。总池按启用且健康、该窗口有有效观测的账号等权计算。第一批同时重置的账号决定预期回补值。小组件的主池仅统计 Codex。不同订阅的百分比无法直接换算为剩余请求数。

**用量**和额度分开采集。启用前确认这台 CPA 没有其他队列消费者，包括原有管理代理、统计面板与第二台 PoolMonitor。上游 Home 模式等不开放本地管理接口的场景不适用。

1. 在上游 v8 现有配置的 `observability.usage` 下确认 `usage-statistics-enabled: true`。上游的 `redis-usage-queue-retention-seconds` 是内存队列留存，示例默认 60 秒。按该版本说明应用变更。请不要为看额度而启用请求正文日志。
2. 把 `/etc/poolmonitor/server.env` 中 `PM_USAGE` 改为 `queue`，只运行一个监控实例。按 5A 或 5B 重启。
3. 在 **网页 → 服务** 或 **App → 控制台 → 系统 → 服务端状态** 检查上次采集时间和跳过的记录。等待已有业务产生新请求，在 **用量** 和 **请求** 里复核。首次启动不会从上游完整回填历史。

每轮取最多 100 条，结束后等 5 秒，失败后等 30 秒。上游取出时已删除，服务停机过久、流量超过消费能力、进程中断或数据库写入失败都可能丢失记录。请勿用于结算或审计。服务过滤无效时间、缺少必要字段或超过留存期的记录。上游请求 ID 与账号标识经散列，原始队列、访问密钥、请求头、正文与客户端 IP 不写入用量库。账号别名和模型名称仍可能具有识别性。

- `usage.sqlite3` 在采集时清理超过 90 天的记录，读取也限制为最近 90 天。停用采集不会删除已有文件。今日从服务进程所在时区的午夜开始，7 天和 30 天包含今天。容器通常使用 UTC。小时趋势按服务进程时区生成，手机会按设备时区显示独立请求时间。
- 最近请求最多 60 条，累计排行受留存期限制。请求 ID 为本地生成的短标识，定位上游问题请同时记录时间、平台和模型。服务事件不含请求正文和原始上游日志。
- **价格**按精确模型名匹配，数组依次为每百万非缓存输入、缓存输入、输出 Token 的美元单价。示例 [prices.example.json](deploy/prices.example.json) 使用虚构模型和价格。将单价文件放在 `/etc/poolmonitor/prices.json`，属主 `root:poolmonitor`、权限 `0640`，设置 `PM_PRICES_FILE=/etc/poolmonitor/prices.json` 后重启。

```json
{
  "sample-pro": [2.0, 0.2, 8.0],
  "sample-mini": [0.4, 0.04, 1.6]
}
```

只对匹配到单价的记录计算费用，输入已经包含缓存命中部分。以 100 万输入、其中 60 万为缓存命中、10 万输出为例，`sample-pro` 的估值为 `0.4 × 2 + 0.6 × 0.2 + 0.1 × 8 = 1.72` 美元。原价与缓存价差额估计为 1.08 美元。修改价格不追溯重算历史。混有未计价模型时合计仅覆盖已计价记录，最终以服务商账单为准。

<a name="recovery"></a>
## 10　手机关掉后会发生什么

CLIProxyAPI 负责正常的授权和续期。可选的 **`PM_RECOVERY=1`** 在 PoolMonitor 进程内启动额外检查，不依赖手机是否在线。无需安装旧版 `install_recovery.py`。

| 情况 | 行为 |
| --- | --- |
| 已由运行内核加载的文件型 OAuth，令牌过期或出现明确、可恢复的 401 | 连续两轮观察并复查账号身份、续期证据和状态后才请求刷新 |
| 停用、额度受限、冷却、未知异常、身份不唯一、内核尚未接管 | 跳过或等待，不擅自启用 |
| 刷新被限流 | 额外续期至少暂停一小时，遵守更长的 `Retry-After` |
| 需要重新登录、授权被撤销或需要验证 | 停止自动尝试，账号持有人通过服务商官方页面重新授权 |

每轮结束后等待约 60 秒，每轮最多处理 2 个账号，同一次持续故障最多尝试 3 次。后两次分别至少等 5 分钟和 30 分钟。仅在后续检查显示恢复健康，且有有效期延长或新的续期验证证据时才累计确认恢复。这个数字不保证下一次模型调用成功。重试预算在请求前写入私有状态文件，重启时沿用。请勿通过删除状态文件重复尝试。

查看 **服务 → 上次巡检、续期尝试 / 确认恢复**。若几分钟没有新记录，检查日志和目录权限。在 `PM_ALLOW_OAUTH=1` 且服务商支持时，可以从 iOS 账号详情发起官方重新授权。验证由本人完成，服务不保存账号密码、二次验证种子，也不发送推送。

<a name="maintenance"></a>
## 11　备份、换密钥、升级和卸载

- **备份**　先记录当前镜像或 Git 标签和配置，安排短暂停机，队列事件可能在停机期间过期。用 `sudo systemctl stop poolmonitor.service` 或 `poolmonitor_compose stop monitor`，确认没有写入后备份整个 `/var/lib/poolmonitor` 和 `/etc/poolmonitor`，保留权限和属主。备份必须加密、限制访问，放在仓库外。不要只复制运行中的 SQLite 主文件。
- **升级**　从 Releases 查看变更及迁移说明，下载新标签到独立目录，比较配置模板，保留原密钥、配置和持久目录。systemd 重做 5A 的运行文件和服务单元安装，执行 `--check`、`daemon-reload` 和 `restart`。Compose 在新目录执行 5B 的构建、检查和 `up -d`。不要同时运行两个版本。启动后执行第 7 节验收。
- **回滚**　停止新版本，恢复上一版运行文件或镜像及其匹配的配置。如有数据结构迁移，先保留失败现场的私有副本，再从升级前备份恢复对应数据，启动并复核。不要覆盖或重装独立的 CLIProxyAPI。
- **轮换**　用 `--init-key` 生成不同文件名的新应用密钥，核对权限，更新配置引用后重启，向授权设备安全分发并重新连接。确认旧密钥失效。轮换上游密钥时同步更改上游和 `cpa.key`。在 App 点 **恢复默认** 只清除本机连接。
- **卸载**　先撤下该站点的反代规则并重载 Caddy。systemd 使用 `sudo systemctl disable --now poolmonitor.service`，移除专用单元后执行 `daemon-reload`。Compose 使用 `poolmonitor_compose down`。按数据留存策略处理专用目录、备份与访问权限，撤销不再使用的密钥。其他站点、模型服务和凭证目录无需改动。

<a name="troubleshooting"></a>
## 12　排查顺序

先确认 `--check`，再运行 `--probe`，最后通过 HTTPS 访问。如果需要协助，请仅提供脱敏后的版本、模式、错误代号和复现步骤。不要公开日志原文、密钥或真实摘要。

| 表现 | 先检查 |
| --- | --- |
| 启动报告缺变量、权限或端口错误 | 检查 env 文件路径、端口占用、密钥是普通文件且权限 `0400/0600`、属主正确。父目录需要遍历权限 |
| `/health` 返回 200 但连接失败 | 该接口不校验上游。检查 `--probe`、`--check` 和服务日志 |
| `401 unauthorized` | 应用密钥是否正确，代理是否保留 Authorization，是否已轮换密钥 |
| `403 read_only` 或 `oauth_disabled` | 当前实例没有开放该项写入。核对服务端开关及实际重启情况 |
| `404`、返回网页或重定向 | 核对最终域名、路径前缀、反代允许列表。内置服务只提供[标明支持的接口](../docs/api.md#gateway) |
| `502 upstream_auth` | 核对 `cpa.key` 原值、回环访问策略、上游版本。不要反复试错或开放远程管理 |
| `upstream_unavailable` 或 `upstream_rejected` | 检查 CPA 是否在运行、端口与协议、v8 路径和管理开关。上游的 Home 模式会关闭本地管理接口 |
| 没有额度或账号被跳过 | 检查唯一 `auth_index`、账号是否启用且健康，以及是否返回受支持、尚未过期的观测。缺失显示为空 |
| 没有用量或计价 | 检查 `PM_USAGE`、上游统计开关、其他消费者、时区、保留时间、价格表的精确模型名 |
| `409` 或授权未确认 | 先刷新核对当前状态。授权会话仅本进程有效，超时、重启或回调已使用需重新发起。不要重复提交旧回调 |
| 写入后连接中断 | 可能上游已经接受操作。先刷新核实账号状态，再决定是否重试 |
| 小组件能添加但无数据 | 核对主应用与扩展的签名、Bundle ID、相同 App Group、上次解锁时间与系统刷新限制 |

[回到页面顶部](#服务器部署与运维) · [界面功能手册](../docs/guide.md) · [运行离线测试](../scripts/README.md)
