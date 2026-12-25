#!/usr/bin/env python3
"""Validate a public, unsigned PoolMonitor IPA using only Python's standard library."""

import argparse
import json
import plistlib
import re
import stat
import struct
from pathlib import Path
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
APP = "Payload/PoolMonitor.app/"
WIDGET = APP + "PlugIns/PoolMonitorWidget.appex/"
METADATA = WIDGET + "Metadata.appintents/"
PATHS = (b"/Users/", b"/home/", b"/var/folders/", b"/private/var/", b".t3/", b"Objects-normal/")
SECRETS = re.compile(rb"(?:gh[pousr]_|github_pat_|sk-(?:proj-)?)[a-zA-Z0-9_-]{20,}"
                     rb"|-----BEGIN (?:[A-Z]+ )?PRIVATE KEY|otpauth://")


def require(condition, message):
    if not condition:
        raise ValueError(message)


def verify_binary(binary, info):
    # Read Mach-O load commands without extracting or running the executable.
    magic, cpu, _, file_type, count, size = struct.unpack_from("<6I", binary)
    require((magic, cpu, file_type) == (0xFEEDFACF, 0x0100000C, 2), "Expected a thin arm64 executable")
    start = 32
    end = start + size
    require(end <= len(binary) and 0 < count <= size // 8, "Invalid Mach-O header")
    version = None
    for _ in range(count):
        command, length = struct.unpack_from("<II", binary, start)
        require(8 <= length <= end - start, "Invalid load command")
        require(command != 0x1D, "Unexpected code signature")
        if command == 0x32:  # LC_BUILD_VERSION
            require(length >= 24, "Missing build information")
            platform, minimum, sdk = struct.unpack_from("<III", binary, start + 8)
            require(platform == 2, "Expected iOS device code")
            version = (minimum, sdk)
        start += length
    require(start == end and version, "Missing deployment target")
    for value, expected in zip(version, (info["MinimumOSVersion"], info["DTSDKName"][8:])):
        parts = [int(x) for x in expected.split(".")]
        require(parts + [0] * (3 - len(parts)) == [value >> 16, value >> 8 & 255, value & 255],
                "SDK or minimum OS differs from Info.plist")


def verify(ipa):
    sample = (ROOT / "docs/examples/summary.json").read_bytes()
    example = json.loads(sample)
    require(all(a["email"].endswith("@example.com") for a in example["accounts"])
            and not example["server"]["apiKeys"], "Expected the public example")
    files = {APP + name for name in (
        "Info.plist", "PkgInfo", "PoolMonitor", "summary.json", "AppIcon1024x1024.png",
        "AppIcon60x60@2x.png", "AppIcon60x60@3x.png", "AppIcon76x76@2x~ipad.png")}
    files.update(WIDGET + name for name in ("Info.plist", "PoolMonitorWidget", "summary.json"))
    files.update(METADATA + name for name in ("extract.actionsdata", "version.json"))
    directories = {"Payload/", APP, APP + "PlugIns/", WIDGET, METADATA}
    with ZipFile(ipa) as archive:
        names = archive.namelist()
        require(len(names) == len(set(names)) and files <= set(names) <= files | directories,
                "Unexpected, duplicate or missing file")
        require(not archive.comment and sum(e.file_size for e in archive.infolist()) < 100 * 1024**2,
                "Unexpected archive metadata or size")
        for member in archive.infolist():
            mode = member.external_attr >> 16
            require(not member.comment and not stat.S_ISLNK(mode), "Unexpected ZIP metadata or link")
            if member.is_dir():
                require(member.file_size == 0, "Unexpected data on a directory")
                continue
            data = archive.read(member)
            require(data and not any(marker in data for marker in PATHS) and not SECRETS.search(data),
                    "Unexpected local path or credential pattern in " + member.filename)
        app, widget = [plistlib.loads(archive.read(prefix + "Info.plist")) for prefix in (APP, WIDGET)]
        for prefix, executable, info in ((APP, "PoolMonitor", app), (WIDGET, "PoolMonitorWidget", widget)):
            require(archive.read(prefix + "summary.json") == sample, "Incorrect offline sample")
            require(info["CFBundleExecutable"] == executable and info["DTPlatformName"] == "iphoneos"
                    and info["DTSDKName"].startswith("iphoneos") and "NSAppTransportSecurity" not in info,
                    "Check bundle type, SDK and transport settings")
            require(archive.getinfo(prefix + executable).external_attr >> 16 & 0o111, "Not executable")
            verify_binary(archive.read(prefix + executable), info)
        for field in ("CFBundleVersion", "CFBundleShortVersionString", "MinimumOSVersion", "DTSDKName"):
            require(app[field] == widget[field], "Mismatched " + field)
        identifier = app["CFBundleIdentifier"]
        require(identifier == "com.example.poolmonitor" and widget["CFBundleIdentifier"] == identifier + ".widget",
                "Public archives must use the example identifiers")
        require(app["BGTaskSchedulerPermittedIdentifiers"] == [identifier + ".refresh"], "Wrong task identifier")
        require(widget["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension",
                "Missing WidgetKit extension")
        require(json.loads(archive.read(METADATA + "extract.actionsdata"))["actions"], "Missing refresh intent")
        print("Verified unsigned PoolMonitor {} ({}) · arm64 · iOS {}+ · {} · {} files".format(
            app["CFBundleShortVersionString"], app["CFBundleVersion"], app["MinimumOSVersion"],
            app["DTSDKName"], len(files)))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("ipa", type=Path, nargs="?", default=ROOT / "dist/PoolMonitor.ipa")
    verify(parser.parse_args().ipa)
