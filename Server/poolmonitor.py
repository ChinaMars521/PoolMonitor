#!/usr/bin/env python3
"""PoolMonitor's loopback-only summary API and same-origin dashboard."""
import argparse
import collections
import hmac
import http.client
import json
import mimetypes
import os
import secrets
import sqlite3
import sys
import threading
import time
import urllib.error
import urllib.parse as urls
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

if __package__:
    from . import metrics, pool_recovery
else:
    import metrics
    import pool_recovery

HERE = Path(__file__).resolve().parent
SAMPLE = HERE.parent / "docs/examples/summary.json"
MAX_RESPONSE = 16 * 1024 * 1024
LIMIT = 24 * 1024
PROVIDERS = {"codex", "claude", "antigravity", "kimi", "xai", "devin", "copilot", "meta"}
ASSETS = {"/": "index.html", "/dashboard.css": "dashboard.css", "/dashboard.js": "dashboard.js"}


class Problem(Exception):
    def __init__(self, status, code):
        self.status, self.code = status, code
        super().__init__(code)


def flag(env, name):
    value = env.get(name, "0")
    if value not in ("0", "1"):
        raise ValueError("Expected 0 or 1 for " + name)
    return value == "1"


def read_key(filename):
    file = Path(filename)
    if not file.is_file() or file.is_symlink() or file.stat().st_mode & 0o077 or file.stat().st_size > 4096:
        raise ValueError("Expected a private key file, mode 0600 or 0400")
    text = file.read_text(encoding="ascii").strip()
    if not text or not all(33 <= ord(c) <= 126 for c in text):
        raise ValueError("Key must be a single line of printable ASCII")
    return text


def load_env(path):
    """Read the same simple NAME=value file as the deployment templates, without executing it."""
    env = dict(os.environ)
    if path is None:
        return env
    seen = set()
    for index, line in enumerate(path.read_text(encoding="utf-8").splitlines(), start=1):
        line = line.strip()
        if not line or line.startswith("#"):
            continue
        name, sep, value = line.partition("=")
        if (not sep or not name.startswith("PM_") or not name.isidentifier() or name in seen
                or not value or any(c.isspace() or c in "'\"$" for c in value)):
            raise ValueError("Expected unique PM_NAME=value assignments at line " + str(index))
        env[name] = value
        seen.add(name)
    return env


def load_prices(filename):
    if not filename:
        return {}
    prices = json.loads(Path(filename).read_text())
    if not isinstance(prices, dict):
        raise ValueError("Expected a price list by model")
    for model, rates in prices.items():
        if not (metrics.label(model) == model and isinstance(rates, list) and len(rates) == 3
                and all(type(rate) in (int, float) and 0 <= rate < 1e6 for rate in rates)
                and rates[1] <= rates[0]):
            raise ValueError("Use input, cached input and output USD rates per million tokens")
    return prices


class Settings:
    def __init__(self, env):
        self.mode = env.get("PM_MODE", "demo")
        self.port = int(env.get("PM_PORT", 8318))
        self.key = read_key(env["PM_APP_KEY_FILE"])
        if len(self.key) < 32 or not 1 <= self.port <= 65535 or self.mode not in ("demo", "cpa"):
            raise ValueError("Invalid mode, port or short app key")
        self.actions = flag(env, "PM_ALLOW_ACTIONS")
        self.oauth = flag(env, "PM_ALLOW_OAUTH")
        self.recovery = flag(env, "PM_RECOVERY")
        self.email = flag(env, "PM_SHOW_EMAILS")
        self.usage = env.get("PM_USAGE", "off")
        if self.usage not in ("queue", "off"):
            raise ValueError("Unknown usage mode")
        self.directory = Path(env.get("PM_STATE_DIR", "build/poolmonitor-state"))
        self.prices = load_prices(env.get("PM_PRICES_FILE"))
        self.upstream = env.get("PM_CPA_URL", "http://127.0.0.1:8317").rstrip("/")
        self.cpa_key = None
        if self.mode == "demo":
            if any((self.actions, self.oauth, self.recovery, self.usage != "off")):
                raise ValueError("The demo is read only")
            return
        parts = urls.urlsplit(self.upstream)
        if (parts.scheme not in ("http", "https") or parts.hostname not in ("localhost", "127.0.0.1", "::1")
                or parts.username is not None or parts.password is not None or parts.query or parts.fragment
                or parts.path or not parts.port or parts.port == self.port):
            raise ValueError("Use the CLIProxyAPI loopback origin with an explicit port")
        self.cpa_key = read_key(env["PM_CPA_KEY_FILE"])
        if hmac.compare_digest(self.key, self.cpa_key):
            raise ValueError("Use independent app and CLIProxyAPI keys")
        if self.recovery or self.usage == "queue":
            self.directory.mkdir(mode=0o700, parents=True, exist_ok=True)
            if self.directory.is_symlink() or self.directory.stat().st_mode & 0o077:
                raise ValueError("State directory must be private")


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


class LocalAPI:
    """Only preselected v8 endpoints are called. Never honor environment proxies or redirects."""
    def __init__(self, origin):
        self.origin = origin
        self.client = urllib.request.build_opener(urllib.request.ProxyHandler({}), NoRedirect())

    def __call__(self, key, path, method="GET", payload=None, timeout=8):
        if path.startswith("/") or ".." in path.split("?", 1)[0]:
            raise ValueError("Bad upstream path")
        action = self.origin + "/v8/management/" + path
        body = json.dumps(payload).encode() if payload is not None else None
        headers = {"Authorization": "Bearer " + key, "Accept": "application/json"}
        if body:
            headers["Content-Type"] = "application/json"
        request = urllib.request.Request(action, body, headers, method=method)
        try:
            response = self.client.open(request, timeout=timeout)
        except urllib.error.HTTPError as exc:
            response = exc
        with response:
            data = response.read(MAX_RESPONSE + 1)
            if len(data) > MAX_RESPONSE:
                raise ValueError("Oversized management response")
            meta = {k.lower(): v for k, v in response.headers.items()
                    if k.lower() in ("x-cpa-version", "x-cpa-commit", "retry-after")}
            try:
                result = json.loads(data) if data else {}
            except (ValueError, UnicodeError):
                if 200 <= response.status < 300:
                    raise ValueError("Invalid management JSON") from None
                result = {}
            return response.status, result, meta


def demo(now):
    data = json.loads(SAMPLE.read_text())
    delta = now - data["updatedAt"]
    data["updatedAt"] = now
    for row in data["tokens"]["recentRequests"]:
        row["tsMs"] += int(delta * 1000)
    for name in ("session", "weekly"):
        data["pool"][name]["nextResetAt"] += delta
    return data


def public_recovery(directory):
    try:
        state = json.loads((directory / "recovery" / "state.json").read_text())
        return {k: metrics.count(state.get(k)) for k in ("lastCheck", "attempts", "recovered", "pauseUntil")}
    except (OSError, ValueError, TypeError, AttributeError):
        return {}


class Monitor:
    def __init__(self, settings, adapter=None):
        self.conf = settings
        self.call = adapter or LocalAPI(settings.upstream)
        self.cache = None
        self.cache_at = 0
        self.lock = threading.RLock()
        self.pending = {}
        self.events = collections.deque(maxlen=250)
        self.store = metrics.Usage(settings.directory, settings.prices) if settings.usage == "queue" else None
        self.queue_at = 0
        self.skipped = 0
        self.note("服务已启动")

    def note(self, message):
        # Only local, fixed event descriptions are recorded.
        with self.lock:
            self.events.append(time.strftime("%Y-%m-%d %H:%M:%S  ") + message)

    def start(self):
        if self.conf.recovery:
            pool_recovery.start_guard(self.call, lambda: self.conf.cpa_key, self.conf.upstream,
                                      self.invalidate, self.conf.directory / "recovery")
        if self.store:
            threading.Thread(target=self.collect, daemon=True, name="pool-usage").start()

    def get(self, path, method="GET", payload=None, timeout=8):
        try:
            code, data, meta = self.call(self.conf.cpa_key, path, method=method, payload=payload, timeout=timeout)
        except (OSError, ValueError, TimeoutError):
            raise Problem(502, "upstream_unavailable") from None
        if code in (401, 403):
            raise Problem(502, "upstream_auth")
        if not 200 <= code < 300:
            raise Problem(code if code in (400, 404, 409, 412, 429) else 502, "upstream_rejected")
        if isinstance(data, dict) and (data.get("ok") is False or data.get("status") == "error"):
            raise Problem(409, "action_not_confirmed")
        return data, meta

    def collect_once(self):
        if not self.store:
            return
        rows, _ = self.get("observability/usage/queue?count=100")
        if not isinstance(rows, list):
            raise Problem(502, "bad_usage_format")
        now = time.time()
        self.skipped += self.store.record(rows, now)
        first = not self.queue_at
        self.queue_at = int(now)
        if rows or first:
            self.invalidate()

    def collect(self):
        failed = False
        while True:
            try:
                self.collect_once()
                if failed:
                    self.note("用量采集已恢复")
                failed = False
            except (Problem, OSError, ValueError, sqlite3.Error):
                if not failed:
                    self.note("用量采集失败，请检查上游接口和数据目录")
                failed = True
            time.sleep(30 if failed else 5)

    def invalidate(self):
        with self.lock:
            self.cache_at = 0
            self.cache = None

    def capabilities(self):
        cfg = self.conf
        return {"mode": cfg.mode, "accountActions": cfg.actions, "oauth": cfg.oauth,
                "recovery": cfg.recovery, "usage": "demo" if cfg.mode == "demo" else cfg.usage,
                "lastCollection": self.queue_at, "skippedRecords": self.skipped,
                "pricesConfigured": bool(cfg.prices), "emailVisible": cfg.email and cfg.mode == "cpa",
                "renewal": public_recovery(cfg.directory) if cfg.recovery else {}}

    def read_rows(self):
        data, headers = self.get("credentials")
        rows = data.get("files") if isinstance(data, dict) else None
        if not isinstance(rows, list) or any(not isinstance(row, dict) for row in rows):
            raise Problem(502, "bad_credentials_format")
        return rows, headers

    def summary(self, fresh=False):
        with self.lock:
            if not fresh and self.cache is not None and time.monotonic() - self.cache_at < 15:
                return self.cache
            now = time.time()
            cfg = self.conf
            if cfg.mode == "demo":
                result = demo(now)
            else:
                rows, headers = self.read_rows()
                result, sources = metrics.snapshot(rows, now, cfg.email)
                stats = self.store.summary(result["accounts"], now) if self.store else metrics.empty_usage()
                result["tokens"] = stats
                result["server"] = {
                    "version": metrics.label(headers.get("x-cpa-version"), "8"),
                    "commit": metrics.label(headers.get("x-cpa-commit"), ""), "buildDate": "", "latestVersion": "",
                    "port": urls.urlsplit(cfg.upstream).port, "totalCredentials": len(sources),
                    "routingStrategy": "unknown", "sessionAffinity": False, "requestRetry": 0,
                    "disableCooling": False, "debug": False, "loggingToFile": False, "requestLog": False,
                    "usageStatsEnabled": bool(self.store), "apiKeys": [], "models": [], "plugins": []}
                result["skippedAccounts"] = len(rows) - len(sources)
            result["monitor"] = self.capabilities()
            self.cache_at = time.monotonic()
            self.cache = result
            return result

    def lookup(self, identifier):
        if not isinstance(identifier, str) or not identifier:
            raise Problem(400, "missing_account")
        rows, _ = self.read_rows()
        matches = [row for row in rows if metrics.account_id(row) == identifier]
        if len(matches) != 1 or not isinstance(matches[0].get("name"), str) or not matches[0]["name"]:
            raise Problem(404, "unknown_account")
        return matches[0]

    def detail(self, identifier):
        if self.conf.mode == "demo":
            sample = self.summary()
            account = next((a for a in sample["accounts"] if a["id"] == identifier), None)
            if not account:
                raise Problem(404, "unknown_account")
            names = sample["server"]["models"]
        else:
            source = self.lookup(identifier)
            account = metrics.account(source, time.time(), self.conf.email)
            data, _ = self.get("credentials/models?" + urls.urlencode({"name": source["name"]}))
            if not isinstance(data, dict) or not isinstance(data.get("models"), list):
                raise Problem(502, "bad_model_format")
            names = [metrics.label(m.get("id")) for m in data["models"] if isinstance(m, dict)]
        wins = [dict(account[k], id=code, label=title)
                for k, code, title in (("session", "5h", "5 小时"), ("weekly", "7d", "每周")) if k in account]
        groups = [{"groupName": "额度", "description": "最近一次观测", "windows": wins}] if wins else []
        return {"id": identifier, "models": names, "quotaGroups": groups}

    def account_action(self, action, params):
        if not self.conf.actions or self.conf.mode != "cpa":
            raise Problem(403, "read_only")
        target = self.lookup(params.get("id"))
        fields = {"name": target["name"], "auth_index": target["auth_index"]}
        if action == "toggle":
            if type(params.get("disabled")) is not bool:
                raise Problem(400, "invalid_disabled")
            self.get("credentials/status", "PATCH", {**fields, "disabled": params["disabled"]})
            self.note("单账号启停状态已提交")
        elif action == "refresh":
            if not metrics.account(target, time.time())["canRefresh"]:
                raise Problem(409, "refresh_unavailable")
            response, _ = self.get("credentials/refresh", "POST", fields, timeout=15)
            if not isinstance(response, dict) or response.get("ok") is not True:
                raise Problem(409, "refresh_unconfirmed")
            self.note("已提交单账号续期，请以随后的状态为准")
        else:
            raise Problem(404, "unsupported_action")
        self.invalidate()
        return {"ok": True, "summary": self.summary(True)}

    def oauth(self, action, params):
        """A user-initiated authorization via the provider's browser flow only."""
        if self.conf.mode != "cpa" or not self.conf.oauth:
            raise Problem(403, "oauth_disabled")
        provider = params.get("provider")
        if not isinstance(provider, str) or provider not in PROVIDERS:
            raise Problem(400, "unknown_provider")
        if action == "start":
            query = {"provider": provider}
            if params.get("id"):
                target = self.lookup(params["id"])
                if target.get("provider") != provider or target.get("account_type") != "oauth":
                    raise Problem(409, "wrong_provider")
                query["auth_index"] = target["auth_index"]
            data, _ = self.get("oauth/auth-url?" + urls.urlencode(query))
            if not isinstance(data, dict) or not isinstance(data.get("url"), str):
                raise Problem(502, "no_auth_url")
            link = urls.urlsplit(data["url"])
            state = data.get("state")
            if (link.scheme != "https" or not link.hostname or link.username is not None
                    or link.password is not None or not isinstance(state, str) or not 1 <= len(state) <= 1024):
                raise Problem(502, "bad_auth_url")
            with self.lock:
                now = time.monotonic()
                self.pending = {s: entry for s, entry in self.pending.items() if entry[1] > now}
                if len(self.pending) >= 16:
                    raise Problem(429, "too_many_pending")
                self.pending[state] = (provider, now + 600)
            return {k: data[k] for k in ("url", "state", "user_code") if isinstance(data.get(k), str)}
        callback = params.get("redirectUrl")
        if not isinstance(callback, str):
            raise Problem(400, "missing_callback")
        link = urls.urlsplit(callback)
        values = urls.parse_qs(link.query, max_num_fields=32)
        states = values.get("state", [])
        if (link.scheme not in ("http", "https") or link.hostname not in ("localhost", "127.0.0.1", "::1")
                or link.username is not None or link.password is not None or link.fragment
                or len(states) != 1 or len(values.get("code", [])) != 1):
            raise Problem(400, "invalid_callback")
        state = states[0]
        with self.lock:
            registered = self.pending.get(state)
            if not registered or registered[0] != provider or registered[1] < time.monotonic():
                raise Problem(409, "expired_or_unknown_state")
            del self.pending[state]
        self.get("oauth/callback", "POST", {"provider": provider, "redirect_url": callback})
        # CPA accepts the callback before completing its exchange. Do not announce success early.
        for _ in range(8):
            status, _ = self.get("oauth/status?" + urls.urlencode({"state": state}), timeout=3)
            result = status.get("status") if isinstance(status, dict) else None
            if result == "ok":
                self.invalidate()
                self.note("服务商确认完成 OAuth 授权")
                return {"ok": True, "summary": self.summary(True)}
            if result != "wait":
                raise Problem(409, "oauth_not_confirmed")
            time.sleep(.5)
        raise Problem(504, "oauth_still_pending")

    def dispatch(self, method, path, query, body):
        if method == "GET":
            if path == "/app/summary":
                return self.summary(query.get("fresh") == ["1"])
            if path == "/app/status":
                return self.capabilities()
            if path == "/app/accounts/detail":
                return self.detail(query.get("id", [""])[0])
            if path == "/app/logs":
                limit = min(250, max(1, metrics.count(query.get("limit", [250])[0])))
                with self.lock:
                    return {"lines": list(self.events)[-limit:], "loggingToFile": False, "requestLog": False,
                            "debug": False, "source": "poolmonitor"}
        elif method == "POST":
            if path in ("/app/accounts/toggle", "/app/accounts/refresh"):
                return self.account_action(path.rsplit("/", 1)[1], body)
            if path in ("/app/oauth/start", "/app/oauth/callback"):
                return self.oauth(path.rsplit("/", 1)[1], body)
        raise Problem(404, "unsupported_endpoint")


class Handler(BaseHTTPRequestHandler):
    server_version = "PoolMonitor"
    sys_version = ""

    def log_message(self, *_):
        # A URL or an HTTP parsing error can include user-supplied secrets.
        pass

    def send_error(self, code, message=None, explain=None):
        self.respond(code, {"error": "invalid_request"})

    def setup(self):
        super().setup()
        self.connection.settimeout(12)

    def respond(self, status, body, mime="application/json"):
        payload = body if isinstance(body, bytes) else json.dumps(body, ensure_ascii=False, allow_nan=False).encode()
        self.send_response(status)
        self.send_header("Content-Type", mime + "; charset=utf-8")
        self.send_header("Content-Length", str(len(payload)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.send_header("Referrer-Policy", "no-referrer")
        self.send_header("Content-Security-Policy", "default-src 'none'; script-src 'self'; style-src 'self'; "
                         "connect-src 'self'; img-src 'self' data:; base-uri 'none'; object-src 'none'; "
                         "frame-ancestors 'none'; form-action 'none'")
        if status == 401:
            self.send_header("WWW-Authenticate", 'Bearer realm="PoolMonitor"')
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(payload)

    def request_body(self):
        if self.headers.get("Transfer-Encoding") or len(self.headers.get_all("Content-Length", [])) != 1:
            raise Problem(400, "invalid_length")
        size = int(self.headers["Content-Length"])
        if not 0 < size <= LIMIT:
            raise Problem(413, "body_too_large")
        if self.headers.get_content_type() != "application/json":
            raise Problem(415, "json_required")
        body = json.loads(self.rfile.read(size))
        if not isinstance(body, dict):
            raise Problem(400, "object_required")
        return body

    def handle_api(self):
        monitor = self.server.monitor
        request = urls.urlsplit(self.path)
        if request.netloc or request.scheme or request.fragment:
            raise Problem(400, "invalid_target")
        path = request.path
        if self.command in ("GET", "HEAD"):
            if path in ASSETS:
                file = HERE / "web" / ASSETS[path]
                return self.respond(200, file.read_bytes(), mimetypes.guess_type(file.name)[0] or "text/plain")
            if path == "/health":
                return self.respond(200, {"ok": True})
        auth = self.headers.get_all("Authorization", [])
        if len(auth) != 1 or not hmac.compare_digest(auth[0].encode(), ("Bearer " + monitor.conf.key).encode()):
            raise Problem(401, "unauthorized")
        if self.command == "HEAD":
            raise Problem(405, "method_not_allowed")
        query = urls.parse_qs(request.query, max_num_fields=8)
        body = self.request_body() if self.command == "POST" else {}
        self.respond(200, monitor.dispatch(self.command, path, query, body))

    def run_request(self):
        try:
            self.handle_api()
        except Problem as exc:
            self.respond(exc.status, {"error": exc.code})
        except (ValueError, TypeError, KeyError, RecursionError):
            self.respond(400, {"error": "invalid_format"})
        except (OSError, sqlite3.Error):
            self.respond(503, {"error": "local_service_unavailable"})

    do_HEAD = do_GET = do_POST = run_request


class Server(ThreadingHTTPServer):
    daemon_threads = True
    request_queue_size = 32

    def handle_error(self, request, client_address):
        # Keep traces and untrusted request fields out of service logs.
        print("PoolMonitor: request aborted", file=sys.stderr, flush=True)


def serve(monitor, port):
    server = Server(("127.0.0.1", port), Handler)
    server.monitor = monitor
    return server


def probe(env):
    """Validate the running local HTTP service without displaying data, keys or redirect targets."""
    key = read_key(env["PM_APP_KEY_FILE"])
    port = int(env.get("PM_PORT", 8318))
    if len(key) < 32 or not 1 <= port <= 65535:
        raise ValueError("Invalid probe configuration")

    def get(path, auth=True, expected=200):
        client = http.client.HTTPConnection("127.0.0.1", port, timeout=15)
        try:
            headers = {"Authorization": "Bearer " + key} if auth else {}
            client.request("GET", path, headers=headers)
            response = client.getresponse()
            if response.status != expected:
                raise Problem(response.status, "probe " + path + " HTTP " + str(response.status))
            data = response.read(MAX_RESPONSE + 1)
            if len(data) > MAX_RESPONSE:
                raise ValueError("Oversized probe response")
            result = json.loads(data)
            if not isinstance(result, dict):
                raise ValueError("Expected a JSON object")
            return result
        except http.client.HTTPException:
            raise ValueError("Invalid local HTTP response") from None
        finally:
            client.close()

    # A newly started systemd unit or container can be active before its socket is ready.
    deadline = time.monotonic() + 5
    while True:
        try:
            health = get("/health", False)
            break
        except ConnectionRefusedError:
            if time.monotonic() >= deadline:
                raise
            time.sleep(.2)
    if health.get("ok") is not True:
        raise Problem(503, "unexpected health response")
    get("/app/summary", False, 401)
    status = get("/app/status")
    summary = get("/app/summary?fresh=1")
    if (status.get("mode") not in ("demo", "cpa") or summary.get("monitor", {}).get("mode") != status["mode"]
            or not isinstance(summary.get("accounts"), list) or not isinstance(summary.get("tokens"), dict)):
        raise Problem(503, "unexpected summary")
    print("PoolMonitor HTTP OK: health=200, anonymous=401, mode={}, accounts={}, usage={}, actions={}, recovery={}".format(
        status["mode"], len(summary["accounts"]), metrics.label(status.get("usage")),
        status.get("accountActions") is True, status.get("recovery") is True))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--env-file", type=Path, help="load unquoted PM_NAME=value settings from a file")
    group = parser.add_mutually_exclusive_group()
    group.add_argument("--init-key", type=Path, metavar="FILE", help="create a local app key without displaying it")
    group.add_argument("--check", action="store_true", help="check configuration and one read without background work")
    group.add_argument("--probe", action="store_true", help="check the running loopback API and its access controls")
    args = parser.parse_args()
    os.umask(0o077)
    if args.init_key:
        with args.init_key.open("x", encoding="ascii") as output:
            output.write(secrets.token_hex(32) + "\n")
        print("Created a private app key. Keep this file outside source control.")
        return
    env = load_env(args.env_file)
    if args.probe:
        probe(env)
        return
    conf = Settings(env)
    monitor = Monitor(conf)
    if args.check:
        result = monitor.summary(True)
        print("PoolMonitor check passed: mode={}, accounts={}, usage={}, actions={}, recovery={}".format(
            conf.mode, len(result["accounts"]), result["monitor"]["usage"], conf.actions, conf.recovery))
        return
    with serve(monitor, conf.port) as server:
        monitor.start()
        print("PoolMonitor {} listening on 127.0.0.1:{}".format(conf.mode, conf.port), flush=True)
        server.serve_forever()


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        pass
    except Problem as exc:
        sys.exit("PoolMonitor check failed: " + exc.code)
    except KeyError as exc:
        sys.exit("Missing required environment variable: " + str(exc.args[0]))
    except (OSError, ValueError, sqlite3.Error) as exc:
        sys.exit("Check service configuration, private files and port: " + type(exc).__name__)
