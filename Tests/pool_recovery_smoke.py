"""End-to-end test on the quota host using a disposable loopback v8 double only."""
import datetime
import json
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import sys
import tempfile
import threading
import time

sys.path.insert(0, "/opt/cliproxyapi")
import pool_recovery
import quota_proxy

TEST_KEY = "offline-fixture-only"
OBSERVED = []
FAKE = {
    "auth_index": "offline-test", "name": "offline-test.json", "account_type": "oauth",
    "provider": "codex", "source": "file", "adopted": True, "disabled": False,
    "status": "error", "requires_sign_in": False, "status_message": "401 Unauthorized",
    "renewal_state": "awaiting_first_renewal", "recovery_stage": "loaded",
    "access_token_expires_at": "2020-01-01T00:00:00Z"
}


class Fixture(BaseHTTPRequestHandler):
    def log_message(self, *args):
        pass

    def ok(self, data):
        payload = json.dumps(data).encode()
        self.send_response(200)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(payload)))
        self.end_headers()
        self.wfile.write(payload)

    def do_GET(self):
        assert self.path == "/v8/management/credentials"
        assert self.headers.get("Authorization") == "Bearer " + TEST_KEY
        OBSERVED.append("read")
        self.ok({"files": [FAKE, dict(FAKE, disabled=True, auth_index="off", name="disabled.json")]})

    def do_POST(self):
        assert self.path == "/v8/management/credentials/refresh"
        assert self.headers.get("Authorization") == "Bearer " + TEST_KEY
        body = json.loads(self.rfile.read(int(self.headers.get("Content-Length"))))
        assert body == {"auth_index": "offline-test", "name": "offline-test.json"}
        OBSERVED.append("refresh")
        expires = datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(hours=1)
        FAKE.update(status="active", status_message="", renewal_state="renewal_verified",
                    renewal_verified=True, access_token_expires_at=expires.isoformat())
        self.ok({"ok": True, "auth": FAKE})


def main():
    with tempfile.TemporaryDirectory() as folder, ThreadingHTTPServer(("127.0.0.1", 0), Fixture) as http:
        threading.Thread(target=http.serve_forever, daemon=True).start()
        # Only in this test process. Never point a test request at the live manager.
        quota_proxy.CPA_BASE_URL = "http://127.0.0.1:{}".format(http.server_address[1])
        pool_recovery.INTERVAL = 2
        invalidations = []
        worker = pool_recovery.start_guard(quota_proxy.cpa_v8_call, lambda: TEST_KEY,
                                           quota_proxy.CPA_BASE_URL,
                                           lambda: invalidations.append(1), Path(folder))
        deadline = time.monotonic() + 10
        state_file = Path(folder) / "state.json"
        while time.monotonic() < deadline:
            if state_file.exists():
                state = json.loads(state_file.read_text())
                if state["recovered"] == 1:
                    assert state["attempts"] == 1 and state["counts"] == {"healthy": 1, "disabled": 1}
                    assert state["incidents"] == {} and worker.is_alive()
                    assert OBSERVED == ["read", "read", "read", "refresh", "read"]
                    assert len(invalidations) == 2
                    print("PASS: daemon, real v8 HTTP adapter, isolated 401, one refresh, independent confirmation, disabled skipped.")
                    return
            time.sleep(0.05)
        raise AssertionError("Missing verified recovery")


if __name__ == "__main__":
    main()
