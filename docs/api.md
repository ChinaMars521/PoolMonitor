# PoolMonitor 管理接口

[部署与自检](../Server/README.md) · [操作手册](guide.md) · [Swift 模型与请求](../Shared/Models.swift) · [服务端实现](../Server/poolmonitor.py) · [完整示例](examples/summary.json)

本页按 4.6.0 客户端的 23 种请求逐项列出。配套服务实现其中 7 种，并额外提供 `/app/status`、存活检查和网页。其他 16 种是已有完整管理代理的兼容约定。上游的 `/v8/management` 只由服务器在本机访问。不要把上游整个管理目录反代为 `/app`。

## 连接约定

- iOS 使用最终 HTTPS 基础地址，允许固定路径前缀。基础地址不带登录信息、查询串、片段或结尾 API 路径。请求不跟随重定向。默认请求超时 20 秒，资源超时 35 秒，特别请求可能另设超时时间。
- `/app/*` 要求单个 `Authorization: Bearer <应用密钥>`。正文使用 UTF-8 JSON 对象，POST 需 `Content-Type: application/json` 和单一 Content-Length。配套服务上限 24 KiB，不接受分块请求体。参数值请按 URL 规则编码。
- 成功响应为 2xx JSON，失败用相应的 HTTP 状态和 `{"error":"错误代号"}`。客户端丢弃连接切换前的响应。拒绝访问或操作未确认时应返回非 2xx。客户端不能从空的 204 响应解码操作结果。
- `GET /health` 匿名返回 `{"ok":true}`。`/`、`/dashboard.css` 和 `/dashboard.js` 是公开的登录页面资源。仅这些静态资源和健康检查支持 HEAD。配套服务禁止缓存，并且不开放跨域访问。
- 以下表格中的 `?` 后缀表示字段可选。命令示例可直接使用[不打印密钥的探测命令](../Server/README.md#verify)。请使用合成数据编写集成测试。

<a name="gateway"></a>
## 配套服务已实现

| 方法和路径 | 输入 | 成功结果 | 权限及影响 |
| --- | --- | --- | --- |
| `GET /app/summary` | 可选 `?fresh=1` | `AppSummary` | 只读。普通读取可复用 15 秒摘要。fresh 跳过缓存，仍只读取已有观测 |
| `GET /app/accounts/detail` | `?id=...` | `AccountDetailPayload` | 只读。返回 id、models、quotaGroups，可选 quotaError |
| `GET /app/logs` | `?limit=250` | `LogsPayload` | 只读。配套服务返回最近 1 至 250 条本进程事件，附带 source=poolmonitor |
| `POST /app/accounts/toggle` | `{id, disabled: Bool}` | `ActionResponse` | `PM_ALLOW_ACTIONS=1`。true 停用，false 启用 |
| `POST /app/accounts/refresh` | `{id}` | `ActionResponse` | `PM_ALLOW_ACTIONS=1`，仅可刷新、未停用且未要求重新登录的 OAuth 账号 |
| `POST /app/oauth/start` | `{provider, id?}` | `OAuthStartResponse` | `PM_ALLOW_OAUTH=1`。可选 id 指向同一平台已有的 OAuth 账号，返回 HTTPS 授权 URL、state 和可选 user_code |
| `POST /app/oauth/callback` | `{provider, redirectUrl}` | `ActionResponse` | `PM_ALLOW_OAUTH=1`。仅接受对应会话的本机回调，等上游确认成功 |
| `GET /app/status` | 无 | `MonitorCapabilities` | 配套服务额外接口。与摘要中的 monitor 对应，不主动请求模型 |

`ActionResponse` 的字段为 `ok?`、`summary?`、`error?`。配套服务成功时包含 `ok: true` 和更新后的摘要。写入成功但后续读取中断时，先确认状态再操作。授权会话仅存在于当前进程内存中，有效期 10 分钟，最多保留 16 个待确认会话。回调仅接受带单个 code 和 state 的 HTTP/HTTPS 本机 URL，state 单次使用。服务商的设备码、外部回调或其他流程可能不适用。不要在日志中记录授权 URL、state 或回调内容。

### 连接测试样本

下方是字段形状示例，时间为固定演示值。可直接拿[四账号 JSON](examples/summary.json)测试旧代理的解码。该文件没有 `monitor`，服务器演示会添加这个对象，并平移请求和回补时间。

```json
{
  "mode": "cpa",
  "accountActions": false,
  "oauth": false,
  "recovery": false,
  "usage": "off",
  "lastCollection": 0,
  "skippedRecords": 0,
  "pricesConfigured": false,
  "emailVisible": false,
  "renewal": {}
}
```

| 摘要字段 | 含义 |
| --- | --- |
| `updatedAt` | 摘要生成时刻，Unix 秒。它与上游最后一次额度观测时间可能不同 |
| `pool` | Codex 主池，含 healthyCount、totalCount、可选 session、weekly。窗口给出剩余、已用、可用账号数、样本数、下一批回补时间和幅度 |
| `providerPools?` | 平台数组，按 groups 和 windows 展开。配套服务仅在有有效观测时返回该平台的额度组 |
| `accounts` | 至少包含 id、name、email、provider、plan、disabled、healthy。可附状态、账号窗口、续期和最近请求分桶。配套服务的 id 为本地生成的稳定短标识，不等于原始文件名或邮箱 |
| `accounts[].canRefresh? / canAuthorize?` | 账号本身是否适用刷新或官方授权。仍须独立检查服务开关，客户端提示不能代替服务端校验 |
| `tokens` | today、week、month、allTime、byModel、byAccount，以及可选 timeline 和 recentRequests。统计字段使用整数，费用使用美元，未知金额为 null |
| `tokens.recentRequests[]` | id、tsMs、account、provider、model、failed、input、output、reasoning、cached、total、可选 estimatedCostUsd。tsMs 使用 Unix 毫秒 |
| `server?` | 版本及兼容结构。配套服务只填已知版本和端口等信息，密钥、模型全集与插件数组留空。占位配置值不能用作上游配置依据 |
| `monitor?` | 配套服务的功能开关、采集与续期状态。缺省时 App 使用原有完整管理代理视图 |
| `skippedAccounts?` | 配套服务跳过的无唯一索引记录数。网页在服务页显示 |

空数组和缺失窗口要分清。`PM_USAGE=off` 时为兼容解码返回零值和空数组，以 `monitor.usage` 判断是否采集。界面应显示“未采集”。额度以 0 至 100 表示剩余百分比，`resetAt` 和 `nextResetAt` 为 Unix 秒，凭证的到期与刷新信息使用带时区的 ISO 8601 字符串。用量计价、窗口和留存规则见[服务器文档](../Server/README.md#usage)。

<a name="full"></a>
## 已有完整管理代理的扩展接口

仅在连接提供相应功能的兼容代理时使用。配套服务对这些路径返回 404。下面列出客户端发送的字段名，完整 Swift 类型见 [Shared/Models.swift](../Shared/Models.swift)。除表中标明的结果外，写入接口返回 `ActionResponse`。

| 方法和路径 | 请求参数或 JSON 字段 | 用途或结果 |
| --- | --- | --- |
| `POST /app/accounts/fields` | `{id, priority: Int, prefix, proxy_url}` | 保存单账号参数 |
| `POST /app/accounts/delete` | `{id}` | 删除服务端凭证，操作前确认目标 |
| `POST /app/accounts/cooldown-reset` | `{id}` | 请求代理清除该账号的本地冷却状态 |
| `POST /app/models/test` | `{model}` | `ModelTestResult`，包含 ok、model、statusCode、latencyMs、preview 和可选 error。可能消耗额度 |
| `POST /app/providers/save` | `{family, groups}` | 保存指定系列渠道。每组含 name、baseUrl、prefix、priority、disabled、keys，每个 key 含 apiKey、proxyUrl、weight |
| `GET /app/plugins/store` | 无 | `PluginStorePayload`，包括 pluginsEnabled、sources、plugins |
| `POST /app/plugins/install` | `{id, sourceId, version?}` | `PluginInstallResponse`，包含可选 ok、restarted、restartRequired、summary、error |
| `POST /app/plugins/toggle` | `{id, enabled: Bool}` | 切换插件启用状态 |
| `POST /app/plugins/delete` | `{id}` | 卸载插件 |
| `POST /app/logs/clear` | `{}` | 清除代理日志 |
| `GET /app/config/yaml` | 可选 `?raw=1` | `YamlPayload`，返回 yaml、可选 etag 和 rawYaml。原文可能包含敏感内容 |
| `POST /app/config/yaml` | `{content, etag}` | 按版本标识保存整份配置。冲突时重新获取并核对 |
| `POST /app/config/update` | `{path, value}` | 修改指定配置项，value 类型随配置项变化 |
| `GET /app/server/update-status` | 可选 `?fresh=1` | `ServerUpdateStatus`，含当前版本、目标版本、发行信息、进度和错误 |
| `POST /app/server/update` | `{force: Bool}` | `ServerUpdateStatus`，启动服务端升级 |
| `POST /app/server/restart` | `{}` | 重启代理，可能中断请求 |

完整代理可能把密钥、邮箱、原始配置或请求日志交给已授权客户端。应区分只读与写入权限，限制访问范围，对配置更新校验类型和版本，日志记录避免包含原始输入。使用不同连接时不要复用访问密钥。

## 常见错误与联调

| HTTP | 典型错误代号 | 处理 |
| --- | --- | --- |
| 400 / 413 / 415 | `invalid_format`、`body_too_large`、`json_required` | 检查字段、JSON 对象、正文长度和 Content-Type |
| 401 | `unauthorized` | 检查应用密钥和反向代理是否保留认证头 |
| 403 | `read_only`、`oauth_disabled` | 先核对功能开关 |
| 404 | `unknown_account`、`unsupported_endpoint` | 刷新账号列表，或核对当前代理实现 |
| 409 / 412 | `refresh_unavailable`、`expired_or_unknown_state`、`upstream_rejected` | 重新获取状态，避免重复写入 |
| 429 | `too_many_pending` 或上游限流 | 等待现有授权会话结束或冷却 |
| 502 / 503 | `upstream_auth`、`upstream_unavailable`、`local_service_unavailable` | 分别检查上游管理认证、本机连通和数据目录 |
| 504 | `oauth_still_pending` | 上游仍在完成交换，先刷新核对结果 |

在 macOS 仓库根目录执行 `bash scripts/test-server-contract.sh`，用临时数据生成服务端演示和模拟 v8 的响应，再交给 App 的实际 Swift 模型与小组件排序代码解码。Python HTTP 集成与鉴权测试见[测试说明](../scripts/README.md)。

[返回图文手册](guide.md) · [服务器部署](../Server/README.md) · [项目首页](../README.md)
