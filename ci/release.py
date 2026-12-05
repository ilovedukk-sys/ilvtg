#!/usr/bin/env python3
"""Prepare the files of a GitHub release from a finished "iOS build" run.

Used by .github/workflows/release.yml after it downloaded the run's artifact. Checks that the
artifact is a release build with Telegram API credentials whose IPA matches its manifest and
whose ilvtg version matches app.json at the built commit, then writes into <dist>:
  ilvtg-<version>.ipa, SHA256SUMS, notes.md (the CHANGELOG.md section plus build details) and
  altstore.json, an AltStore/SideStore source for this release. Every release carries its own
  source, so https://github.com/<repo>/releases/latest/download/altstore.json always lists the
  newest version and AltStore/SideStore offer it as an update.
The tag and title go to $GITHUB_OUTPUT.
"""
import argparse
from datetime import datetime, timezone
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import shutil
import sys
import zipfile

ROOT = Path(__file__).resolve().parent.parent


def die(message: str):
    print(f"::error::{message}")
    sys.exit(1)


def changelog_section(version: str) -> str:
    path = ROOT / "CHANGELOG.md"
    if not path.is_file():
        die("CHANGELOG.md is missing")
    lines = path.read_text(encoding="utf-8").splitlines()
    section: list[str] = []
    inside = False
    for line in lines:
        if line.startswith("## "):
            if inside:
                break
            inside = line[3:].strip() == version
            continue
        if inside:
            section.append(line)
    text = "\n".join(section).strip()
    if not text:
        die(f"CHANGELOG.md has no section \"## {version}\": describe the release there first")
    return text


def code_signature_entitlements(binary: bytes) -> dict:
    """Entitlements embedded in the code signature of a thin 64-bit Mach-O, or {} without one."""
    if binary[:4] != b"\xcf\xfa\xed\xfe":
        return {}
    commands = int.from_bytes(binary[16:20], "little")
    offset = 32
    for _ in range(commands):
        command = int.from_bytes(binary[offset:offset + 4], "little")
        size = int.from_bytes(binary[offset + 4:offset + 8], "little")
        if size < 8:
            return {}
        if command == 0x1D:  # LC_CODE_SIGNATURE
            start = int.from_bytes(binary[offset + 8:offset + 12], "little")
            length = int.from_bytes(binary[offset + 12:offset + 16], "little")
            blob = binary[start:start + length]
            if int.from_bytes(blob[0:4], "big") != 0xFADE0CC0:  # embedded signature
                return {}
            for index in range(int.from_bytes(blob[8:12], "big")):
                entry = 12 + 8 * index
                slot = int.from_bytes(blob[entry:entry + 4], "big")
                at = int.from_bytes(blob[entry + 4:entry + 8], "big")
                if slot == 5 and int.from_bytes(blob[at:at + 4], "big") == 0xFADE7171:
                    end = at + int.from_bytes(blob[at + 4:at + 8], "big")
                    return plistlib.loads(blob[at + 8:end])
            return {}
        offset += size
    return {}


def ipa_details(ipa: Path) -> dict:
    """Info.plist and entitlements of the app inside the IPA, as AltStore reads them."""
    with zipfile.ZipFile(ipa) as archive:
        names = archive.namelist()
        plists = [n for n in names if n.startswith("Payload/") and n.endswith(".app/Info.plist") and n.count("/") == 2]
        if len(plists) != 1:
            die(f"expected one app in the IPA, found {len(plists)}")
        app_dir = plists[0].rsplit("/", 1)[0]
        info = plistlib.loads(archive.read(plists[0]))
        binary = archive.read(f"{app_dir}/{info['CFBundleExecutable']}")
    return {
        "info": info,
        "entitlements": sorted(code_signature_entitlements(binary)),
        "privacy": {key: str(value) for key, value in sorted(info.items()) if key.endswith("UsageDescription")},
    }


def altstore_source(app: dict, manifest: dict, details: dict, *, version: str, ipa_name: str,
                    size: int, digest: str, changelog: str, repository: str, sha: str) -> dict:
    """An AltStore/SideStore source with this release as the only (and so the latest) version.

    `version` and `buildVersion` are the IPA's CFBundleShortVersionString and CFBundleVersion
    (Telegram's version and the run number): AltStore refuses an app whose bundle does not match
    them, and a new run number is what makes it offer the update. The ilvtg version is shown as
    `marketingVersion`. `appPermissions` lists exactly what the bundle declares, because AltStore
    refuses apps with permissions the source does not mention."""
    info = details["info"]
    bundle_id = info["CFBundleIdentifier"]
    icon = f"https://raw.githubusercontent.com/{repository}/{sha}/branding/icon.png"
    download = f"https://github.com/{repository}/releases/download/v{version}/{ipa_name}"
    date = datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ")
    notes = changelog.replace("**", "")
    tint = "#B3133D"
    description = (
        "Неофициальный клиент Telegram на базе Telegram-iOS: режим призрака, сохранение удалённых "
        "сообщений, без телеметрии и рекламы. Всё настраивается в Настройки → ilvtg.\n\n"
        "Push-уведомления не работают: сообщения приходят, пока приложение открыто или работает в фоне."
    )
    entry = {
        "version": info["CFBundleShortVersionString"],
        "marketingVersion": version,
        "buildVersion": info["CFBundleVersion"],
        "date": date,
        "localizedDescription": notes,
        "downloadURL": download,
        "size": size,
        "sha256": digest,
    }
    if info.get("MinimumOSVersion"):
        entry["minOSVersion"] = info["MinimumOSVersion"]
    return {
        "name": app["display_name"],
        "identifier": f"{bundle_id}.source",
        "subtitle": "Приватный клиент Telegram",
        "description": description,
        "iconURL": icon,
        "website": f"https://github.com/{repository}",
        "tintColor": tint,
        "featuredApps": [bundle_id],
        "apps": [{
            "name": app["display_name"],
            "bundleIdentifier": bundle_id,
            "developerName": app["display_name"],
            "subtitle": "Приватный клиент Telegram",
            "localizedDescription": description,
            "iconURL": icon,
            "tintColor": tint,
            "category": "social",
            "screenshotURLs": [],
            "versions": [entry],
            "appPermissions": {
                "entitlements": details["entitlements"],
                "privacy": details["privacy"],
            },
            # The same version in the older single-version form, for AltStore before 1.7 and
            # older SideStore builds.
            "version": entry["version"],
            "versionDate": date,
            "versionDescription": notes,
            "downloadURL": download,
            "size": size,
        }],
        "news": [],
    }


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("artifacts", type=Path, help="where the run's artifact was downloaded")
    parser.add_argument("dist", type=Path)
    parser.add_argument("--run-id", required=True)
    parser.add_argument("--sha", required=True)
    args = parser.parse_args()

    manifests = sorted(args.artifacts.rglob("manifest.json"))
    if len(manifests) != 1:
        die(f"expected one build in the run's artifacts, found {len(manifests)}")
    build_dir = manifests[0].parent
    manifest = json.loads(manifests[0].read_text(encoding="utf-8"))
    ipas = sorted(build_dir.glob("*.ipa"))
    if len(ipas) != 1:
        die(f"expected one IPA next to manifest.json, found {len(ipas)}")
    ipa = ipas[0]

    app = json.loads((ROOT / "app.json").read_text(encoding="utf-8"))
    version = app.get("version", "")
    if not re.fullmatch(r"\d+(\.\d+){0,2}", version):
        die("app.json has no valid version")
    if manifest.get("ilvtg_version") != version:
        die(f"the build is ilvtg {manifest.get('ilvtg_version')!r}, app.json at that commit says {version!r}")
    if manifest.get("configuration") != "release_arm64":
        die(f"the build is {manifest.get('configuration')!r}; release only release_arm64 builds")
    if not manifest.get("telegram_api_credentials"):
        die("the build has no Telegram API credentials: login would not work")
    digest = hashlib.sha256(ipa.read_bytes()).hexdigest()
    if digest != manifest.get("sha256"):
        die("the IPA does not match the SHA-256 in its manifest")
    details = ipa_details(ipa)
    info = details["info"]
    for key, field in (("CFBundleIdentifier", "bundle_id"), ("CFBundleShortVersionString", "version"), ("CFBundleVersion", "build")):
        if str(info.get(key)) != str(manifest.get(field)):
            die(f"{key} in the IPA is {info.get(key)!r}, the manifest says {manifest.get(field)!r}")
    if not (ROOT / "branding/icon.png").is_file():
        die("branding/icon.png is missing: the AltStore source needs the app icon")

    args.dist.mkdir(parents=True, exist_ok=True)
    name = f"ilvtg-{version}.ipa"
    shutil.copyfile(ipa, args.dist / name)
    (args.dist / "SHA256SUMS").write_text(f"{digest}  {name}\n", encoding="utf-8")

    repository = os.environ.get("GITHUB_REPOSITORY", "")
    if not re.fullmatch(r"[\w.-]+/[\w.-]+", repository):
        die("GITHUB_REPOSITORY is not set")
    run_url = f"https://github.com/{repository}/actions/runs/{args.run_id}"
    changelog = changelog_section(version)
    source = altstore_source(app, manifest, details, version=version, ipa_name=name,
                             size=ipa.stat().st_size, digest=digest, changelog=changelog,
                             repository=repository, sha=args.sha)
    (args.dist / "altstore.json").write_text(json.dumps(source, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    source_url = f"https://github.com/{repository}/releases/latest/download/altstore.json"
    notes = changelog + "\n\n---\n\n" + "\n".join([
        "**Установка:** IPA не подписан. Установите его через Sideloadly, AltStore/SideStore или "
        "TrollStore (подробно в README, раздел «Установка на iPhone»).",
        f"В AltStore или SideStore можно добавить источник `{source_url}`: тогда новые версии "
        "будут приходить туда как обновления.",
        "",
        f"- Telegram {manifest.get('version')} (`{str(manifest.get('upstream_commit', ''))[:10]}`), "
        f"сборка {manifest.get('build')} из [запуска {args.run_id}]({run_url}), коммит `{args.sha[:10]}`",
        f"- Размер: {manifest.get('ipa_bytes', 0) / 1024 ** 2:.1f} МБ, arm64",
        f"- SHA-256 `{name}`: `{digest}`",
    ]) + "\n"
    (args.dist / "notes.md").write_text(notes, encoding="utf-8")
    print(notes)

    output = os.environ.get("GITHUB_OUTPUT")
    if output:
        with open(output, "a", encoding="utf-8") as handle:
            handle.write(f"tag=v{version}\n")
            handle.write(f"title=ilvtg {version}\n")


if __name__ == "__main__":
    main()
