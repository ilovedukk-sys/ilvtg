#!/usr/bin/env python3
"""Prepare the files of a GitHub release from a finished "iOS build" run.

Used by .github/workflows/release.yml after it downloaded the run's artifact. Checks that the
artifact is a release build with Telegram API credentials whose IPA matches its manifest and
whose ilvtg version matches app.json at the built commit, then writes into <dist>:
  ilvtg-<version>.ipa, SHA256SUMS and notes.md (the CHANGELOG.md section plus build details).
The tag and title go to $GITHUB_OUTPUT.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import sys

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

    args.dist.mkdir(parents=True, exist_ok=True)
    name = f"ilvtg-{version}.ipa"
    shutil.copyfile(ipa, args.dist / name)
    (args.dist / "SHA256SUMS").write_text(f"{digest}  {name}\n", encoding="utf-8")

    repository = os.environ.get("GITHUB_REPOSITORY", "")
    run_url = f"https://github.com/{repository}/actions/runs/{args.run_id}"
    notes = changelog_section(version) + "\n\n---\n\n" + "\n".join([
        "**Установка:** IPA не подписан. Установите его через Sideloadly, AltStore/SideStore или "
        "TrollStore (подробно в README, раздел «Установка на iPhone»).",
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
