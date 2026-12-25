"""Integrate the OAuth recovery guard into the existing PoolMonitor quota backend."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time
import urllib.error
import urllib.request

SERVICE = "cliproxyapi-quota.service"
ROOT = Path("/opt/cliproxyapi")
HOST = ROOT / "quota_proxy.py"
MODULE = ROOT / "pool_recovery.py"
SOURCE = Path(__file__).with_name("pool_recovery.py")
STATUS = Path("/var/lib/poolmonitor-recovery/state.json")
HOOK = '''
    # PoolMonitor OAuth recovery. Only the built-in CPA manager handles grants.
    def invalidate_recovered_summary():
        global _cached_at
        with _lock:
            _cached_at = 0.0

    try:
        from pool_recovery import start_guard
        start_guard(cpa_v8_call, read_mgmt_key, CPA_BASE_URL, invalidate_recovered_summary)
    except Exception as exc:
        print("PoolMonitor recovery failed to initialize: " + type(exc).__name__, flush=True)
'''


def integrate(source):
    if HOOK in source:
        return source
    marker = "    server.serve_forever()\n"
    required = ("def read_mgmt_key():", "def cpa_v8_call(", "def main():", "ThreadingHTTPServer((HOST, PORT), Handler)")
    if source.count(marker) != 1 or not all(k in source for k in required) or "from pool_recovery " in source:
        raise RuntimeError("Unexpected quota service revision, refusing to modify it")
    return source.replace(marker, HOOK + marker)


def replace(path, contents, mode):
    fd, name = tempfile.mkstemp(dir=path.parent, prefix=".recovery-")
    try:
        with os.fdopen(fd, "wb") as f:
            f.write(contents)
            os.fchmod(f.fileno(), mode)
            os.fsync(f.fileno())
        os.replace(name, path)
    finally:
        Path(name).unlink(missing_ok=True)


def pid(unit):
    return int(subprocess.check_output(["systemctl", "show", "-p", "MainPID", "--value", unit], text=True))


def restart_backend():
    subprocess.run(["systemctl", "restart", SERVICE], check=True, timeout=45)


def health():
    opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
    url = "http://127.0.0.1:8318"
    with opener.open(url + "/health", timeout=2) as response:
        if json.load(response).get("ok") is not True:
            raise RuntimeError("Missing quota health indicator")
    try:
        opener.open(url + "/app/summary", timeout=2)
    except urllib.error.HTTPError as e:
        if e.code == 401:
            return
    raise RuntimeError("Summary authorization check failed")


def validate(primary_pid, newer_than):
    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        try:
            health()
            if newer_than is not None:
                state = json.loads(STATUS.read_text())
                if state["lastCheck"] <= newer_than:
                    raise RuntimeError("Awaiting first scan")
            if pid("cliproxyapi.service") != primary_pid or not pid(SERVICE):
                raise RuntimeError("Unexpected process status")
            return
        except (OSError, RuntimeError, ValueError, KeyError):
            time.sleep(0.5)
    raise RuntimeError("New quota service did not pass startup checks")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--install", action="store_true")
    parser.add_argument("--expected-sha256", required=True)
    args = parser.parse_args()
    if HOST.is_symlink() or MODULE.is_symlink() or SOURCE.resolve() == MODULE.resolve():
        raise RuntimeError("Unexpected source or destination")
    old = HOST.read_bytes()
    original_mode = HOST.stat().st_mode & 0o777
    if hashlib.sha256(old).hexdigest() != args.expected_sha256:
        raise RuntimeError("Quota backend changed since review")
    candidate = integrate(old.decode()).encode()
    module = SOURCE.read_bytes()
    compile(candidate, str(HOST), "exec")
    compile(module, str(MODULE), "exec")
    if MODULE.exists() and HOOK.encode() not in old:
        raise RuntimeError("Unrelated module at destination")
    health()
    primary = pid("cliproxyapi.service")
    if primary == 0 or not pid(SERVICE):
        raise RuntimeError("Both existing services must already be running")
    if not args.install:
        print("Ready: existing quota service verified, both Python sources compile")
        return
    if old == candidate and MODULE.exists() and MODULE.read_bytes() == module:
        validate(primary, int(time.time()) - 150)
        print("No changes necessary")
        return
    backup_root = ROOT / ".pool-recovery-backups"
    backup_root.mkdir(mode=0o700, exist_ok=True)
    backup = Path(tempfile.mkdtemp(prefix=time.strftime("%Y%m%d-%H%M%S-"), dir=backup_root))
    shutil.copy2(HOST, backup / HOST.name)
    if MODULE.exists():
        shutil.copy2(MODULE, backup / MODULE.name)
    print("Backup:", backup, flush=True)
    last = int(time.time()) - 1
    if STATUS.exists():
        last = max(last, int(json.loads(STATUS.read_text()).get("lastCheck", 0)))
    if HOST.read_bytes() != old:
        raise RuntimeError("Concurrent edit before deployment")
    try:
        replace(MODULE, module, 0o644)
        replace(HOST, candidate, original_mode)
        restart_backend()
        validate(primary, last)
    except BaseException:
        replace(HOST, old, original_mode)
        saved = backup / MODULE.name
        if saved.exists():
            replace(MODULE, saved.read_bytes(), saved.stat().st_mode & 0o777)
        else:
            MODULE.unlink(missing_ok=True)
        restart_backend()
        validate(primary, None)
        print("Rolled back to previous quota backend")
        raise
    print("Quota recovery running. Primary process unchanged. Status file:", STATUS)


if __name__ == "__main__":
    main()
