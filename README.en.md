![PoolMonitor on iOS and the web](docs/assets/cover.png)

# PoolMonitor

A self-hosted [CLIProxyAPI](https://github.com/router-for-me/CLIProxyAPI) monitor for iPhone, iPad and the web. Track Codex quota windows, recently active accounts, token usage and estimated costs. The repository includes a SwiftUI app, WidgetKit extension, Python service and responsive web dashboard. The current interface and detailed guides are in Chinese.

[中文](README.md) · [Latest release](https://github.com/ChinaMars521/PoolMonitor/releases/latest) · [Unsigned IPA](https://github.com/ChinaMars521/PoolMonitor/releases/latest/download/PoolMonitor.ipa) · [Signing](docs/installation.md) · [Server deployment](Server/README.md) · [Screenshots](docs/guide.md) · [API](docs/api.md) · [MIT](LICENSE)

## Try the web dashboard

Use macOS or Linux with Python 3.9+ and SQLite support. No external Python dependencies are needed. Run these commands in a clean shell. The demo uses four synthetic accounts.

```sh
git clone --branch v4.6.0 --depth 1 https://github.com/ChinaMars521/PoolMonitor.git
cd PoolMonitor
umask 077
mkdir -p "$HOME/.config/poolmonitor-demo"
export PM_MODE=demo
export PM_APP_KEY_FILE="$HOME/.config/poolmonitor-demo/app.key"
python3 -B Server/poolmonitor.py --init-key "$PM_APP_KEY_FILE"
python3 -B Server/poolmonitor.py --check
python3 -B Server/poolmonitor.py
```

Open `http://127.0.0.1:8318/` on the same computer. Use your private app key file to fill in the login form through a trusted local password manager. The key stays in page memory. Reloading or signing out clears the session. Skip key generation on later runs. To test the running API, run `python3 -B Server/poolmonitor.py --probe` from the project root with the same app key file variable set.

![Web dashboard in demo mode](docs/assets/web-overview.png)

| Navigation | What you can do |
| --- | --- |
| 总览 · Overview | Read five-hour and weekly quota signals and see successful activity from the last ten minutes |
| 账号 · Accounts | Search by account or provider, filter by health and inspect available models |
| 用量 · Usage | Compare periods, inspect the cache breakdown and see cumulative model and account rankings |
| 请求 · Requests | Search by model, account or local request ID, then filter failures |
| 服务 · Service | Inspect active permissions, collection times, recovery counters and recent service events |

## Connect a real instance

1. Run PoolMonitor next to CLIProxyAPI with its v8 management API accessible over loopback. Use different private files for the app key and the CPA management key. Only the former belongs on your phone or in the web form.
2. Start with [server.env.example](Server/deploy/server.env.example). Set `PM_MODE=cpa`, leave writes and event collection disabled, and run `--check`. Install with [systemd](Server/README.md#systemd) or [Docker Compose on Linux](Server/README.md#docker). Choose one instance.
3. Put the loopback listener behind a trusted [HTTPS reverse proxy](Server/README.md#https). Keep the management API private. Verify `/health` returns 200, unauthenticated `/app/summary` returns 401 and `/v8/management/credentials` is blocked.
4. Set the HTTPS origin and the PoolMonitor app key under **控制台 → 系统 → 服务器连接**. Tap **保存并测试**. The app adds the API route and Bearer header.

> [!WARNING]
> `PM_USAGE=queue` removes items from the upstream usage queue. Keep the default `off` if you already have a consumer. The optional SQLite store retains up to 90 days of normalized metrics. Estimated costs apply only to priced records.

The standalone service reads existing quota observations without running inference. Optional controls allow individual account changes, interactive provider OAuth and limited renewal checks. A revoked grant or a sign-in challenge requires the account holder. Advanced routing, plugin management, model tests and configuration editing require an existing [full management proxy](docs/api.md#full).

## iOS and WidgetKit

Release builds are unsigned arm64 archives for iOS / iPadOS 17+. Verify the checksum in the matching release before signing. For a simulator preview, open `PoolMonitor.xcodeproj` with Xcode and select **控制台 → 系统 → 查看离线示例**.

For devices, set `POOLMONITOR_APP_ID` in both configurations to your unique ID. Sign the app and the `.widget` extension with the same team and grant both targets `group.<app-id>`. Keep the background task identifier as `<app-id>.refresh`. See [installation](docs/installation.md) for the full mapping. WidgetKit controls refresh timing. Recent activity indicates a successful request in the last ten minutes.

[Run tests](scripts/README.md) · [Release notes](CHANGELOG.md) · [Report a security issue privately](SECURITY.md)
