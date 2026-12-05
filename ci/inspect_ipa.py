#!/usr/bin/env python3
"""Print the layout of a built ilvtg IPA (and, given a second one, how it differs).

Used by .github/workflows/inspect.yml to diagnose IPAs that iOS refuses to install.
"""
import plistlib
import sys
import zipfile
from pathlib import Path


def open_ipa(directory: str) -> zipfile.ZipFile:
    ipas = sorted(Path(directory).rglob("*.ipa"))
    if not ipas:
        raise SystemExit(f"no .ipa under {directory}")
    return zipfile.ZipFile(ipas[0])


def bundles(archive: zipfile.ZipFile):
    """Info.plist of every bundle, keyed by its path relative to the app."""
    result = {}
    for name in archive.namelist():
        if not name.startswith("Payload/") or not name.endswith("/Info.plist"):
            continue
        parts = name.split("/")
        if len(parts) < 3:
            continue
        relative = "/".join(parts[2:-1]) or "."
        try:
            result[relative] = plistlib.loads(archive.read(name))
        except Exception as error:  # not every Info.plist-named file is a bundle plist
            result[relative] = {"<unreadable>": str(error)}
    return {k: v for k, v in result.items() if "CFBundleIdentifier" in v or "<unreadable>" in v}


def layout(archive: zipfile.ZipFile):
    """Bundles and top-level entries of the app, two levels deep."""
    entries = set()
    for name in archive.namelist():
        parts = name.split("/")
        if len(parts) >= 3 and parts[0] == "Payload":
            entries.add("/".join(parts[2:4]).rstrip("/"))
    return entries


KEYS = ["CFBundleIdentifier", "CFBundleExecutable", "CFBundlePackageType", "MinimumOSVersion",
        "UIBackgroundModes", "UIRequiredDeviceCapabilities", "NSExtension", "EXAppExtensionAttributes",
        "CFBundleSupportedPlatforms", "DTPlatformVersion", "DTSDKName", "UIDeviceFamily"]


def describe(path: str, info: dict):
    print(f"--- {path}")
    for key in KEYS:
        if key in info:
            print(f"    {key}: {info[key]!r}")


def main():
    new = open_ipa(sys.argv[1])
    new_bundles = bundles(new)
    print(f"== {sys.argv[1]}: {len(new.namelist())} files")
    for path, info in sorted(new_bundles.items()):
        describe(path, info)
    for name in sorted(n for n in new.namelist() if n.endswith(".entitlements") or n.endswith("embedded.mobileprovision")):
        print(f"    file: {name}")

    if len(sys.argv) < 3 or not sys.argv[2]:
        return
    old = open_ipa(sys.argv[2])
    old_bundles = bundles(old)
    print(f"\n== differences against {sys.argv[2]}")
    for path in sorted(set(new_bundles) - set(old_bundles)):
        print(f"new bundle: {path}")
    for path in sorted(set(old_bundles) - set(new_bundles)):
        print(f"removed bundle: {path}")
    for path in sorted(set(new_bundles) & set(old_bundles)):
        a, b = old_bundles[path], new_bundles[path]
        for key in sorted(set(a) | set(b)):
            if key in ("CFBundleVersion", "CFBundleShortVersionString", "BuildMachineOSBuild", "DTXcodeBuild"):
                continue
            if a.get(key) != b.get(key):
                print(f"{path}: {key}: {a.get(key)!r} -> {b.get(key)!r}")
    new_layout, old_layout = layout(new), layout(old)
    for entry in sorted(new_layout - old_layout):
        print(f"new entry: {entry}")
    for entry in sorted(old_layout - new_layout):
        print(f"removed entry: {entry}")


if __name__ == "__main__":
    main()
