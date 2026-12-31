#!/usr/bin/env python3
"""Propagate version.json (single source of truth) to all platform manifests.

Usage:
  scripts/sync_version.py            # write synced version fields
  scripts/sync_version.py --check    # verify every manifest matches version.json
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def load_version(root: Path = ROOT) -> dict:
    data = json.loads((root / "version.json").read_text(encoding="utf-8"))
    version = str(data["version"]).strip()
    if not re.fullmatch(r"\d+\.\d+\.\d+", version):
        raise SystemExit(f"version.json: version must be MAJOR.MINOR.PATCH (got {version!r})")
    build = int(data.get("buildNumber", 0))
    code = int(data.get("androidVersionCode", build))
    if build <= 0 or code <= 0:
        raise SystemExit("version.json: buildNumber and androidVersionCode must be positive integers")
    if code < build:
        raise SystemExit("version.json: androidVersionCode must be >= buildNumber")
    return {
        "version": version,
        "build": build,
        "androidVersionCode": code,
        "minimumMacOS": str(data.get("minimumMacOS", "14.0")),
        "highlights": list(data.get("highlights", [])),
    }


def substitutions(v: dict) -> dict[str, list[tuple[re.Pattern[str], str]]]:
    version = v["version"]
    build = v["build"]
    code = v["androidVersionCode"]
    return {
        "project.yml": [
            (re.compile(r'(^[ \t]*MARKETING_VERSION:[ \t]*")([^"]*)(")', re.M), rf"\g<1>{version}\g<3>"),
            (re.compile(r'(^[ \t]*CURRENT_PROJECT_VERSION:[ \t]*")([^"]*)(")', re.M), rf"\g<1>{build}\g<3>"),
            (re.compile(r'(^[ \t]*LSMinimumSystemVersion:[ \t]*")([^"]*)(")', re.M), rf"\g<1>{v['minimumMacOS']}\g<3>"),
        ],
        "Windows/src/Sethu.Windows.App/Sethu.Windows.App.csproj": [
            (re.compile(r"<Version>[^<]+</Version>"), f"<Version>{version}</Version>"),
            (re.compile(r"<AssemblyVersion>[^<]+</AssemblyVersion>"), f"<AssemblyVersion>{version}.{build}</AssemblyVersion>"),
            (re.compile(r"<FileVersion>[^<]+</FileVersion>"), f"<FileVersion>{version}.{build}</FileVersion>"),
            (re.compile(r"<InformationalVersion>[^<]+</InformationalVersion>"), f"<InformationalVersion>{version}-windows-preview</InformationalVersion>"),
        ],
        "Windows/src/Sethu.Windows.App/app.manifest": [
            (re.compile(r'assemblyIdentity version="[^"]+"'), f'assemblyIdentity version="{version}.{build}"'),
        ],
        "Windows/installer/sethu.iss": [
            (re.compile(r'#define MyAppVersion "[^"]+"'), f'#define MyAppVersion "{version}"'),
            (re.compile(r'#define MyAppBuild "[^"]+"'), f'#define MyAppBuild "{build}"'),
        ],
        "Windows/src/Sethu.Windows.Core/WindowsUpdateChecker.cs": [
            (re.compile(r'(public const string FallbackVersion = ")[^"]*(";)'), rf"\g<1>{version}\g<2>"),
        ],
        "Sources/App/AppInfo.swift": [
            (re.compile(r'(static let fallbackVersion = ")[^"]*(")'), rf"\g<1>{version}\g<2>"),
            (re.compile(r'(static let fallbackBuild = ")[^"]*(")'), rf"\g<1>{build}\g<2>"),
        ],
    }


def apply(v: dict, check: bool) -> int:
    mismatches: list[str] = []
    gradle_path = ROOT / "Android/app/build.gradle.kts"
    if not gradle_path.exists() or "../version.json" not in gradle_path.read_text(encoding="utf-8"):
        mismatches.append("Android/app/build.gradle.kts: must consume ../version.json for versionName/versionCode")
    for rel, rules in substitutions(v).items():
        path = ROOT / rel
        if not path.exists():
            mismatches.append(f"missing file: {rel}")
            continue
        original = path.read_text(encoding="utf-8")
        updated = original
        for pattern, replacement in rules:
            updated = pattern.sub(replacement, updated)
        if updated == original:
            continue
        if check:
            mismatches.append(f"{rel}: not synced with version.json")
        else:
            path.write_text(updated, encoding="utf-8")
            print(f"synced {rel}")
    if mismatches:
        for mismatch in mismatches:
            print(f"version sync error: {mismatch}", file=sys.stderr)
        print("Run ./scripts/sync_version.py and commit the result.", file=sys.stderr)
        return 1
    if check:
        print(f"version manifests in sync: {v['version']} (build {v['build']}, Android {v['androidVersionCode']})")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true", help="verify without writing")
    args = parser.parse_args()
    return apply(load_version(), args.check)


if __name__ == "__main__":
    sys.exit(main())
