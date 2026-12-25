# 已有额度代理的可选续期模块

> **部署 4.6.0 配套服务时请直接使用 [PM_RECOVERY](README.md#recovery)。** 下文仅针对已经运行指定 `quota_proxy.py` 的旧系统。不要对新服务运行旧安装器，也不要对同一组账号启动两份巡检。请先备份旧服务，安排维护窗口。安装器会修改旧版 Python 入口并重启额度服务。

续期检查随现有的 `cliproxyapi-quota.service` 启动，手机离线时也能工作。CLIProxyAPI 仍负责正常续期和授权信息的读写。检查线程只通过回环地址调用 v8 管理接口，不读账号文件、不提交密码、不发送通知，也不调用模型验证账号。

## 处理范围

- 每轮完成后等待 60 秒，再读取一次 `GET /v8/management/credentials`。新加入且已由内核接管的 OAuth 账号会自动进入检查范围。
- 对访问令牌过期或可恢复的 401，先观察两次，再次读取并核实账号、续期记录及冷却状态后，才请求 `POST /v8/management/credentials/refresh`。每次只指定一个账号，每轮最多尝试两个账号。
- 同一次持续故障最多尝试三次，第二次和第三次尝试前分别至少等待 5 分钟和 30 分钟。遇到刷新限流，暂停额外续期至少一小时，并遵守更长的 `Retry-After`。重启服务保留计数和等待时间。
- 后续检查需要同时看到健康状态和有效期延长或新的续期验证记录，才把这次故障计为已恢复。此结果不能证明模型调用一定成功。
- 停用、额度耗尽、冷却中的账号会跳过。授权撤销、要求重新登录或出现验证码时，需要账号持有人通过正常流程重新授权。

## 运行检查

在服务器上查看服务状态和汇总数据。状态目录权限为 `0700`，状态文件为 `0600`。文件以散列标识记录故障，不存储邮箱、口令或令牌。请保留状态文件，避免丢失重试计数。

```sh
systemctl is-active cliproxyapi.service cliproxyapi-quota.service
python3 -B - <<'PY'
import json, time
with open('/var/lib/poolmonitor-recovery/state.json') as f:
    state = json.load(f)
print('距上次巡检秒数', int(time.time()) - state['lastCheck'])
print('账号状态', state['counts'])
print('累计尝试', state['attempts'], '后续确认恢复', state['recovered'])
PY
journalctl -u cliproxyapi-quota.service --since '20 minutes ago' -o cat --no-pager | grep 'PoolMonitor recovery'
```

正常巡检不逐轮写日志。如果时间戳持续数分钟不更新，检查服务状态、回环管理接口可用性和状态目录权限。

## 测试与部署

在项目根目录执行离线单元测试。服务器上的集成测试使用已安装的 Python 模块、独立进程和临时本机测试接口，模拟 401 与恢复，不触发生产账号续期。

```sh
python3 -B -m unittest discover -s Tests -p 'test_pool_recovery.py' -v
# 仅在已安装模块的服务器上运行
python3 -B Tests/pool_recovery_smoke.py
```

更新时，仅将 `pool_recovery.py` 和 `install_recovery.py` 放在服务器的私有临时目录中。先审查现有 `/opt/cliproxyapi/quota_proxy.py` 的版本和 SHA-256，将审核通过的散列写入 `REVIEWED_SHA256` 变量，再从临时目录运行安装器。第一次只做预检，添加 `--install` 才会写入并重启额度服务。

```sh
python3 -B install_recovery.py --expected-sha256 "$REVIEWED_SHA256"
python3 -B install_recovery.py --expected-sha256 "$REVIEWED_SHA256" --install
```

安装器将原文件备份到 `/opt/cliproxyapi/.pool-recovery-backups/`，检查额度服务健康状态、摘要接口鉴权、新巡检记录和主服务进程。启动验证失败时会还原原文件并重启额度服务。以后如替换整个额度服务脚本，需重新核对启动入口并验证巡检时间戳是否继续更新。
