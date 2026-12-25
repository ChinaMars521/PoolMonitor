"""Bounded fallback for renewable OAuth sessions in CLIProxyAPI v8.

Runs alongside the existing quota service. Only v8 manages grants. The guard
never reads OAuth files, submits a login, changes enabled flags or resets limits.
"""
import collections
import datetime
import hashlib
import email.utils
import json
import os
from pathlib import Path
import re
import tempfile
import threading
import time
from urllib.parse import urlsplit

INTERVAL = 60
COOLDOWNS = (5 * 60, 30 * 60)
MAX_PER_PASS = 2
STATE_DIRECTORY = Path("/var/lib/poolmonitor-recovery")
RECOVERABLE = {"expired", "unauthorized"}
# Match the terminal grant and account states separately from an expired access token.
TERMINAL = re.compile(
    r"invalid[_ -]grant|invalid[_ -]client|invalid[_ -]api[_ -]key|revok|deactivat|"
    r"token[_ -]reused|reuse[_ -]detected|refresh[_ -]token.{0,40}(expired|invalid|rejected|used)|"
    r"(invalid|expired|missing|no|rejected)[_ -]refresh[_ -]token|"
    r"(sign|log)[_ -]?in[_ -]required|requires?[_ -](sign|log)[_ -]?in|"
    r"reauthenticat|re-authenticat|login again|invalid[_ -]scope|"
    r"account[_ -](disabled|locked|on[_ -]hold|suspended|blocked|banned)|"
    r"tos[_ -]violation|forbidden|payment[_ -]required|subscription[_ -]expired|"
    r"\b(?:mfa|2fa|captcha|402|403)\b|需要重新登录|已撤销|已封禁", re.I
)
QUOTA = re.compile(r"\b429\b|rate[_ -]?limit|quota[_ -](?:exceeded|blocked)|usage[_ -]limit|额度用尽", re.I)
UNAUTHORIZED = re.compile(r"\b401\b|\bunauthori[sz]ed\b|access[_ -]token[_ -]expired|token[_ -]expired", re.I)


def instant(raw):
    if not isinstance(raw, str) or not raw.strip():
        return None
    try:
        value = datetime.datetime.fromisoformat(raw.strip().replace("Z", "+00:00"))
        return int(value.timestamp()) if value.tzinfo is not None else None
    except (OverflowError, ValueError, OSError):
        return None


def digest(*parts):
    data = json.dumps(parts, ensure_ascii=False, separators=(",", ":")).encode()
    return hashlib.sha256(data).hexdigest()


def identity(row):
    return digest(row.get("provider"), row.get("auth_index"), row.get("name"))


def revision(row):
    # Neither last usage nor the generic updated_at field identifies a renewal.
    return digest(instant(row.get("access_token_expires_at")), instant(row.get("last_renewal_verified_at")))


def renewal_confirmed(row, record, now):
    """Require positive evidence, not a disappearing field or a stale 200."""
    expires = instant(row.get("access_token_expires_at"))
    verified = instant(row.get("last_renewal_verified_at"))
    if expires is not None and expires <= now:
        return False
    extended = expires is not None and expires > record.get("beforeExpiry", 0)
    verified_now = (row.get("renewal_verified") is True and verified is not None
                    and verified > record.get("beforeVerified", 0)
                    and record.get("attemptedAt", now) - 5 <= verified <= now + 5)
    return extended or verified_now


def rate_pause(headers, now):
    raw = str((headers or {}).get("retry-after", ""))
    fallback = now + 3600
    if raw.isdigit() and len(raw) < 12:
        return max(fallback, now + int(raw))
    try:
        return max(fallback, int(email.utils.parsedate_to_datetime(raw).timestamp()))
    except (TypeError, ValueError, OverflowError, OSError):
        return fallback


def classify(row, now):
    """An allowlist. A generic error, a transport failure or an empty pool is not an auth failure."""
    state = str(row.get("renewal_state") or "").lower()
    stage = str(row.get("recovery_stage") or "").lower()
    status = str(row.get("status") or "").lower()
    if row.get("disabled") is not False or "disabled" in (state, status):
        return "disabled"
    if (row.get("account_type") != "oauth" or row.get("source") != "file"
            or row.get("runtime_only") or row.get("adopted") is not True):
        return "unsupported"
    name, index = row.get("name"), row.get("auth_index")
    if (not isinstance(name, str) or not name.endswith(".json") or name != name.strip()
            or "/" in name or "\\" in name or "\0" in name
            or not isinstance(index, str) or not index.strip()):
        return "unsupported"
    err = row.get("refresh_error") or {}
    if not isinstance(err, dict):
        return "unknown"
    message = " ".join(str(v or "")[:2048] for v in
                       (row.get("status_message"), err.get("message"), err.get("code")))
    if (row.get("requires_sign_in") is not False or row.get("next_action") == "sign_in"
            or "sign_in_required" in state or stage == "sign_in_required"
            or str(err.get("http_status")) in {"400", "401", "402", "403"}
            or TERMINAL.search(message)):
        return "manual"
    if (row.get("quota_blocked") or stage == "quota_blocked"
            or str(err.get("http_status")) == "429" or QUOTA.search(message)):
        return "quota"
    if status in {"pending", "refreshing"} or row.get("next_action"):
        return "waiting"
    for field in ("next_refresh_after", "next_retry_after"):
        if row.get(field):
            until = instant(row[field])
            if until is None or until > now:
                return "waiting"
    if state not in {"awaiting_first_renewal", "renewal_verified", "retry_scheduled"}:
        return "unknown"
    if status not in {"active", "error", "unauthorized", "expired"}:
        return "unknown"
    expires = instant(row.get("access_token_expires_at"))
    if expires is not None and expires <= now:
        return "expired"
    if status in {"unauthorized", "expired"} or (status == "error" and UNAUTHORIZED.search(message)):
        return "unauthorized"
    if status == "active" and not row.get("unavailable") and not err and state != "retry_scheduled":
        return "healthy"
    return "other"


class State:
    """Persist the budget before calling v8. Losing the service must not cause a retry storm."""
    def __init__(self, directory):
        self.path = Path(directory)
        self.path.mkdir(mode=0o700, parents=True, exist_ok=True)
        if self.path.is_symlink() or self.path.stat().st_mode & 0o077:
            raise PermissionError("Recovery state directory must be private")
        self.file = self.path / "state.json"

    def read(self):
        if not self.file.exists():
            return {"version": 1, "incidents": {}, "attempts": 0, "recovered": 0}
        data = json.loads(self.file.read_text(encoding="utf-8"))
        if data.get("version") != 1 or not isinstance(data.get("incidents"), dict):
            raise ValueError("Unexpected recovery state")
        return data

    def write(self, data):
        fd, path = tempfile.mkstemp(dir=self.path, prefix=".save-")
        try:
            with os.fdopen(fd, "w", encoding="utf-8") as output:
                json.dump(data, output, sort_keys=True, separators=(",", ":"))
                output.flush()
                os.fsync(output.fileno())
            os.replace(path, self.file)
            dfd = os.open(self.path, os.O_RDONLY | os.O_DIRECTORY)
            try:
                os.fsync(dfd)
            finally:
                os.close(dfd)
        finally:
            Path(path).unlink(missing_ok=True)


class RecoveryGuard:
    def __init__(self, call, directory, invalidate=lambda: None, clock=time.time):
        self.call = call
        self.store = State(directory)
        self.invalidate = invalidate
        self.clock = clock
        self.mutex = threading.Lock()

    def snapshot(self):
        code, payload, _ = self.call("credentials", timeout=8.0)
        if code != 200 or not isinstance(payload, dict) or not isinstance(payload.get("files"), list):
            raise RuntimeError("No usable credential status")
        rows = payload["files"]
        if not all(isinstance(row, dict) for row in rows):
            raise ValueError("Incomplete status payload")
        counts = collections.Counter(row.get("auth_index") for row in rows)
        # Retain only the status fields used here, no profile, token or quota payloads.
        fields = ("provider", "auth_index", "name", "account_type", "source", "runtime_only", "adopted",
                  "disabled", "status", "status_message", "quota_blocked", "renewal_state", "recovery_stage",
                  "requires_sign_in", "next_action", "next_refresh_after", "next_retry_after", "refresh_error",
                  "access_token_expires_at", "last_renewal_verified_at", "renewal_verified", "unavailable")
        return {identity(row): {field: row.get(field) for field in fields}
                for row in rows if counts[row.get("auth_index")] == 1}

    def tick(self):
        if not self.mutex.acquire(blocking=False):
            return
        try:
            self._scan()
        finally:
            self.mutex.release()

    def _scan(self):
        rows = self.snapshot()
        now = int(self.clock())
        data = self.store.read()
        incidents = data["incidents"]
        stats = collections.Counter()
        due = []
        for key, row in rows.items():
            kind = classify(row, now)
            stats[kind] += 1
            previous = incidents.get(key)
            if previous:
                previous["lastSeen"] = now
                if kind == "healthy":
                    if not previous["attempts"]:
                        incidents.pop(key)
                    elif renewal_confirmed(row, previous, now):
                        data["recovered"] += 1
                        data["lastRecovery"] = now
                        incidents.pop(key)
                        self.invalidate()
                    else:
                        # A temporary healthy reading cannot reset the retry budget.
                        previous.pop("observed", None)
                    continue
            if kind not in RECOVERABLE:
                if previous:
                    previous.pop("observed", None)
                continue
            if not previous:
                previous = {"attempts": 0, "revision": revision(row), "lastSeen": now}
                incidents[key] = previous
            elif previous["revision"] != revision(row):
                # Rotation alone does not end a persistent 401. A healthy snapshot
                # must intervene before a new incident gets a fresh retry budget.
                previous["revision"] = revision(row)
                previous.pop("observed", None)
            if previous.get("halted"):
                continue
            observed = previous.get("observed")
            previous["observed"] = now
            if observed is None or now - observed > INTERVAL * 3 or now - observed < INTERVAL // 2:
                continue
            if now >= previous.get("retryAt", 0):
                due.append((previous.get("retryAt", 0), key))

        # Keep budgets over brief provider outages and transient empty snapshots.
        for key in list(incidents):
            if now - incidents[key]["lastSeen"] > 86400:
                del incidents[key]
        data.update(lastCheck=now, counts=dict(stats), seen=len(rows))
        for _, key in sorted(due)[:MAX_PER_PASS]:
            if now < data.get("pauseUntil", 0):
                break
            record = incidents[key]
            # A user, another device or a native refresh could have changed the
            # account while waiting. Re-read before applying a single-file action.
            row = self.snapshot().get(key)
            if (row is None or revision(row) != record["revision"]
                    or classify(row, int(self.clock())) not in RECOVERABLE):
                record.pop("observed", None)
                continue
            self._attempt(row, record, data)
            # Commit a rejection even if a later account cannot be re-read.
            self.store.write(data)
        self.store.write(data)

    def _attempt(self, row, record, data):
        now = int(self.clock())
        record["attempts"] += 1
        record["beforeExpiry"] = instant(row.get("access_token_expires_at")) or 0
        record["beforeVerified"] = instant(row.get("last_renewal_verified_at")) or 0
        record["attemptedAt"] = now
        n = record["attempts"]
        if n > len(COOLDOWNS):
            record["halted"] = "budget"
        else:
            record["retryAt"] = now + COOLDOWNS[n - 1]
        record["result"] = "unconfirmed"
        data["attempts"] += 1
        data["lastAttempt"] = now
        self.store.write(data)
        try:
            code, result, headers = self.call(
                "credentials/refresh", method="POST", timeout=20.0,
                payload={"name": row["name"], "auth_index": row["auth_index"]})
        except (OSError, TimeoutError, ValueError, RuntimeError):
            return
        result = result if isinstance(result, dict) else {}
        message = str(result.get("error", ""))[:2048]
        if code in (400, 401, 402, 403, 404) or TERMINAL.search(message):
            record["halted"] = "manual"
        elif code == 429 or QUOTA.search(message):
            data["pauseUntil"] = rate_pause(headers, now)
            record["result"] = "rateLimited"
        elif code == 200 and result.get("ok") is True:
            # Even a HTTP 200 is not proof of renewal. Confirm independently
            # from an authoritative later snapshot, including after timeouts.
            record["result"] = "verify"
            self.invalidate()
        else:
            record["result"] = "failed"


def start_guard(call_v8, read_key, base_url, invalidate, directory=STATE_DIRECTORY):
    """Use the already authenticated management adapter on this same machine only."""
    server = urlsplit(base_url)
    if (server.scheme not in ("http", "https") or server.hostname not in ("127.0.0.1", "::1", "localhost")
            or server.username or server.password):
        raise ValueError("A loopback management endpoint is required")

    def local(path, **kwargs):
        return call_v8(read_key(), path, **kwargs)

    def run():
        guard = None
        failed = False
        while True:
            try:
                if guard is None:
                    guard = RecoveryGuard(local, directory, invalidate)
                guard.tick()
                if failed:
                    print("PoolMonitor recovery: status available again", flush=True)
                failed = False
            except Exception as exc:
                # Do not print account names, upstream error bodies or request headers.
                if not failed:
                    print("PoolMonitor recovery: check failed ({})".format(type(exc).__name__), flush=True)
                failed = True
            time.sleep(INTERVAL)

    worker = threading.Thread(target=run, name="pool-recovery", daemon=True)
    worker.start()
    return worker
