#!/usr/bin/env python3
"""Generate release-manifest.json and SHA256SUMS.txt for a Sethu release.

The manifest is the single machine-readable source consumed by the macOS and
Windows in-app updaters and by release verification tooling.
"""
from __future__ import annotations

import argparse
import datetime as _dt
import hashlib
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "scripts"))
from sync_version import load_version  # noqa: E402
from release_metadata import compute_fingerprint  # noqa: E402


def sha256_and_size(path: Path) -> tuple[str, int]:
    digest = hashlib.sha256()
    size = 0
    with path.open("rb") as handle:
        for chunk in iter(lambda: handle.read(1024 * 1024), b""):
            digest.update(chunk)
            size += len(chunk)
    return digest.hexdigest(), size


def choose(candidates: list[Path], prefer: list[str]) -> Path | None:
    if not candidates:
        return None
    for token in prefer:
        for candidate in candidates:
            if token in candidate.name.lower():
                return candidate
    return sorted(candidates)[0]


def artifact_record(path: Path, version: str, tag: str, repo: str, base_url: str | None) -> dict:
    sha, size = sha256_and_size(path)
    if base_url:
        url = f"{base_url.rstrip('/')}/{path.name}"
    else:
        url = f"https://github.com/{repo}/releases/download/{tag}/{path.name}"
    return {"name": path.name, "file": path.name, "url": url, "sha256": sha, "size": size}


def changelog_highlights(version: str, notes_file: Path | None) -> list[str]:
    if notes_file and notes_file.is_file():
        lines = [line.strip() for line in notes_file.read_text(encoding="utf-8").splitlines()]
        highlights = [re.sub(r"^[-*]\s*", "", line).strip() for line in lines if line.strip().startswith(("- ", "* "))]
        if highlights:
            return highlights[:12]
    changelog = ROOT / "CHANGELOG.md"
    if changelog.is_file():
        text = changelog.read_text(encoding="utf-8")
        match = re.search(rf"^## \[{re.escape(version)}\][^\n]*\n(.*?)(?=^## |\Z)", text, re.M | re.S)
        if match:
            highlights = []
            for line in match.group(1).splitlines():
                line = line.strip()
                if line.startswith(("- ", "* ")):
                    highlight = re.sub(r"\*\*|\*", "", line[2:].strip())
                    highlights.append(highlight)
            if highlights:
                return highlights[:12]
    return []


def build_manifest(dist: Path, version_data: dict, tag: str, repo: str, release_date: str,
                   base_url: str | None, notes_file: Path | None, strict: bool = False) -> tuple[dict, list[Path]]:
    version = version_data["version"]
    files = sorted(p for p in dist.iterdir() if p.is_file())
    by_name = {p.name: p for p in files}
    missing: list[str] = []

    def pick(label: str, candidates: list[Path], prefer: list[str], required: bool = True) -> Path | None:
        selected = choose(candidates, prefer)
        if selected is None and required:
            missing.append(label)
        return selected

    dmg_pattern = re.compile(rf"^Sethu-{re.escape(version)}.*\.dmg$")
    zip_pattern = re.compile(rf"^Sethu-{re.escape(version)}.*\.zip$")
    macos_dmg = pick("macos.dmg", [p for p in files if dmg_pattern.match(p.name)], ["universal", "signed"])
    macos_zip = pick("macos.zip", [p for p in files if zip_pattern.match(p.name)], ["universal", "signed"])
    windows_msi = pick("windows.msi", [
        p for p in files if p.name.lower().endswith(".msi") and (f"Setup-{version}" in p.name or f"-{version}-" in p.name)
    ], ["setup"], required=False)
    windows_setup = pick("windows.setupExe", [
        p for p in files if p.name == f"Sethu-Setup-{version}-win-x64.exe"
    ], ["setup"], required=False)
    windows_preview = pick("windows.previewExe", [
        p for p in files if p.name == f"Sethu-{version}-win-x64-preview.exe"
    ], ["preview"], required=False)
    if windows_msi is None and windows_setup is None and windows_preview is None:
        missing.append("windows installer (msi/setupExe) or previewExe")
    if strict:
        # Windows ships the Inno Setup EXE (MSI is an optional alternative built
        # where wixl is available); CI must produce the installer EXE + preview.
        for label, chosen in (("windows.setupExe", windows_setup), ("windows.previewExe", windows_preview)):
            if chosen is None:
                missing.append(label)
    android_apk = pick("android.apk", [by_name[p.name] for p in files if p.name == f"Sethu-{version}-android.apk"], ["android"])
    android_aab = pick("android.aab", [by_name[p.name] for p in files if p.name == f"Sethu-{version}-android.aab"], ["aab"])

    if missing:
        raise SystemExit("Missing required release artifacts in "
                         f"{dist}: {', '.join(missing)}\nRun all platform release builds before generating the manifest.")

    windows_artifacts = {}
    for key, chosen in (("msi", windows_msi), ("setupExe", windows_setup), ("previewExe", windows_preview)):
        if chosen is not None:
            windows_artifacts[key] = artifact_record(chosen, version, tag, repo, base_url)
    artifacts = {
        "macos": {
            "dmg": artifact_record(macos_dmg, version, tag, repo, base_url),
            "zip": artifact_record(macos_zip, version, tag, repo, base_url),
        },
        "windows": windows_artifacts,
        "android": {
            "apk": artifact_record(android_apk, version, tag, repo, base_url),
            "aab": artifact_record(android_aab, version, tag, repo, base_url),
        },
    }
    highlights = changelog_highlights(version, notes_file)
    if not highlights:
        highlights = list(version_data.get("highlights", []))
    manifest = {
        "schemaVersion": 1,
        "version": version,
        "build": version_data["build"],
        "androidVersionCode": version_data["androidVersionCode"],
        "tag": tag,
        "releaseDate": release_date,
        "changelog": highlights,
        "sourceFingerprint": compute_fingerprint(ROOT),
        "updater": {
            "macos": {"platform": "macos", "artifact": "zip"},
            "windows": {"platform": "windows", "artifact": "setupExe" if windows_setup is not None else ("msi" if windows_msi is not None else "previewExe")},
        },
        "artifacts": artifacts,
    }
    ordered = [p for p in (macos_dmg, macos_zip, windows_msi, windows_setup, windows_preview, android_apk, android_aab) if p is not None]
    return manifest, ordered


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--dist", default=str(ROOT / "dist"))
    parser.add_argument("--output", default=None, help="default: <dist>/release-manifest.json")
    parser.add_argument("--tag", default=None, help="default: v<version>")
    parser.add_argument("--repo", default="maker224/sethu")
    parser.add_argument("--base-url", default=None, help="override GitHub release download URL base")
    parser.add_argument("--release-date", default=None, help="ISO date; default: today (UTC)")
    parser.add_argument("--notes", default=None, help="optional markdown file with '- ' highlight bullets")
    parser.add_argument("--strict", action="store_true", help="require every platform artifact (msi, setupExe, previewExe, dmg, zip, apk, aab)")
    args = parser.parse_args()

    data = load_version(ROOT)
    version = data["version"]
    tag = args.tag or f"v{version}"
    release_date = args.release_date or _dt.datetime.now(_dt.timezone.utc).date().isoformat()
    dist = Path(args.dist).resolve()
    if not dist.is_dir():
        raise SystemExit(f"dist directory not found: {dist}")
    notes_file = Path(args.notes) if args.notes else None
    manifest, ordered = build_manifest(dist, data, tag, args.repo, release_date, args.base_url, notes_file, strict=args.strict)
    output = Path(args.output) if args.output else dist / "release-manifest.json"
    output.write_text(json.dumps(manifest, indent=2, sort_keys=False) + "\n", encoding="utf-8")

    sums = []
    for path in ordered:
        sha, _ = sha256_and_size(path)
        sums.append(f"{sha}  {path.name}")
    sums.append(f"{sha256_and_size(output)[0]}  {output.name}")
    (dist / "SHA256SUMS.txt").write_text("\n".join(sorted(sums, key=lambda line: line.split("  ", 1)[1])) + "\n", encoding="utf-8")
    print(f"==> Release manifest written: {output}")
    for path in ordered:
        record = artifact_record(path, version, tag, args.repo, args.base_url)
        print(f"    {path.name}: {record['size']} bytes sha256 {record['sha256']}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
