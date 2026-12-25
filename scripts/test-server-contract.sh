#!/bin/bash
# Build samples in a private directory. No live configuration or API requests.
set -euo pipefail
cd "$(dirname "$0")/.."
umask 077
directory="$(mktemp -d "${TMPDIR:-/tmp}/PoolServerContract.XXXXXXXX")"
trap 'rm -rf "$directory"' EXIT
python3 -B - "$directory" <<'PY'
import json
import secrets
import sys
from pathlib import Path
from unittest.mock import patch
from Server import poolmonitor as pm
sys.path.insert(0, "Tests")
from test_monitor import FixtureAPI, NOW, event

root = Path(sys.argv[1])
for filename in ("app.key", "cpa.key"):
    (root / filename).write_text(secrets.token_hex(32))
for mode in ("demo", "cpa"):
    env = dict(PM_MODE=mode, PM_APP_KEY_FILE=str(root / "app.key"),
               PM_CPA_KEY_FILE=str(root / "cpa.key"), PM_STATE_DIR=str(root / "state"))
    if mode == "cpa":
        env.update(PM_USAGE="queue", PM_PRICES_FILE="Server/deploy/prices.example.json")
    service = pm.Monitor(pm.Settings(env), FixtureAPI())
    service.call.events = [event()]
    with patch.object(pm.time, "time", return_value=NOW):
        service.collect_once()
        summary = service.summary()
        payload = dict(summary=summary, detail=service.detail(summary["accounts"][0]["id"]),
                       status=service.capabilities(), logs=service.dispatch("GET", "/app/logs", {}, {}))
    (root / (mode + ".json")).write_text(json.dumps(payload))
PY
xcrun swiftc -parse-as-library Shared/Models.swift Shared/GreenBarView.swift \
    PoolMonitorWidget/WidgetAccountActivity.swift Tests/MonitorContract.swift -o "$directory/check"
"$directory/check" "$directory/demo.json" "$directory/cpa.json"
