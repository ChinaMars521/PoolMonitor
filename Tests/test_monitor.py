"""Self-contained tests for the standalone gateway. Only ephemeral loopback servers are used."""
import contextlib
import datetime
import http.client
import io
import json
import secrets
import tempfile
import threading
import time
import unittest
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from unittest.mock import patch

from Server import metrics
from Server import poolmonitor as pm

NOW = 1800000000


def iso(value):
    return datetime.datetime.fromtimestamp(value, datetime.timezone.utc).isoformat()


def fixture(n=1, **changes):
    row = {"provider": "codex", "name": "personal-{}.json".format(n), "auth_index": "row-{}".format(n),
           "email": "person{}@example.com".format(n), "status": "active", "account_type": "oauth",
           "disabled": False, "requires_sign_in": False, "success": 3, "failed": 1,
           "adopted": True, "source": "file", "renewal_verified": True,
           "quota": {"observed_at": iso(NOW - 5), "signals": {
               "X-Codex-Primary-Used-Percent": "25", "x-codex-primary-window-minutes": "300",
               "x-codex-primary-reset-after-seconds": "805", "x-codex-secondary-used-percent": "8.1",
               "x-codex-secondary-window-minutes": "10080", "x-codex-plan-type": "plus"}},
           "recent_requests": [{"time": "ignored", "success": 1, "failed": 0}]}
    row.update(changes)
    return row


def event(n=1, **changes):
    data = {"request_id": "example-{}".format(n), "timestamp": iso(NOW - n), "auth_index": "row-1",
            "provider": "codex", "model": "sample-pro", "failed": False,
            "tokens": {"input_tokens": 100, "output_tokens": 20, "cached_tokens": 30, "total_tokens": 120}}
    data.update(changes)
    return data


class FixtureAPI:
    def __init__(self):
        self.rows = [fixture()]
        self.calls = []
        self.events = []
        self.status = 200
        self.state = secrets.token_hex(16)
        self.login_status = "ok"

    def __call__(self, key, path, method="GET", payload=None, timeout=None):
        self.calls.append((path, method, payload))
        endpoint = path.split("?")[0]
        if endpoint == "credentials":
            return self.status, {"files": self.rows}, {"x-cpa-version": "8.0"}
        if endpoint == "credentials/models":
            return 200, {"models": [{"id": "sample-pro"}]}, {}
        if endpoint == "credentials/status":
            self.rows[0]["disabled"] = payload["disabled"]
            return 200, {"status": "ok"}, {}
        if endpoint == "credentials/refresh":
            return 200, {"ok": True}, {}
        if endpoint == "oauth/auth-url":
            return 200, {"url": "https://login.example.com/authorize", "state": self.state}, {}
        if endpoint == "oauth/callback":
            return 200, {"status": "ok"}, {}
        if endpoint == "oauth/status":
            return 200, {"status": self.login_status}, {}
        if endpoint == "observability/usage/queue":
            rows, self.events = self.events, []
            return 200, rows, {}
        raise AssertionError("Unknown fixture operation")


class ProjectionTests(unittest.TestCase):
    def test_window_percentages_and_relative_reset(self):
        result = metrics.account(fixture(), NOW)
        self.assertEqual(result["session"]["remainingPercent"], 75)
        self.assertEqual(result["session"]["resetAt"], NOW + 800)
        self.assertEqual(result["weekly"]["remainingPercent"], 92)
        self.assertEqual(result["plan"], "plus")
        self.assertTrue(result["canRefresh"])

    def test_unknown_expired_and_nonstandard_windows(self):
        for signals in ({}, {"x-codex-primary-used-percent": "nan"},
                        {"x-codex-primary-used-percent": "-4"},
                        {"x-codex-primary-used-percent": "60", "x-codex-primary-reset-at": str(NOW)},
                        {"x-codex-primary-used-percent": "30", "x-codex-primary-window-minutes": "60"}):
            self.assertNotIn("session", metrics.account(fixture(quota={"signals": signals}), NOW))

    def test_claude_is_not_a_codex_pool(self):
        row = fixture(provider="claude", quota={"signals": {"Anthropic-Ratelimit-Unified-5h-Utilization": "0.25",
                                                               "Anthropic-Ratelimit-Unified-7d-Utilization": "0.8"}})
        summary, _ = metrics.snapshot([row], NOW)
        self.assertEqual(summary["pool"]["totalCount"], 0)
        self.assertNotIn("session", summary["pool"])
        self.assertEqual([w["remainingPercent"] for w in summary["providerPools"][0]["groups"][0]["windows"]], [75, 20])

    def test_unhealthy_and_missing_do_not_inflate_quota(self):
        rows = [fixture(), fixture(2, disabled=True), fixture(3, quota=None), fixture(4, requires_sign_in=True),
                fixture(5, quota_blocked=True), fixture(6, unavailable=True)]
        result, _ = metrics.snapshot(rows, NOW)
        self.assertEqual(result["pool"]["healthyCount"], 2)
        self.assertEqual(result["pool"]["session"]["total"], 1)
        self.assertEqual(result["pool"]["session"]["remainingPercent"], 75)

    def test_ambiguous_identity_is_skipped(self):
        result, sources = metrics.snapshot([fixture(), fixture(), fixture(2, auth_index=""), fixture(3)], NOW)
        self.assertEqual(len(result["accounts"]), 1)
        self.assertEqual(len(sources), 1)

    def test_unloaded_credentials_do_not_inflate_pool_or_allow_refresh(self):
        account = metrics.account(fixture(adopted=False), NOW)
        self.assertFalse(account["healthy"])
        self.assertFalse(account["canRefresh"])
        self.assertFalse(metrics.account(fixture(account_type="api_key"), NOW)["canAuthorize"])
        self.assertTrue(account["canAuthorize"])
        self.assertTrue(metrics.account(fixture(), NOW)["healthy"])

    def test_private_fields_are_not_forwarded(self):
        marker = secrets.token_hex(28)
        row = fixture(status_message=marker, path=marker, access_token=marker, id_token={"name": marker},
                      refresh_error={"message": marker}, proxy_url=marker)
        body = json.dumps(metrics.account(row, NOW))
        for hidden in (marker, row["email"], row["name"], row["auth_index"]):
            self.assertNotIn(hidden, body)
        self.assertEqual(metrics.account(row, NOW, True)["email"], row["email"])
        self.assertEqual(metrics.account(fixture(account_type="api_key"), NOW, True)["email"], "")

    def test_safe_bounds(self):
        self.assertEqual(metrics.count(float("inf")), 0)
        self.assertEqual(metrics.count(-1), 0)
        self.assertIsNone(metrics.timestamp("unparseable"))
        self.assertEqual(metrics.label("https://example.com"), "unknown")
        self.assertEqual(metrics.label("demo@example.com"), "unknown")


class GatewayTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.app = self.root / "app.key"
        self.cpa = self.root / "cpa.key"
        for p in (self.app, self.cpa):
            p.write_text(secrets.token_hex(32))
            p.chmod(0o600)
        self.env = dict(PM_APP_KEY_FILE=str(self.app), PM_CPA_KEY_FILE=str(self.cpa),
                        PM_MODE="cpa", PM_STATE_DIR=str(self.root / "state"))
        self.upstream = FixtureAPI()

    def monitor(self, **overrides):
        return pm.Monitor(pm.Settings({**self.env, **overrides}), self.upstream)

    def call(self, server, endpoint, key=True, body=None, mime="application/json", method=None):
        headers = {}
        if key:
            headers["Authorization"] = "Bearer " + (self.app.read_text() if key is True else key)
        if body is not None:
            headers["Content-Type"] = mime
        c = http.client.HTTPConnection("127.0.0.1", server.server_port, timeout=4)
        try:
            c.request(method or ("POST" if body is not None else "GET"), endpoint,
                      json.dumps(body) if body is not None else None, headers=headers)
            response = c.getresponse()
            data = response.read()
            self.assertEqual(response.getheader("Cache-Control"), "no-store")
            self.assertIsNone(response.getheader("Access-Control-Allow-Origin"))
            self.assertNotIn(self.app.read_bytes(), data)
            self.assertNotIn(self.cpa.read_bytes(), data)
            return response.status, data, response.headers
        finally:
            c.close()

    @contextlib.contextmanager
    def serving(self, monitor):
        with pm.serve(monitor, 0) as http:
            worker = threading.Thread(target=http.serve_forever, args=(.025,), daemon=True)
            worker.start()
            try:
                yield http
            finally:
                http.shutdown()
                worker.join(2)

    def test_reject_reused_key_and_loose_permissions(self):
        with self.assertRaises(ValueError):
            self.monitor(PM_CPA_KEY_FILE=str(self.app))
        self.app.chmod(0o644)
        with self.assertRaises(ValueError):
            self.monitor()

    def test_probe_checks_running_service_without_exposing_credentials(self):
        output = io.StringIO()
        m = self.monitor()
        with self.serving(m) as http, contextlib.redirect_stdout(output):
            env = {"PM_APP_KEY_FILE": str(self.app), "PM_PORT": str(http.server_port)}
            pm.probe(env)
            with self.assertRaises(pm.Problem):
                pm.probe({**env, "PM_APP_KEY_FILE": str(self.cpa)})
        self.assertIn("anonymous=401, mode=cpa, accounts=1", output.getvalue())
        for value in [self.app.read_text(), self.cpa.read_text(), self.upstream.rows[0]["name"]]:
            self.assertNotIn(value, output.getvalue())
        self.assertEqual([c[0] for c in self.upstream.calls], ["credentials"])

    def test_configuration_file_is_data(self):
        conf = self.root / "server.env"
        with patch.dict(pm.os.environ, {}, clear=True):
            self.assertEqual(pm.load_env(pm.HERE / "deploy/server.env.example")["PM_USAGE"], "off")
            conf.write_text("# example\nPM_MODE=cpa\nPM_PORT=8300\n")
            self.assertEqual(pm.load_env(conf), {"PM_MODE": "cpa", "PM_PORT": "8300"})
            for bad in ("PM_MODE=cpa\nPM_MODE=demo", "PM_PORT=$(id)", "export PM_MODE=demo", "PATH=/tmp"):
                conf.write_text(bad)
                with self.assertRaises(ValueError):
                    pm.load_env(conf)

    def test_probe_retries_only_during_startup(self):
        with self.serving(self.monitor()) as http:
            http_client = pm.http.client.HTTPConnection
            with patch.object(pm.http.client, "HTTPConnection", side_effect=[
                    ConnectionRefusedError()] + [http_client("127.0.0.1", http.server_port, timeout=3)
                                                  for _ in range(4)]) as connections:
                with contextlib.redirect_stdout(io.StringIO()), patch.object(pm.time, "sleep"):
                    pm.probe({"PM_APP_KEY_FILE": str(self.app), "PM_PORT": str(http.server_port)})
                self.assertEqual(connections.call_count, 5)
            with patch.object(pm.http.client, "HTTPConnection", side_effect=ConnectionRefusedError), \
                    patch.object(pm.time, "monotonic", side_effect=[0, 1, 6]), patch.object(pm.time, "sleep") as sleep:
                with self.assertRaises(ConnectionRefusedError):
                    pm.probe({"PM_APP_KEY_FILE": str(self.app), "PM_PORT": str(http.server_port)})
                sleep.assert_called_once()

    def test_reject_invalid_config(self):
        for origin in ["https://pool.example.com:8317", "http://localhost:8318", "http://localhost:8317/path",
                       "http://127.0.0.1:8317?query", "http://localhost:8317#fragment", "ftp://localhost:8317"]:
            with self.assertRaises(ValueError):
                self.monitor(PM_CPA_URL=origin)
        for bad in (dict(PM_USAGE="yes"), dict(PM_MODE="demo", PM_ALLOW_ACTIONS="1"),
                    dict(PM_MODE="demo", PM_USAGE="queue"), dict(PM_ALLOW_OAUTH="true")):
            with self.assertRaises(ValueError):
                self.monitor(**bad)

    def test_demo_and_cache(self):
        m = self.monitor(PM_MODE="demo", PM_CPA_KEY_FILE="")
        with self.serving(m) as http:
            for path in ("/", "/dashboard.js", "/dashboard.css", "/health"):
                code, _, headers = self.call(http, path, key=False)
                self.assertEqual(code, 200)
                self.assertIn("frame-ancestors 'none'", headers["Content-Security-Policy"])
            result = json.loads(self.call(http, "/app/summary?fresh=1")[1])
            self.assertEqual(result["monitor"]["mode"], "demo")
            self.assertEqual(len(result["accounts"]), 4)
            self.assertLess(abs(time.time() - result["updatedAt"]), 10)
            self.assertEqual(self.call(http, "/app/accounts/detail?id=harbor")[0], 200)
            self.assertEqual(self.call(http, "/app/accounts/refresh", body={"id": "harbor"})[0], 403)
        self.assertFalse(self.upstream.calls)

    def test_auth_and_content_types(self):
        m = self.monitor()
        with self.serving(m) as http:
            for path in ["/app/summary", "/app/status", "/app/accounts/detail?id=abc", "/app/logs"]:
                self.assertEqual(self.call(http, path, key=False)[0], 401)
                self.assertEqual(self.call(http, path, key=self.cpa.read_text())[0], 401)
            self.assertEqual(self.call(http, "/app/status")[0], 200)
            self.assertEqual(self.call(http, "/app/accounts/toggle", body={}, mime="text/plain")[0], 415)
            self.assertEqual(self.call(http, "/app/accounts/toggle", body=[{}])[0], 400)
            self.assertEqual(self.call(http, "/app/accounts/toggle", body={"id": "a" * (pm.LIMIT+1)})[0], 413)
            self.assertEqual(self.call(http, "/app/summary?fresh=1", method="HEAD")[0], 405)
            self.assertEqual(self.call(http, "/app/config/yaml?raw=1")[0], 404)
        self.assertFalse(self.upstream.calls)

    def test_summary_cache_never_consumes_queue(self):
        m = self.monitor()
        self.assertIs(m.summary(), m.summary())
        self.assertEqual(len(self.upstream.calls), 1)
        m.summary(True)
        with patch.object(pm.time, "monotonic", return_value=m.cache_at + 16):
            m.summary()
        self.assertEqual([v[0] for v in self.upstream.calls], ["credentials"] * 3)
        self.assertIsNone(m.store)
        self.assertEqual(m.capabilities()["usage"], "off")

    def test_upstream_auth_is_distinct(self):
        self.upstream.status = 401
        with self.serving(self.monitor()) as http:
            code, payload, _ = self.call(http, "/app/summary")
            self.assertEqual(code, 502)
            self.assertEqual(json.loads(payload)["error"], "upstream_auth")

    def test_single_account_actions_are_opt_in(self):
        m = self.monitor()
        who = metrics.account_id(self.upstream.rows[0])
        with self.serving(m) as http:
            for action in ("toggle", "refresh"):
                self.assertEqual(self.call(http, "/app/accounts/" + action, body={"id": who})[0], 403)
        self.assertFalse(self.upstream.calls)
        m = self.monitor(PM_ALLOW_ACTIONS="1")
        with self.serving(m) as http:
            self.assertEqual(self.call(http, "/app/accounts/detail?id=" + who)[0], 200)
            self.assertEqual(self.call(http, "/app/accounts/toggle", body={"id": who, "disabled": "false"})[0], 400)
            self.assertEqual(self.call(http, "/app/accounts/refresh", body={"id": who})[0], 200)
            result = self.call(http, "/app/accounts/toggle", body={"id": who, "disabled": True})
            self.assertTrue(json.loads(result[1])["summary"]["accounts"][0]["disabled"])
            self.assertEqual(self.call(http, "/app/accounts/refresh", body={"id": who})[0], 409)
            self.assertEqual(self.call(http, "/app/accounts/delete", body={"id": who})[0], 404)
        self.assertEqual([v[1] for v in self.upstream.calls if v[1] != "GET"], ["POST", "PATCH"])

    def test_no_automatic_login(self):
        m = self.monitor()
        with self.assertRaises(pm.Problem) as ex:
            m.oauth("start", {"provider": "codex"})
        self.assertEqual(ex.exception.status, 403)
        self.assertFalse(self.upstream.calls)

    def test_official_oauth_is_targeted_and_single_use(self):
        m = self.monitor(PM_ALLOW_OAUTH="1")
        provider = "codex"
        who = metrics.account_id(self.upstream.rows[0])
        m.oauth("start", {"provider": provider, "id": who})
        self.assertIn("auth_index=row-1", self.upstream.calls[-1][0])
        url = "http://localhost:1455/auth/callback?code=demo&state=" + self.upstream.state
        params = {"provider": provider, "redirectUrl": url}
        for invalid in ({"provider": "kimi"}, {"redirectUrl": url.replace("localhost", "example.invalid")},
                        {"redirectUrl": url + "-invalid"}):
            with self.assertRaises(pm.Problem):
                m.oauth("callback", {**params, **invalid})
        self.assertTrue(m.oauth("callback", params)["ok"])
        with self.assertRaises(pm.Problem):
            m.oauth("callback", params)
        self.assertNotIn(self.upstream.state, str(m.events))

    def test_callback_accepted_is_not_success(self):
        m = self.monitor(PM_ALLOW_OAUTH="1")
        m.oauth("start", {"provider": "claude"})
        self.upstream.login_status = "error"
        with self.assertRaises(pm.Problem):
            m.oauth("callback", {"provider": "claude", "redirectUrl":
                "http://localhost:1455/auth/callback?code=demo&state=" + self.upstream.state})

    def test_collector_dedup_privacy_and_totals(self):
        prices = self.root / "prices.json"
        prices.write_text(json.dumps({"sample-pro": [2, 1, 8]}))
        m = self.monitor(PM_USAGE="queue", PM_PRICES_FILE=str(prices))
        secret = secrets.token_hex(48)
        row = event(api_key=secret, source=secret, response_headers={"test": secret})
        self.upstream.events = [row, row, None, event(2, failed=True), event(3, timestamp=iso(NOW-91*86400))]
        with patch.object(pm.time, "time", return_value=NOW):
            m.collect_once()
            summary = m.summary()
        self.assertEqual(m.skipped, 2)
        self.assertNotIn(secret.encode(), m.store.path.read_bytes())
        self.assertNotIn(secret, json.dumps(summary))
        self.assertNotIn("example-1", json.dumps(summary))
        totals = summary["tokens"]["allTime"]
        self.assertEqual((totals["requests"], totals["successRequests"], totals["total"]), (2, 1, 240))
        self.assertAlmostEqual(totals["estimatedCostUsd"], 2 * (70 * 2 + 30 + 20 * 8) / 1e6)
        self.assertAlmostEqual(totals["savedCostUsd"], 2 * 30 / 1e6)
        self.assertTrue(summary["tokens"]["recentRequests"][1]["failed"])
        self.assertEqual(summary["tokens"]["byAccount"][0]["account"], summary["accounts"][0]["name"])
        self.assertEqual(self.monitor(PM_USAGE="queue").store.summary([], NOW)["allTime"]["total"], 240)
        m.store.record([], NOW+91*86400)
        self.assertEqual(m.store.summary([], NOW+91*86400)["allTime"]["requests"], 0)

    def test_logs_do_not_include_keys_or_account_ids(self):
        m = self.monitor(PM_ALLOW_ACTIONS="1")
        m.account_action("toggle", {"id": metrics.account_id(fixture()), "disabled": True})
        logs = json.dumps(m.dispatch("GET", "/app/logs", {}, {}))
        for hidden in [self.app.read_text(), self.cpa.read_text(), "personal-1.json", "row-1", "person1@"]:
            self.assertNotIn(hidden, logs)

    def test_http_gateway_projects_real_wire_format_and_separates_keys(self):
        upstream = self.upstream
        expected = "Bearer " + self.cpa.read_text()
        class Upstream(BaseHTTPRequestHandler):
            def do_GET(self):
                if self.headers.get("Authorization") != expected or not self.path.startswith("/v8/management/"):
                    self.send_error(403)
                    return
                status, result, meta = upstream(None, self.path[len("/v8/management/"):])
                self.send_response(status)
                self.send_header("Content-Type", "application/json")
                for name, value in meta.items():
                    self.send_header(name, value)
                self.end_headers()
                self.wfile.write(json.dumps(result).encode())

            def log_message(self, *_):
                pass

        with ThreadingHTTPServer(("127.0.0.1", 0), Upstream) as local:
            worker = threading.Thread(target=local.serve_forever, args=(.025,), daemon=True)
            worker.start()
            try:
                env = {**self.env, "PM_CPA_URL": "http://127.0.0.1:" + str(local.server_port)}
                with self.serving(pm.Monitor(pm.Settings(env))) as http:
                    code, data, _ = self.call(http, "/app/summary")
                    self.assertEqual(code, 200)
                    summary = json.loads(data)
                    self.assertEqual(summary["server"]["version"], "8.0")
                    self.assertEqual(len(summary["accounts"]), 1)
                    identifier = summary["accounts"][0]["id"]
                    code, detail, _ = self.call(http, "/app/accounts/detail?id=" + identifier)
                    self.assertEqual(code, 200)
                    self.assertEqual(json.loads(detail)["models"], ["sample-pro"])
                    self.assertNotIn(b"personal-1.json", data + detail)
                    self.assertEqual([c[0] for c in upstream.calls], [
                        "credentials", "credentials", "credentials/models?name=personal-1.json"])
            finally:
                local.shutdown()
                worker.join(2)

    def test_local_adapter_does_not_follow_redirects(self):
        calls = []
        class Redirect(BaseHTTPRequestHandler):
            def do_GET(self):
                calls.append(self.path)
                self.send_response(302)
                self.send_header("Location", "/still-local")
                self.end_headers()
            def log_message(self, *_):
                pass
        with ThreadingHTTPServer(("127.0.0.1", 0), Redirect) as server:
            worker = threading.Thread(target=server.serve_forever, args=(.025,), daemon=True)
            worker.start()
            try:
                api = pm.LocalAPI("http://127.0.0.1:" + str(server.server_port))
                self.assertEqual(api(self.cpa.read_text(), "credentials")[0], 302)
                self.assertEqual(calls, ["/v8/management/credentials"])
            finally:
                server.shutdown()
                worker.join(1)


if __name__ == "__main__":
    unittest.main()
