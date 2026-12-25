import copy
import datetime
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from Server.pool_recovery import RecoveryGuard, classify, start_guard, rate_pause

T0 = 1800000000


def timestamp(t):
    return datetime.datetime.fromtimestamp(t, datetime.timezone.utc).isoformat().replace("+00:00", "Z")


def account(seq=1, **fields):
    result = {
        "auth_index": "example-index-{}".format(seq), "name": "test{}@example.invalid.json".format(seq),
        "provider": "codex", "disabled": False, "status": "active", "source": "file",
        "adopted": True, "runtime_only": False, "account_type": "oauth", "requires_sign_in": False,
        "quota_blocked": False, "renewal_state": "awaiting_first_renewal", "recovery_stage": "loaded",
        "access_token_expires_at": timestamp(T0 - 10)
    }
    result.update(fields)
    return result


class Server:
    def __init__(self):
        self.rows = [account()]
        self.reads = 0
        self.writes = []
        self.status = 200
        self.response = {"ok": True}
        self.change_on_read = None
        self.change_on_write = None
        self.renew = False

    def __call__(self, path, method="GET", timeout=None, payload=None):
        assert 0 < timeout <= 20
        if path == "credentials":
            assert method == "GET" and payload is None
            self.reads += 1
            if self.change_on_read:
                self.change_on_read(self.reads)
            return 200, {"files": copy.deepcopy(self.rows)}, {}
        assert path == "credentials/refresh" and method == "POST"
        assert set(payload) == {"name", "auth_index"}
        self.writes.append(payload)
        if self.change_on_write:
            self.change_on_write()
        if self.renew:
            for row in self.rows:
                if row["auth_index"] == payload["auth_index"]:
                    row.update(access_token_expires_at=timestamp(T0 + 50000), status="active",
                               renewal_state="renewal_verified", renewal_verified=True,
                               last_renewal_verified_at=timestamp(T0 + 60))
        return self.status, self.response, {}


class RecoveryTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name) / "private"
        self.now = T0
        self.invalidated = []
        self.api = Server()
        self.start()

    def start(self):
        self.guard = RecoveryGuard(self.api, self.root, lambda: self.invalidated.append(self.now),
                                   lambda: self.now)

    def tick(self, advance=60):
        self.now += advance
        self.guard.tick()
        return self.guard.store.read()

    def test_normal_renewal_is_left_to_core(self):
        self.api.rows = [account(i, access_token_expires_at=timestamp(T0 + 3600)) for i in range(100)]
        for _ in range(15):
            self.tick()
        self.assertEqual(self.api.writes, [])
        self.assertEqual(self.api.reads, 15)

    def test_expired_confirmed_then_rechecked(self):
        self.api.renew = True
        self.assertEqual(self.tick()["attempts"], 0)
        data = self.tick()
        self.assertEqual(len(self.api.writes), 1)
        self.assertEqual(data["recovered"], 0)
        self.assertEqual(self.api.reads, 3)
        data = self.tick()
        self.assertEqual(data["recovered"], 1)
        self.assertFalse(data["incidents"])
        self.assertEqual(self.tick()["recovered"], 1)
        self.assertEqual(len(self.api.writes), 1)

    def test_persistent_401_with_active_grant(self):
        self.api.rows = [account(status="error", status_message="HTTP 401 Unauthorized",
                                 access_token_expires_at=timestamp(T0 + 10000))]
        self.api.renew = True
        self.tick()
        self.tick()
        self.assertEqual(self.tick()["recovered"], 1)

    def test_avoid_disabled_pending_quota_and_terminal_grants(self):
        forbidden = [
            {"disabled": True}, {"status": "disabled"}, {"status": "pending"}, {"status": "refreshing"},
            {"quota_blocked": True}, {"recovery_stage": "quota_blocked"}, {"requires_sign_in": True},
            {"renewal_state": "sign_in_required"}, {"next_action": "sign_in"},
            {"renewal_state": "expired_sign_in_required"}, {"renewal_state": "disabled"},
            {"status_message": "invalid_grant"}, {"status_message": "refresh token already used"},
            {"status_message": "refresh_token_revoked"}, {"status_message": "401 account disabled"},
            {"status_message": "HTTP 402 subscription expired"}, {"status_message": "403 forbidden"},
            {"status_message": "rate_limit_exceeded"}, {"status_message": "429"},
            {"refresh_error": {"code": "invalid_grant"}}, {"refresh_error": {"http_status": 401}},
            {"refresh_error": {"http_status": 429}}, {"status_message": "MFA required"},
            {"source": "runtime"}, {"runtime_only": True}, {"account_type": "api_key"},
            {"next_refresh_after": timestamp(T0 + 3600)}, {"next_retry_after": timestamp(T0 + 3600)},
            {"next_refresh_after": "?"}, {"adopted": False}, {"auth_index": ""},
            {"name": "../demo.json"}, {"name": "x.json "}, {"name": "secret.txt"},
            {"renewal_state": "future_unsupported_state"}, {"requires_sign_in": None}
        ]
        for flags in forbidden:
            with self.subTest(flags=flags):
                result = classify(account(**flags), T0)
                self.assertNotIn(result, {"expired", "unauthorized"})
        self.api.rows = [account(i, **flags) for i, flags in enumerate(forbidden)]
        for _ in range(6):
            self.tick()
        self.assertFalse(self.api.writes)

    def test_temporary_unrelated_errors_are_not_auth_signals(self):
        for msg in ("http 502", "no models", "request timed out", "HTTP 14019", "unavailable"):
            self.api.rows = [account(status="error", status_message=msg, access_token_expires_at=None)]
            self.tick()
            self.tick()
        self.assertFalse(self.api.writes)

    def test_honors_native_refresh_moving_forward(self):
        self.tick()
        self.api.rows[0]["next_refresh_after"] = timestamp(self.now + 300)
        self.tick()
        self.api.rows[0].update(access_token_expires_at=timestamp(T0 + 8000))
        for _ in range(7):
            self.tick()
        self.assertFalse(self.api.writes)

    def test_recheck_before_refresh(self):
        for update in ({"disabled": True}, {"requires_sign_in": True}, {"auth_index": "replacement"},
                       {"quota_blocked": True}, {"access_token_expires_at": timestamp(T0 + 10000)}):
            with self.subTest(change=update):
                self.api.rows = [account(self.api.reads)]
                self.tick()
                when = self.api.reads + 2
                self.api.change_on_read = lambda n: self.api.rows[0].update(update) if n == when else None
                self.tick()
                self.api.change_on_read = None
                self.assertFalse(self.api.writes)

    def test_bounded_retries_survive_restart_and_timeout(self):
        self.api.change_on_write = lambda: (_ for _ in ()).throw(TimeoutError("transport unavailable"))
        self.tick()
        self.tick()
        self.assertEqual(len(self.api.writes), 1)
        self.start()
        for _ in range(4):
            self.tick()
        self.assertEqual(len(self.api.writes), 1)
        self.tick()
        self.assertEqual(len(self.api.writes), 2)
        self.start()
        for _ in range(29):
            self.tick()
        self.assertEqual(len(self.api.writes), 2)
        self.tick()
        for _ in range(10):
            self.tick(180)
        self.assertEqual(len(self.api.writes), 3)
        self.assertEqual(next(iter(self.guard.store.read()["incidents"].values()))["halted"], "budget")

    def test_terminal_refresh_rejection_is_not_retried(self):
        self.api.response = {"error": "provider invalid_grant, user revoked access"}
        self.api.status = 500
        self.tick()
        self.tick()
        for _ in range(35):
            self.tick()
        self.assertEqual(len(self.api.writes), 1)
        self.api.rows[0]["access_token_expires_at"] = timestamp(T0 - 2)
        self.tick()
        self.tick()
        self.assertEqual(len(self.api.writes), 1)
        self.api.rows[0]["access_token_expires_at"] = timestamp(self.now + 90)
        self.tick()
        for _ in range(3):
            self.tick()
        self.assertEqual(len(self.api.writes), 2)

    def test_changing_401_cannot_reset_budget(self):
        self.api.rows = [account(status="error", status_message="HTTP 401")]
        self.api.change_on_write = lambda: self.api.rows[0].update(
            access_token_expires_at=timestamp(self.now + 40000), last_refresh=timestamp(self.now))
        for _ in range(48):
            self.tick()
        self.assertEqual(len(self.api.writes), 3)
        self.assertEqual(self.tick()["recovered"], 0)

    def test_removed_metadata_is_not_positive_renewal_evidence(self):
        self.tick()
        self.tick()
        del self.api.rows[0]["access_token_expires_at"]
        self.assertEqual(self.tick()["recovered"], 0)
        self.api.rows[0].update(renewal_verified=True, last_renewal_verified_at=timestamp(self.now))
        self.assertEqual(self.tick()["recovered"], 1)

    def test_rate_pause_uses_longer_server_deadline(self):
        self.assertEqual(rate_pause({"retry-after": "7200"}, T0), T0 + 7200)
        self.assertEqual(rate_pause({"retry-after": "15"}, T0), T0 + 3600)
        self.assertEqual(rate_pause({"retry-after": "oops"}, T0), T0 + 3600)

    def test_rate_limit_stops_other_requests(self):
        self.api.rows = [account(1), account(2)]
        self.api.status = 429
        self.tick()
        self.tick()
        for _ in range(10):
            self.tick()
        self.assertEqual(len(self.api.writes), 1)

    def test_no_recovery_reported_for_unchanged_200(self):
        self.tick()
        self.tick()
        self.assertEqual(self.tick()["recovered"], 0)
        self.assertEqual(len(self.api.writes), 1)

    def test_snapshot_gap_requires_reconfirmation(self):
        self.tick()
        self.tick(600)
        self.assertFalse(self.api.writes)
        self.tick()
        self.assertEqual(len(self.api.writes), 1)

    def test_all_new_accounts_join_automatically_with_bounded_load(self):
        self.api.rows = []
        self.tick()
        self.api.rows = [account(i) for i in range(8)]
        self.api.renew = True
        self.tick()
        for n in (2, 4, 6, 8):
            self.tick()
            self.assertEqual(len(self.api.writes), n)
        self.assertEqual(self.tick()["recovered"], 8)
        self.assertEqual(len({p["name"] for p in self.api.writes}), 8)

    def test_index_alias_skipped(self):
        self.api.rows = [account(1), account(2, auth_index="example-index-1")]
        self.tick()
        self.tick()
        self.assertFalse(self.api.writes)

    def test_state_permissions_and_no_secrets(self):
        self.api.rows[0].update(email="private@example.invalid", id_token="fixture-opaque-credential")
        self.tick()
        self.tick()
        file = self.root / "state.json"
        self.assertEqual(file.stat().st_mode & 0o777, 0o600)
        self.assertEqual(self.root.stat().st_mode & 0o777, 0o700)
        for fragment in ("example-index", "example.invalid", "fixture-opaque", "Bearer", "access_token"):
            self.assertNotIn(fragment, file.read_text())

    def test_state_write_failure_prevents_refresh(self):
        self.tick()
        with patch.object(self.guard.store, "write", side_effect=OSError("no space")):
            with self.assertRaises(OSError):
                self.tick()
        self.assertFalse(self.api.writes)

    def test_reentry_does_not_double_submit(self):
        self.api.change_on_write = self.guard.tick
        self.tick()
        self.tick()
        self.assertEqual(len(self.api.writes), 1)

    def test_reject_external_endpoints(self):
        for url in ["http://example.invalid", "http://localhost.evil.invalid", "file:///tmp/no",
                    "http://user@127.0.0.1:8317", "https://127.0.0.1@example.invalid/"]:
            with self.subTest(url=url), self.assertRaises(ValueError):
                start_guard(lambda: None, lambda: "", url, lambda: None, self.root)


if __name__ == "__main__":
    unittest.main()
