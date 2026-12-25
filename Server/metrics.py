"""Project CLIProxyAPI v8 observations into PoolMonitor's public, typed summary."""
import collections
from contextlib import closing
import datetime as dt
import hashlib
import math
import re
import sqlite3
from pathlib import Path


def number(raw, default=None):
    try:
        value = float(raw)
        return value if math.isfinite(value) else default
    except (TypeError, ValueError, OverflowError):
        return default


def count(raw):
    return max(0, min(int(number(raw, 0)), 10**12))


def timestamp(value):
    n = number(value)
    if n is not None:
        return n if 0 < n < 4102444800 else None
    try:
        date = dt.datetime.fromisoformat(str(value).replace("Z", "+00:00"))
        return timestamp(date.timestamp()) if date.tzinfo else None
    except (ValueError, OSError, OverflowError):
        return None


def iso(value):
    stamp = timestamp(value)
    return dt.datetime.fromtimestamp(stamp, dt.timezone.utc).isoformat() if stamp else None


def digest(value):
    return hashlib.sha256(value.encode("utf-8")).hexdigest()[:20]


def label(value, default="unknown"):
    if not isinstance(value, str) or not re.fullmatch(r"[a-zA-Z0-9_.:+/-]{1,100}", value):
        return default
    if re.search(r"(?i)(?:^|/)(?:sk-|gh[pousr]_|github_pat_|eyJ)|//|^/", value):
        return default
    return value


def account_id(row):
    index = row.get("auth_index")
    if not isinstance(index, str) or not index.strip():
        return None
    return digest(index.strip())


def windows(row, now):
    """Use only passive, recognized headers. Never infer a full pool from missing data."""
    result = {}
    provider = row.get("provider")
    quota = row.get("quota")
    if not isinstance(quota, dict) or not isinstance(quota.get("signals"), dict):
        return result
    headers = {k.lower(): v for k, v in quota["signals"].items() if isinstance(k, str)}
    observed = timestamp(quota.get("observed_at"))
    for side, minutes, label_id in (("primary", 300, "5h"), ("secondary", 10080, "7d")):
        if provider == "codex":
            prefix = "x-codex-" + side + "-"
            used = number(headers.get(prefix + "used-percent"))
            minutes = count(headers.get(prefix + "window-minutes", minutes))
            reset = timestamp(headers.get(prefix + "reset-at"))
            until = number(headers.get(prefix + "reset-after-seconds"))
            if not reset and observed and until is not None:
                reset = timestamp(observed + until)
        elif provider == "claude":
            prefix = "anthropic-ratelimit-unified-" + label_id + "-"
            utilization = number(headers.get(prefix + "utilization"))
            used = None if utilization is None else utilization * 100
            reset = timestamp(headers.get(prefix + "reset"))
        else:
            continue
        kind = {300: "session", 10080: "weekly"}.get(minutes)
        if not kind or used is None or not 0 <= used <= 100 or (reset and reset <= now):
            continue
        if not reset and observed and now - observed >= minutes * 60:
            continue
        used = int(used + .5)
        window = {"remainingPercent": 100 - used, "usedPercent": used}
        if reset:
            window.update(resetAt=reset, paceRemainingPercent=min(100, round((reset - now) / (minutes * .6))))
        result[kind] = window
    return result


def account(row, now, show_email=False):
    """Never proxy raw credential data, access keys, filenames, paths, or provider errors."""
    identifier = account_id(row)
    if not identifier:
        raise ValueError("Missing identity")
    provider = label(row.get("provider") or row.get("type")).lower()
    email = row.get("email", "")
    if not show_email or row.get("account_type") != "oauth" or not isinstance(email, str) or not re.fullmatch(
            r"[^@/\s]{1,64}@[\w.-]{1,190}", email):
        email = ""
    status = label(row.get("status")).lower()
    disabled = row.get("disabled") is not False or status == "disabled"
    login = row.get("requires_sign_in") is True
    blocked = row.get("quota_blocked") is True
    unavailable = row.get("unavailable") is True
    adopted = row.get("adopted") is not False
    healthy = status == "active" and adopted and not any((disabled, login, unavailable, blocked))
    recent = row.get("recent_requests")
    quota = row.get("quota") or {}
    signals = quota.get("signals", {}) if isinstance(quota, dict) else {}
    plan = next((v for k, v in signals.items() if k.lower() == "x-codex-plan-type"), "") if isinstance(signals, dict) else ""
    result = {
        "id": identifier, "name": email or provider + "-" + identifier[:8], "email": email,
        "provider": provider, "plan": label(plan, ""), "disabled": disabled, "healthy": healthy,
        "canRefresh": adopted and row.get("account_type") == "oauth" and row.get("requires_sign_in") is False
                      and not (disabled or blocked),
        "canAuthorize": row.get("account_type") == "oauth",
        "status": status, "requiresSignIn": login, "quotaBlocked": blocked, "unavailable": unavailable,
        "successCount": count(row.get("success")), "failedCount": count(row.get("failed")),
        "renewalState": label(row.get("renewal_state"), ""),
        "renewalVerified": row.get("renewal_verified") is True,
        "inferenceVerified": row.get("inference_verified") is True,
        "accessTokenExpiresAt": iso(row.get("access_token_expires_at")),
        "lastRefresh": iso(row.get("last_refresh")), "updatedAt": iso(row.get("updated_at")),
        "createdAt": iso(row.get("created_at")),
        "recentRequests": [{"time": str(i), "success": count(r.get("success")), "failed": count(r.get("failed"))}
                           for i, r in enumerate(recent[-20:] if isinstance(recent, list) else []) if isinstance(r, dict)],
    }
    if not healthy and not disabled:
        result["error"] = ("需要重新授权" if login else "额度受限" if blocked
                           else "等待内核加载" if not adopted else "暂不可用")
    result.update(windows({**row, "provider": provider}, now))
    return result


def pool_for(accounts):
    healthy = [a for a in accounts if a["healthy"] and not a["disabled"]]
    pool = {"healthyCount": len(healthy), "totalCount": len(accounts)}
    for key, code, title in (("session", "5h", "5 小时总池"), ("weekly", "7d", "每周总池")):
        data = [a[key] for a in healthy if key in a]
        if not data:
            continue
        percent = round(sum(win["remainingPercent"] for win in data) / len(data))
        resets = [win["resetAt"] for win in data if win.get("resetAt")]
        first = min(resets) if resets else None
        refill = sum(win["usedPercent"] for win in data if first and win.get("resetAt") == first)
        pool[key] = {"id": code, "label": title, "remainingPercent": percent, "usedPercent": 100 - percent,
                     "available": sum(w["remainingPercent"] > 0 for w in data), "total": len(data),
                     "nextResetAt": first, "nextRefillPercent": round(refill / len(data))}
    return pool


def snapshot(rows, now, show_email=False):
    indexes = collections.Counter(account_id(r) for r in rows)
    accounts = []
    source = {}
    for row in rows:
        identifier = account_id(row)
        if identifier and indexes[identifier] == 1:
            accounts.append(account(row, now, show_email))
            source[identifier] = row
    pools = []
    for provider in sorted({a["provider"] for a in accounts}):
        totals = pool_for([a for a in accounts if a["provider"] == provider])
        wins = [totals[k] for k in ("session", "weekly") if k in totals]
        if wins:
            title = provider.capitalize() + " 总池"
            pools.append({"provider": provider, "displayName": title, "totalCount": totals["totalCount"],
                          "healthyCount": totals["healthyCount"],
                          "groups": [{"groupName": title, "description": "已观测账号的平均剩余额度", "windows": wins}]})
    # WidgetKit shows Codex only. A different provider must not silently fill the Codex dial.
    main = pool_for([a for a in accounts if a["provider"] == "codex"])
    return {"updatedAt": now, "pool": main, "providerPools": pools, "accounts": accounts}, source


FIELDS = ("requests", "successRequests", "input", "output", "reasoning", "cached", "total")
PERIODS = ("today", "week", "month", "allTime")


def empty_usage():
    return {**{k: dict.fromkeys(FIELDS, 0) for k in PERIODS}, "byModel": [], "byAccount": [],
            "timeline": [], "recentRequests": []}


def event(record, now, prices):
    if not isinstance(record, dict) or not isinstance(record.get("tokens"), dict):
        return None
    stamp = timestamp(record.get("timestamp"))
    if not stamp or not now - 90 * 86400 <= stamp <= now + 60 or not isinstance(record.get("failed"), bool):
        return None
    values = record["tokens"]
    model = label(record.get("model"))
    provider = label(record.get("provider")).lower()
    who = account_id(record) or "unknown"
    inp, out = count(values.get("input_tokens")), count(values.get("output_tokens"))
    cached = count(values.get("cache_read_tokens") if values.get("cache_read_tokens_present") is True
                   else values.get("cached_tokens"))
    total = count(values.get("total_tokens")) or inp + out
    # The queue also contains client secrets and request headers. Never persist or log the original item.
    identifier = digest(str((record.get("request_id"), record.get("execution_id"), stamp, who, model, total)))
    cost, saving = None, None
    if model in prices:
        input_rate, cached_rate, output_rate = prices[model]
        hit = min(inp, cached)
        cost = ((inp - hit) * input_rate + hit * cached_rate + out * output_rate) / 1_000_000
        saving = hit * (input_rate - cached_rate) / 1_000_000
    return (identifier, int(stamp * 1000), who, provider, model, int(record["failed"]), inp, out,
            count(values.get("reasoning_tokens")), cached, total, cost, saving)


class Usage:
    """One optional local SQLite consumer. All queries read normalized metrics only."""
    def __init__(self, directory, prices=None):
        self.path = Path(directory) / "usage.sqlite3"
        self.prices = prices or {}
        if self.path.is_symlink():
            raise ValueError("Unexpected metrics path")
        with closing(self.connect()) as db, db:
            db.execute("""CREATE TABLE IF NOT EXISTS events(
                id TEXT PRIMARY KEY, tsMs INTEGER, account TEXT, provider TEXT, model TEXT, failed INTEGER,
                input INTEGER, output INTEGER, reasoning INTEGER, cached INTEGER, total INTEGER,
                estimatedCostUsd REAL, savedCostUsd REAL)""")
            db.execute("CREATE INDEX IF NOT EXISTS events_by_time ON events(tsMs)")

    def connect(self):
        db = sqlite3.connect(str(self.path), timeout=3)
        db.row_factory = sqlite3.Row
        return db

    def record(self, rows, now):
        fresh = [event(r, now, self.prices) for r in rows]
        with closing(self.connect()) as db, db:
            db.executemany("INSERT OR IGNORE INTO events VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)",
                           [e for e in fresh if e is not None])
            db.execute("DELETE FROM events WHERE tsMs < ?", (int((now - 90 * 86400) * 1000),))
        return fresh.count(None)

    def summary(self, accounts, now):
        directory = {a["id"]: a for a in accounts}
        current = dt.datetime.fromtimestamp(now).date()
        today = int(dt.datetime.combine(current, dt.time()).timestamp() * 1000)
        cutoff = int((now - 90 * 86400) * 1000)
        starts = [today] + [int(dt.datetime.combine(current - dt.timedelta(days=days), dt.time()).timestamp() * 1000)
                            for days in (6, 29)] + [cutoff]
        stats = empty_usage()
        sums = ("count(*) AS requests, count(*)-coalesce(sum(failed),0) AS successRequests, "
                + ",".join("coalesce(sum({0}),0) AS {0}".format(name) for name in FIELDS[2:])
                + ",sum(estimatedCostUsd) AS estimatedCostUsd,sum(savedCostUsd) AS savedCostUsd")
        with closing(self.connect()) as db, db:
            db.execute("BEGIN")
            for key, start in zip(PERIODS, starts):
                stats[key] = dict(db.execute("SELECT " + sums + " FROM events WHERE tsMs>=?", (start,)).fetchone())
            for key, group in (("byModel", "model"), ("byAccount", "account")):
                sql = "SELECT " + group + "," + sums + " FROM events WHERE tsMs>=? GROUP BY " + group + " ORDER BY total DESC"
                for result in db.execute(sql, (cutoff,)):
                    row = dict(result)
                    if group == "account":
                        name = directory.get(row["account"], {}).get("name", row["account"])
                        row.update(email=row["account"], account=name)
                    stats[key].append(row)
            timeline = """SELECT strftime('%H:00', tsMs/1000, 'unixepoch', 'localtime') AS bucket,
                          model, sum(total) AS total, count(*) AS requests FROM events
                          WHERE tsMs>=? GROUP BY bucket,model ORDER BY bucket,model"""
            stats["timeline"] = [dict(row) for row in db.execute(timeline, (today,))]
            for result in db.execute("SELECT * FROM events WHERE tsMs>=? ORDER BY tsMs DESC, id LIMIT 60", (cutoff,)):
                row = dict(result)
                row["failed"] = bool(row["failed"])
                row["account"] = directory.get(row["account"], {}).get("name", row["account"])
                stats["recentRequests"].append(row)
        return stats
